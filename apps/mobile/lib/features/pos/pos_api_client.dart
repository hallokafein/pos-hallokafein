import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'pos_models.dart';

abstract interface class PosTokenStorage {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

class PlatformPosTokenStorage implements PosTokenStorage {
  PlatformPosTokenStorage({FlutterSecureStorage? secureStorage})
      : _secureStorage = secureStorage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _secureStorage;

  @override
  Future<String?> read(String key) => _secureStorage.read(key: key);

  @override
  Future<void> write(String key, String value) =>
      _secureStorage.write(key: key, value: value);

  @override
  Future<void> delete(String key) => _secureStorage.delete(key: key);
}

final posSecureStorageProvider = Provider<PosTokenStorage>(
  (ref) => PlatformPosTokenStorage(),
);

final posApiClientProvider = Provider<PosApiClient>((ref) {
  const configuredBaseUrl = String.fromEnvironment(
    'POS_API_BASE_URL',
    defaultValue: 'http://localhost:3000',
  );
  final configuredUri = Uri.tryParse(configuredBaseUrl);
  if (kReleaseMode &&
      (configuredUri?.scheme != 'https' ||
          configuredUri?.host.isEmpty != false)) {
    throw StateError(
      'Release builds must set POS_API_BASE_URL to a valid HTTPS endpoint.',
    );
  }
  final api = PosApiClient(
    baseUrl: configuredBaseUrl,
    storage: ref.watch(posSecureStorageProvider),
  );
  ref.onDispose(api.close);
  return api;
});

class PosApiClient {
  PosApiClient({
    required String baseUrl,
    PosTokenStorage? storage,
    Dio? dio,
  })  : _dio = dio ??
            Dio(BaseOptions(
              baseUrl: baseUrl,
              connectTimeout: const Duration(seconds: 8),
              receiveTimeout: const Duration(seconds: 15),
              sendTimeout: const Duration(seconds: 15),
            )),
        _storage = storage ?? PlatformPosTokenStorage();

  final Dio _dio;
  final PosTokenStorage _storage;
  static const _accessTokenKey = 'pos_access_token';
  static const _cachedSessionKey = 'pos_cached_session';

  String? _token;

  bool get isAuthenticated => _token != null;

  Future<bool> checkConnection() async {
    try {
      final response = await _dio.get<Map<String, dynamic>>(
        '/api/v1/health',
        options: Options(receiveTimeout: const Duration(seconds: 4)),
      );
      return response.statusCode == 200 && response.data?['status'] == 'ok';
    } on DioException {
      return false;
    }
  }

  Future<Map<String, dynamic>?> restoreSession() async {
    final token = await _storage.read(_accessTokenKey);
    if (token == null || token.isEmpty) return null;
    _token = token;
    try {
      final response = await _dio.get<Map<String, dynamic>>(
        '/api/v1/auth/session',
        options: _authOptions(),
      );
      final data = response.data;
      final expiresAt = DateTime.parse(data!['expiresAt'] as String);
      final user = data['user'];
      if (!expiresAt.isAfter(DateTime.now()) || !_hasValidUser(user)) {
        await clearSession();
        return null;
      }
      await _storeCachedSession(data);
      return {...data, 'accessToken': token};
    } on DioException catch (error) {
      if (error.response?.statusCode == 401) {
        await clearSession();
        rethrow;
      }
      if (error.response == null && _isTransportFailure(error.type)) {
        // Retain the saved bearer token while offline, but do not trust cached
        // identity: callers stay at login until the server validates it.
        _token = null;
      }
      rethrow;
    } on FormatException {
      await clearSession();
      return null;
    } on TypeError {
      await clearSession();
      return null;
    }
  }

  Future<Map<String, dynamic>> bootstrap({
    required String secret,
    required String outletName,
    required String ownerName,
    required String email,
    required String password,
  }) =>
      _startSession('/auth/bootstrap', {
        'bootstrapSecret': secret,
        'outletName': outletName,
        'ownerName': ownerName,
        'email': email,
        'password': password,
      });

  Future<Map<String, dynamic>> login({
    required String email,
    required String password,
  }) =>
      _startSession('/auth/login', {'email': email, 'password': password});

  Future<Map<String, dynamic>> _startSession(
    String path,
    Map<String, Object?> body,
  ) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/api/v1$path',
      data: body,
    );
    final data = response.data!;
    final user = data['user'];
    final expiresAt = DateTime.tryParse(data['expiresAt'] as String? ?? '');
    final token = data['accessToken'];
    if (token is! String ||
        token.isEmpty ||
        expiresAt == null ||
        !expiresAt.isAfter(DateTime.now()) ||
        !_hasValidUser(user)) {
      throw const FormatException(
          'Authentication API returned an invalid session');
    }
    await setSessionToken(token);
    await _storeCachedSession(data);
    return data;
  }

  Future<Map<String, dynamic>> unlockOwnerMode(String pin) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/api/v1/auth/owner-mode/unlock',
      data: {'pin': pin},
      options: _authOptions(),
    );
    final data = response.data;
    final expiresAt =
        DateTime.tryParse(data?['ownerModeExpiresAt'] as String? ?? '');
    if (data?['role'] != 'OWNER' ||
        expiresAt == null ||
        !expiresAt.isAfter(DateTime.now())) {
      throw const FormatException('Owner-mode API returned an invalid session');
    }
    return data!;
  }

  Future<Map<String, dynamic>> recordOwnerActivity() async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/api/v1/auth/owner-mode/activity',
      options: _authOptions(),
    );
    final data = response.data;
    final expiresAt =
        DateTime.tryParse(data?['ownerModeExpiresAt'] as String? ?? '');
    if (data?['role'] != 'OWNER' ||
        expiresAt == null ||
        !expiresAt.isAfter(DateTime.now())) {
      throw const FormatException('Owner-mode API returned an invalid session');
    }
    return data!;
  }

  Future<void> lockOwnerMode() async {
    await _dio.post<void>(
      '/api/v1/auth/owner-mode/lock',
      options: _authOptions(),
    );
  }

  Future<void> logout() async {
    final token = _token;
    await clearSession();
    if (token == null) return;
    await _dio.post<void>(
      '/api/v1/auth/logout',
      options: Options(headers: {'Authorization': 'Bearer $token'}),
    );
  }

  Future<List<Product>> fetchMenu() async {
    final response = await _dio.get<List<dynamic>>(
      '/api/v1/menu',
      options: _authOptions(),
    );
    return (response.data ?? const [])
        .map((item) => Product.fromServerJson(item as Map<String, dynamic>))
        .toList(growable: false);
  }

  Future<List<Map<String, dynamic>>> fetchModifierGroups() async {
    final response = await _dio.get<List<dynamic>>(
      '/api/v1/menu/modifier-groups',
      options: _authOptions(),
    );
    return (response.data ?? const [])
        .map((group) => Map<String, dynamic>.from(group as Map))
        .toList(growable: false);
  }

  Future<Map<String, dynamic>> createModifierGroup({
    required String title,
    required List<Map<String, Object?>> options,
  }) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/api/v1/menu/modifier-groups',
      data: {'title': title, 'options': options},
      options: _authOptions(),
    );
    return response.data!;
  }

  Future<Map<String, dynamic>> updateModifierGroup(
    String id, {
    String? title,
    bool? isActive,
  }) async {
    final response = await _dio.patch<Map<String, dynamic>>(
      '/api/v1/menu/modifier-groups/${Uri.encodeComponent(id)}',
      data: {
        if (title != null) 'title': title,
        if (isActive != null) 'isActive': isActive,
      },
      options: _authOptions(),
    );
    return response.data!;
  }

  Future<Map<String, dynamic>> attachModifierGroup({
    required String menuCode,
    required String groupId,
    required List<String> modifierIds,
    required bool required,
    required int minSelections,
    required int maxSelections,
    List<Map<String, Object?>> priceOverrides = const [],
  }) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/api/v1/menu/${Uri.encodeComponent(menuCode)}/modifier-groups',
      data: {
        'groupId': groupId,
        'modifierIds': modifierIds,
        'required': required,
        'minSelections': minSelections,
        'maxSelections': maxSelections,
        if (priceOverrides.isNotEmpty) 'priceOverrides': priceOverrides,
      },
      options: _authOptions(),
    );
    return response.data!;
  }

  Future<Map<String, dynamic>> detachModifierGroup({
    required String menuCode,
    required String groupId,
  }) async {
    final response = await _dio.delete<Map<String, dynamic>>(
      '/api/v1/menu/${Uri.encodeComponent(menuCode)}/modifier-groups/${Uri.encodeComponent(groupId)}',
      options: _authOptions(),
    );
    return response.data!;
  }

  Future<Product> createMenuItem(Product product) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/api/v1/menu',
      data: product.toMenuJson(),
      options: _authOptions(),
    );
    return Product.fromServerJson(response.data!);
  }

  Future<Product> updateMenuItem(Product product) async {
    final response = await _dio.patch<Map<String, dynamic>>(
      '/api/v1/menu/${Uri.encodeComponent(product.id)}',
      data: product.toMenuJson()..remove('code'),
      options: _authOptions(),
    );
    return Product.fromServerJson(response.data!);
  }

  Future<List<Map<String, dynamic>>> fetchMonthlyStocktakes() async {
    final response = await _dio.get<List<dynamic>>(
      '/api/v1/inventory/stocktakes',
      options: _authOptions(),
    );
    return (response.data ?? const [])
        .map((row) => Map<String, dynamic>.from(row as Map))
        .toList(growable: false);
  }

  Future<Map<String, dynamic>> createMonthlyStocktake({
    required String periodKey,
    String? kind,
  }) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/api/v1/inventory/stocktakes',
      data: {'periodKey': periodKey, if (kind != null) 'kind': kind},
      options: _authOptions(),
    );
    return response.data!;
  }

  Future<Map<String, dynamic>> updateMonthlyStocktakeCount({
    required String stocktakeId,
    required String inventoryItemId,
    required double physicalQuantity,
    String? note,
  }) async {
    final response = await _dio.patch<Map<String, dynamic>>(
      '/api/v1/inventory/stocktakes/${Uri.encodeComponent(stocktakeId)}/items/${Uri.encodeComponent(inventoryItemId)}',
      data: {
        'physicalQuantity': physicalQuantity,
        if (note != null && note.trim().isNotEmpty) 'note': note.trim()
      },
      options: _authOptions(),
    );
    return response.data!;
  }

  Future<Map<String, dynamic>> approveMonthlyStocktake(
      String stocktakeId) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/api/v1/inventory/stocktakes/${Uri.encodeComponent(stocktakeId)}/approve',
      options: _authOptions(),
    );
    return response.data!;
  }

  Future<Map<String, dynamic>> reopenMonthlyStocktake({
    required String stocktakeId,
    required String reason,
  }) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/api/v1/inventory/stocktakes/${Uri.encodeComponent(stocktakeId)}/reopen',
      data: {'reason': reason},
      options: _authOptions(),
    );
    return response.data!;
  }

  Future<Map<String, dynamic>> fetchMonthlyCogsReport(String periodKey) async {
    final response = await _dio.get<Map<String, dynamic>>(
      '/api/v1/inventory/stocktakes/${Uri.encodeComponent(periodKey)}/report',
      options: _authOptions(),
    );
    return response.data!;
  }

  Future<Map<String, dynamic>> fetchForecast(String inventoryItemId) async {
    final response = await _dio.get<Map<String, dynamic>>(
      '/api/v1/analytics/forecast',
      queryParameters: {'inventoryItemId': inventoryItemId},
      options: _authOptions(),
    );
    return response.data!;
  }

  /// Penanda air ETL: sampai kapan data dianggap lengkap.
  Future<Map<String, dynamic>> fetchFreshness() async {
    final response = await _dio.get<Map<String, dynamic>>(
      '/api/v1/analytics/freshness',
      options: _authOptions(),
    );
    return response.data ?? const <String, dynamic>{};
  }

  Future<Map<String, dynamic>> fetchSalesForecast({int limit = 3}) async {
    final response = await _dio.get<Map<String, dynamic>>(
      '/api/v1/analytics/sales-forecast',
      queryParameters: {'limit': limit},
      options: _authOptions(),
    );
    return response.data!;
  }

  Future<Map<String, dynamic>> fetchItemUsage() async {
    final response = await _dio.get<Map<String, dynamic>>(
      '/api/v1/analytics/item-usage',
      options: _authOptions(),
    );
    return response.data!;
  }

  Future<Map<String, dynamic>> fetchRestockSuggestions() async {
    final response = await _dio.get<Map<String, dynamic>>(
      '/api/v1/analytics/restock-suggestions',
      options: _authOptions(),
    );
    return response.data!;
  }

  Future<List<Map<String, dynamic>>> fetchMenuDevelopments() async {
    final response = await _dio.get<List<dynamic>>(
      '/api/v1/development',
      options: _authOptions(),
    );
    return (response.data ?? const [])
        .map((item) => Map<String, dynamic>.from(item as Map))
        .toList(growable: false);
  }

  Future<Map<String, dynamic>> createMenuDevelopment({
    required String name,
    String? category,
    String? description,
    String cupSize = 'REGULAR',
    int targetMarginPercent = 60,
    String? notes,
    required List<Map<String, Object?>> lines,
  }) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/api/v1/development',
      data: {
        'name': name.trim(),
        if (category != null && category.trim().isNotEmpty)
          'category': category.trim(),
        if (description != null && description.trim().isNotEmpty)
          'description': description.trim(),
        'cupSize': cupSize,
        'targetMarginPercent': targetMarginPercent,
        if (notes != null && notes.trim().isNotEmpty) 'notes': notes.trim(),
        'lines': lines,
      },
      options: _authOptions(),
    );
    return response.data!;
  }

  Future<Map<String, dynamic>> updateMenuDevelopment(
    String id, {
    required String name,
    String? category,
    String? description,
    String cupSize = 'REGULAR',
    int targetMarginPercent = 60,
    String? notes,
    required List<Map<String, Object?>> lines,
  }) async {
    final response = await _dio.patch<Map<String, dynamic>>(
      '/api/v1/development/${Uri.encodeComponent(id)}',
      data: {
        'name': name.trim(),
        'category': category ?? 'Menu',
        'description': description?.trim() ?? '',
        'cupSize': cupSize,
        'targetMarginPercent': targetMarginPercent,
        'notes': notes?.trim() ?? '',
        'lines': lines,
      },
      options: _authOptions(),
    );
    return response.data!;
  }

  Future<void> uploadTrialPhoto(
    String trialId,
    Uint8List bytes,
    String mime,
  ) async {
    await _dio.post<void>(
      '/api/v1/development/trials/${Uri.encodeComponent(trialId)}/photo',
      data: FormData.fromMap({
        'file': MultipartFile.fromBytes(
          bytes,
          filename: 'uji-coba.jpg',
          contentType: DioMediaType.parse(mime),
        ),
      }),
      options: _authOptions(),
    );
  }

  Future<Uint8List> fetchTrialPhoto(String trialId) async {
    final response = await _dio.get<List<int>>(
      '/api/v1/development/trials/${Uri.encodeComponent(trialId)}/photo',
      options: _authOptions()..responseType = ResponseType.bytes,
    );
    return Uint8List.fromList(response.data ?? const []);
  }

  Future<Map<String, dynamic>> addMenuDevelopmentTrial(
    String id, {
    double? doseGram,
    double? waterMl,
    double? brewTempC,
    int? brewSeconds,
    String? grindSetting,
    int? servingMl,
    required int score,
    int? aroma,
    int? acidity,
    int? body,
    int? sweetness,
    int? aftertaste,
    String? taster,
    String? nextStep,
    String? notes,
  }) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/api/v1/development/${Uri.encodeComponent(id)}/trials',
      data: {
        if (doseGram != null) 'doseGram': doseGram,
        if (waterMl != null) 'waterMl': waterMl,
        if (brewTempC != null) 'brewTempC': brewTempC,
        if (brewSeconds != null) 'brewSeconds': brewSeconds,
        if (grindSetting != null && grindSetting.trim().isNotEmpty)
          'grindSetting': grindSetting.trim(),
        if (servingMl != null) 'servingMl': servingMl,
        'score': score,
        if (aroma != null) 'aroma': aroma,
        if (acidity != null) 'acidity': acidity,
        if (body != null) 'body': body,
        if (sweetness != null) 'sweetness': sweetness,
        if (aftertaste != null) 'aftertaste': aftertaste,
        if (taster != null && taster.trim().isNotEmpty)
          'taster': taster.trim(),
        if (nextStep != null && nextStep.trim().isNotEmpty)
          'nextStep': nextStep.trim(),
        if (notes != null && notes.trim().isNotEmpty) 'notes': notes.trim(),
      },
      options: _authOptions(),
    );
    return response.data!;
  }

  Future<Map<String, dynamic>> submitMenuDevelopment(String id) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/api/v1/development/${Uri.encodeComponent(id)}/submit',
      options: _authOptions(),
    );
    return response.data!;
  }

  Future<Map<String, dynamic>> approveMenuDevelopment(String id) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/api/v1/development/${Uri.encodeComponent(id)}/approve',
      options: _authOptions(),
    );
    return response.data!;
  }

  Future<Map<String, dynamic>> rejectMenuDevelopment(
    String id, {
    required String reason,
  }) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/api/v1/development/${Uri.encodeComponent(id)}/reject',
      data: {'reason': reason.trim()},
      options: _authOptions(),
    );
    return response.data!;
  }

  Future<void> deleteMenuDevelopment(String id) async {
    await _dio.delete<void>(
      '/api/v1/development/${Uri.encodeComponent(id)}',
      options: _authOptions(),
    );
  }

  Future<List<Map<String, dynamic>>> fetchInventoryItems() async {
    final response = await _dio.get<List<dynamic>>(
      '/api/v1/inventory/items',
      options: _authOptions(),
    );
    return (response.data ?? const [])
        .map((item) => Map<String, dynamic>.from(item as Map))
        .toList(growable: false);
  }

  Future<Map<String, dynamic>> createInventoryItem({
    String? code,
    required String name,
    required String baseUnit,
    required double reorderLevel,
    String? packageLabel,
    double? packageQuantity,
    int? openedShelfLifeDays,
    String type = 'UNCATEGORIZED',
    int initialPackageCount = 0,
    double initialStock = 0,
    int? initialUnitCost,
    int? initialPackageCost,
    String? category,
    Map<String, Object?>? nutrition,
    String? nutritionSource,
    String? beanSpecies,
    String? roastLevel,
    String? process,
    int? altitudeMaslMin,
    int? altitudeMaslMax,
  }) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/api/v1/inventory/items',
      data: {
        if (code != null && code.trim().isNotEmpty) 'code': code.trim(),
        'name': name,
        'baseUnit': baseUnit,
        if (type != 'UNCATEGORIZED') 'type': type,
        if (packageLabel != null && packageQuantity != null) ...{
          'packageLabel': packageLabel,
          'packageQuantity': packageQuantity,
        },
        if (openedShelfLifeDays != null)
          'openedShelfLifeDays': openedShelfLifeDays,
        'reorderLevel': reorderLevel,
        if (initialStock > 0) 'initialStock': initialStock,
        if (initialPackageCount > 0) 'initialPackageCount': initialPackageCount,
        if (initialUnitCost != null) 'initialUnitCost': initialUnitCost,
        if (initialPackageCost != null)
          'initialPackageCost': initialPackageCost,
        if (category != null && category.trim().isNotEmpty)
          'category': category.trim(),
        if (nutrition != null && nutrition.isNotEmpty) 'nutrition': nutrition,
        if (nutrition != null &&
            nutrition.isNotEmpty &&
            nutritionSource != null)
          'nutritionSource': nutritionSource,
        if (beanSpecies != null && beanSpecies.isNotEmpty)
          'beanSpecies': beanSpecies,
        if (roastLevel != null && roastLevel.isNotEmpty) 'roastLevel': roastLevel,
        if (process != null && process.trim().isNotEmpty)
          'process': process.trim(),
        if (altitudeMaslMin != null) 'altitudeMaslMin': altitudeMaslMin,
        if (altitudeMaslMax != null) 'altitudeMaslMax': altitudeMaslMax,
      },
      options: _authOptions(),
    );
    return response.data!;
  }

  Future<Map<String, dynamic>> updateInventoryItem(
    String id,
    Map<String, Object?> changes,
  ) async {
    final response = await _dio.patch<Map<String, dynamic>>(
      '/api/v1/inventory/items/${Uri.encodeComponent(id)}',
      data: changes,
      options: _authOptions(),
    );
    return response.data!;
  }

  Future<Map<String, dynamic>> deleteInventoryItem(String id) async {
    final response = await _dio.delete<Map<String, dynamic>>(
      '/api/v1/inventory/items/${Uri.encodeComponent(id)}',
      options: _authOptions(),
    );
    return response.data!;
  }

  Future<Map<String, dynamic>> archiveInventoryItem(String id) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/api/v1/inventory/items/${Uri.encodeComponent(id)}/archive',
      options: _authOptions(),
    );
    return response.data!;
  }

  Future<Map<String, dynamic>> receiveInventoryPackages({
    required String inventoryItemId,
    required String idempotencyKey,
    required int packageCount,
    int? unitCost,
    int? packageCost,
    DateTime? supplierExpiresAt,
    String? reference,
  }) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/api/v1/inventory/items/${Uri.encodeComponent(inventoryItemId)}/packages',
      data: {
        'idempotencyKey': idempotencyKey,
        'packageCount': packageCount,
        if (unitCost != null) 'unitCost': unitCost,
        if (packageCost != null) 'packageCost': packageCost,
        if (supplierExpiresAt != null)
          'supplierExpiresAt':
              '${supplierExpiresAt.year.toString().padLeft(4, '0')}-${supplierExpiresAt.month.toString().padLeft(2, '0')}-${supplierExpiresAt.day.toString().padLeft(2, '0')}',
        if (reference != null && reference.trim().isNotEmpty)
          'reference': reference.trim(),
      },
      options: _authOptions(),
    );
    return response.data!;
  }

  Future<Map<String, dynamic>> openInventoryPackage({
    required String packageLotId,
    required String idempotencyKey,
  }) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/api/v1/inventory/packages/${Uri.encodeComponent(packageLotId)}/open',
      data: {'idempotencyKey': idempotencyKey},
      options: _authOptions(),
    );
    return response.data!;
  }

  Future<Map<String, dynamic>> discardInventoryPackage({
    required String packageId,
    required String idempotencyKey,
    required String reason,
    int? packageCount,
  }) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/api/v1/inventory/packages/${Uri.encodeComponent(packageId)}/discard',
      data: {
        'idempotencyKey': idempotencyKey,
        'reason': reason,
        if (packageCount != null) 'packageCount': packageCount,
      },
      options: _authOptions(),
    );
    return response.data!;
  }

  Future<List<Map<String, dynamic>>> fetchInventoryMovements({
    String? inventoryItemId,
    DateTime? from,
    DateTime? to,
  }) async {
    final response = await _dio.get<List<dynamic>>(
      '/api/v1/inventory/movements',
      queryParameters: {
        if (inventoryItemId != null) 'inventoryItemId': inventoryItemId,
        if (from != null) 'from': from.toUtc().toIso8601String(),
        if (to != null) 'to': to.toUtc().toIso8601String(),
      },
      options: _authOptions(),
    );
    return (response.data ?? const [])
        .map((movement) => Map<String, dynamic>.from(movement as Map))
        .toList(growable: false);
  }

  Future<List<Map<String, dynamic>>> fetchInventoryRecipes() async {
    final response = await _dio.get<List<dynamic>>(
      '/api/v1/inventory/recipes',
      options: _authOptions(),
    );
    return (response.data ?? const [])
        .map((recipe) => Map<String, dynamic>.from(recipe as Map))
        .toList(growable: false);
  }

  Future<Map<String, dynamic>> createInventoryRecipe({
    required String name,
    required String category,
    String? menuCode,
    bool createMenu = false,
    int? targetMarginPercent,
    int? salePrice,
    double? targetYieldMl,
    String? brewBaseId,
    required List<Map<String, Object?>> lines,
    List<Map<String, Object?>> components = const [],
    List<Map<String, Object?>> modifierGroups = const [],
    List<Map<String, Object?>> sizeVariants = const [],
  }) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/api/v1/inventory/recipes',
      data: {
        'name': name,
        'category': category,
        if (menuCode != null) 'menuCode': menuCode,
        'createMenu': createMenu,
        if (targetMarginPercent != null)
          'targetMarginPercent': targetMarginPercent,
        if (salePrice != null) 'salePrice': salePrice,
        'targetYieldMl': targetYieldMl,
        if (brewBaseId != null) 'brewBaseId': brewBaseId,
        'lines': lines,
        'components': components,
        if (modifierGroups.isNotEmpty) 'modifierGroups': modifierGroups,
        'sizeVariants': sizeVariants,
      },
      options: _authOptions(),
    );
    return response.data!;
  }

  Future<List<Map<String, dynamic>>> listBrewBases() async {
    final response = await _dio.get<List<dynamic>>(
      '/api/v1/inventory/brew-bases',
      options: _authOptions(),
    );
    return (response.data ?? const [])
        .map((base) => Map<String, dynamic>.from(base as Map))
        .toList(growable: false);
  }

  Future<Map<String, dynamic>> createBrewBase({
    required String name,
    required String inventoryItemId,
    required double doseGram,
    required double yieldMl,
    String method = 'NORMALE',
  }) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/api/v1/inventory/brew-bases',
      data: {
        'name': name,
        'inventoryItemId': inventoryItemId,
        'doseGram': doseGram,
        'yieldMl': yieldMl,
        'method': method,
      },
      options: _authOptions(),
    );
    return response.data!;
  }

  Future<Map<String, dynamic>> deleteInventoryRecipe(String id) async {
    final response = await _dio.delete<Map<String, dynamic>>(
      '/api/v1/inventory/recipes/${Uri.encodeComponent(id)}',
      options: _authOptions(),
    );
    return response.data!;
  }

  Future<Map<String, dynamic>> updateInventoryRecipe({
    required String id,
    required String name,
    required String category,
    String? menuCode,
    bool createMenu = false,
    int? targetMarginPercent,
    int? salePrice,
    double? targetYieldMl,
    String? brewBaseId,
    required List<Map<String, Object?>> lines,
    List<Map<String, Object?>> components = const [],
    List<Map<String, Object?>> modifierGroups = const [],
    List<Map<String, Object?>> sizeVariants = const [],
  }) async {
    final response = await _dio.patch<Map<String, dynamic>>(
      '/api/v1/inventory/recipes/${Uri.encodeComponent(id)}',
      data: {
        'name': name,
        'category': category,
        if (menuCode != null) 'menuCode': menuCode,
        'createMenu': createMenu,
        if (targetMarginPercent != null)
          'targetMarginPercent': targetMarginPercent,
        if (salePrice != null) 'salePrice': salePrice,
        'targetYieldMl': targetYieldMl,
        if (brewBaseId != null) 'brewBaseId': brewBaseId,
        'lines': lines,
        'components': components,
        if (modifierGroups.isNotEmpty) 'modifierGroups': modifierGroups,
        'sizeVariants': sizeVariants,
      },
      options: _authOptions(),
    );
    return response.data!;
  }

  Future<List<Map<String, dynamic>>> replaceInventoryRecipe(
    String menuCode,
    List<Map<String, Object?>> lines,
  ) async {
    final response = await _dio.put<List<dynamic>>(
      '/api/v1/menu/${Uri.encodeComponent(menuCode)}/recipe',
      data: {'lines': lines},
      options: _authOptions(),
    );
    return (response.data ?? const [])
        .map((line) => Map<String, dynamic>.from(line as Map))
        .toList(growable: false);
  }

  Future<Map<String, dynamic>> receiveManualStock({
    required String idempotencyKey,
    String? reference,
    required List<Map<String, Object?>> lines,
  }) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/api/v1/inventory/receipts/manual',
      data: {
        'idempotencyKey': idempotencyKey,
        if (reference != null && reference.isNotEmpty) 'reference': reference,
        'lines': lines,
      },
      options: _authOptions(),
    );
    return response.data!;
  }

  Future<Map<String, dynamic>> adjustInventoryStock({
    required String inventoryItemId,
    required String idempotencyKey,
    required double quantityDelta,
    required String reason,
    int? unitCostOverride,
  }) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/api/v1/inventory/items/${Uri.encodeComponent(inventoryItemId)}/adjustments',
      data: {
        'idempotencyKey': idempotencyKey,
        'quantityDelta': quantityDelta,
        'reason': reason,
        if (unitCostOverride != null) 'unitCostOverride': unitCostOverride,
      },
      options: _authOptions(),
    );
    return response.data!;
  }

  Future<Map<String, dynamic>> fetchSalesReport({
    String? from,
    String? to,
    bool allHistory = false,
    bool ownerAnalysis = false,
  }) async {
    if ((from == null) != (to == null)) {
      throw ArgumentError('Tanggal mulai dan akhir harus diisi bersamaan');
    }
    if (allHistory && (from != null || to != null)) {
      throw ArgumentError('Semua histori tidak dapat digabung dengan tanggal');
    }
    final response = await _dio.get<Map<String, dynamic>>(
      '/api/v1/reports/sales${ownerAnalysis ? '/analysis' : ''}',
      queryParameters: {
        if (from != null) 'from': from,
        if (to != null) 'to': to,
        if (allHistory) 'allHistory': 'true',
      },
      options: _authOptions(),
    );
    final data = response.data;
    if (data == null || data['summary'] is! Map) {
      throw const FormatException(
          'Data laporan penjualan tidak sesuai');
    }
    return data;
  }

  /// Omzet hari ini dan kemarin pada jam yang sama.
  Future<Map<String, dynamic>> fetchSalesComparison({
    String? day,
    String? until,
  }) async {
    final response = await _dio.get<Map<String, dynamic>>(
      '/api/v1/analytics/sales-comparison',
      queryParameters: {
        if (day != null) 'day': day,
        if (until != null) 'until': until,
      },
      options: _authOptions(),
    );
    final data = response.data;
    if (data == null || data['current'] is! Map || data['previous'] is! Map) {
      throw const FormatException('Data pembanding penjualan tidak sesuai');
    }
    return data;
  }

  /// Penjualan per hari dan per jam.
  Future<List<Map<String, dynamic>>> fetchSalesHourly({
    required String from,
    required String to,
  }) async {
    final response = await _dio.get<Map<String, dynamic>>(
      '/api/v1/analytics/sales-hourly',
      queryParameters: {'from': from, 'to': to},
      options: _authOptions(),
    );
    final rows = response.data?['rows'];
    if (rows is! List) {
      throw const FormatException('Data penjualan per jam tidak sesuai');
    }
    return rows
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList(growable: false);
  }

  /// Pembayaran per hari dan menu terlaris. Menu memakai 28 hari terakhir
  /// dalam rentang yang diminta.
  Future<Map<String, dynamic>> fetchSalesBreakdown({
    required String from,
    required String to,
  }) async {
    final response = await _dio.get<Map<String, dynamic>>(
      '/api/v1/analytics/sales-breakdown',
      queryParameters: {'from': from, 'to': to},
      options: _authOptions(),
    );
    final data = response.data;
    if (data == null) {
      throw const FormatException('Rincian penjualan tidak sesuai');
    }
    return data;
  }

  /// Baris penjualan harian, termasuk `targetAmount` per hari.
  Future<List<Map<String, dynamic>>> fetchSalesDailyRows({
    required String from,
    required String to,
  }) async {
    final response = await _dio.get<Map<String, dynamic>>(
      '/api/v1/analytics/sales-daily',
      queryParameters: {'from': from, 'to': to},
      options: _authOptions(),
    );
    final rows = response.data?['rows'];
    if (rows is! List) {
      throw const FormatException('Data penjualan harian tidak sesuai');
    }
    return rows
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList(growable: false);
  }

  Future<Map<String, dynamic>> fetchAnalyticsReport({
    required String from,
    required String to,
  }) async {
    final query = {'from': from, 'to': to};
    final responses = await Future.wait([
      _dio.get<Map<String, dynamic>>(
        '/api/v1/analytics/sales-daily',
        queryParameters: query,
        options: _authOptions(),
      ),
      _dio.get<Map<String, dynamic>>(
        '/api/v1/analytics/stock-consumption',
        queryParameters: query,
        options: _authOptions(),
      ),
      _dio.get<Map<String, dynamic>>(
        '/api/v1/analytics/menu-monthly',
        queryParameters: query,
        options: _authOptions(),
      ),
      _dio.get<Map<String, dynamic>>(
        '/api/v1/analytics/freshness',
        options: _authOptions(),
      ),
    ]);
    final daily = responses[0].data;
    final consumption = responses[1].data;
    final menuMonthly = responses[2].data;
    final freshness = responses[3].data;
    if (daily?['rows'] is! List ||
        consumption?['rows'] is! List ||
        menuMonthly?['rows'] is! List) {
      throw const FormatException('Data analisis tidak sesuai');
    }
    return {
      'salesDaily': daily!['rows'],
      'stockConsumption': consumption!['rows'],
      'menuMonthly': menuMonthly!['rows'],
      'freshness': freshness ?? const <String, dynamic>{},
    };
  }

  Future<Map<String, dynamic>> fetchOutletSettings() async {
    final response = await _dio.get<Map<String, dynamic>>(
      '/api/v1/outlet-settings',
      options: _authOptions(),
    );
    return response.data ?? const {};
  }

  Future<List<Map<String, dynamic>>> putRevenueTarget({
    required String effectiveFrom,
    required int amount,
  }) async {
    final response = await _dio.put<List<dynamic>>(
      '/api/v1/outlet-settings/revenue-targets',
      data: {'effectiveFrom': effectiveFrom, 'amount': amount},
      options: _authOptions(),
    );
    return _settingsRows(response.data);
  }

  Future<List<Map<String, dynamic>>> deleteRevenueTarget(
      String effectiveFrom) async {
    final response = await _dio.delete<List<dynamic>>(
      '/api/v1/outlet-settings/revenue-targets/$effectiveFrom',
      options: _authOptions(),
    );
    return _settingsRows(response.data);
  }

  Future<List<Map<String, dynamic>>> putBusinessHours(
      List<Map<String, Object>> hours) async {
    final response = await _dio.put<List<dynamic>>(
      '/api/v1/outlet-settings/business-hours',
      data: {'hours': hours},
      options: _authOptions(),
    );
    return _settingsRows(response.data);
  }

  List<Map<String, dynamic>> _settingsRows(List<dynamic>? data) =>
      (data ?? const [])
          .whereType<Map>()
          .map((row) => Map<String, dynamic>.from(row))
          .toList(growable: false);

  Future<Uint8List> exportOutletWorkbook() async {
    final response = await _dio.get<List<int>>(
      '/api/v1/data-transfer/outlet/export',
      options: _authOptions().copyWith(responseType: ResponseType.bytes),
    );
    final data = response.data;
    if (data == null || data.isEmpty) {
      throw const FormatException('File backup tidak diterima');
    }
    return Uint8List.fromList(data);
  }

  Future<Uint8List> exportStockUsageReport({
    String? from,
    String? to,
  }) async {
    if ((from == null) != (to == null)) {
      throw ArgumentError('Tanggal mulai dan akhir harus diisi bersamaan');
    }
    final response = await _dio.get<List<int>>(
      '/api/v1/data-transfer/outlet/stock-usage-report',
      queryParameters: {
        if (from != null) 'from': from,
        if (to != null) 'to': to,
      },
      options: _authOptions().copyWith(responseType: ResponseType.bytes),
    );
    final data = response.data;
    if (data == null || data.isEmpty) {
      throw const FormatException('Laporan tidak diterima');
    }
    return Uint8List.fromList(data);
  }

  Future<Map<String, dynamic>> previewOutletWorkbook(Uint8List bytes) async =>
      _uploadOutletWorkbook('/api/v1/data-transfer/outlet/preview', bytes);

  Future<Map<String, dynamic>> importOutletWorkbook(Uint8List bytes) async =>
      _uploadOutletWorkbook('/api/v1/data-transfer/outlet/import', bytes);

  Future<Map<String, dynamic>> _uploadOutletWorkbook(
      String path, Uint8List bytes) async {
    final response = await _dio.post<Map<String, dynamic>>(
      path,
      data: FormData.fromMap({
        'file': MultipartFile.fromBytes(
          bytes,
          filename: 'hallo-kafein-outlet.xlsx',
          contentType: DioMediaType('application',
              'vnd.openxmlformats-officedocument.spreadsheetml.sheet'),
        ),
      }),
      options: _authOptions(),
    );
    return response.data ??
        (throw const FormatException('Respons transfer kosong'));
  }

  Future<List<Map<String, dynamic>>> fetchDiscountPresets() async {
    final response = await _dio.get<List<dynamic>>(
      '/api/v1/inventory/discount-presets',
      options: _authOptions(),
    );
    final rows = response.data;
    if (rows == null) return const [];
    return rows
        .map((row) => Map<String, dynamic>.from(row as Map))
        .toList(growable: false);
  }

  Future<Map<String, dynamic>> saveDiscountPreset(Map<String, Object?> preset,
      {String? id}) async {
    final response = id == null
        ? await _dio.post<Map<String, dynamic>>(
            '/api/v1/inventory/discount-presets',
            data: preset,
            options: _authOptions())
        : await _dio.patch<Map<String, dynamic>>(
            '/api/v1/inventory/discount-presets/${Uri.encodeComponent(id)}',
            data: preset,
            options: _authOptions());
    return response.data!;
  }

  Future<void> archiveDiscountPreset(String id) async {
    await _dio.delete<void>(
        '/api/v1/inventory/discount-presets/${Uri.encodeComponent(id)}',
        options: _authOptions());
  }

  Future<Map<String, dynamic>> quoteDiscount(
      List<Map<String, Object?>> lines) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/api/v1/orders/discount-quote',
      data: {'lines': lines},
      options: _authOptions(),
    );
    return response.data!;
  }

  Future<PosOrder> createOrder(PosOrder order) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/api/v1/orders',
      data: _orderPayload(order),
      options: _authOptions(),
    );
    return _decodeOrder(response.data!);
  }

  /// Mengalirkan riwayat server halaman demi halaman supaya pemanggil dapat
  /// menyimpannya bertahap tanpa menahan seluruh riwayat di memori.
  Future<void> forEachOrderPage({
    DateTime? from,
    DateTime? to,
    required Future<void> Function(List<PosOrder> orders) onPage,
  }) async {
    final seenCursors = <String>{};
    String? cursor;
    do {
      final response = await _dio.get<Map<String, dynamic>>(
        '/api/v1/orders',
        queryParameters: {
          if (from != null) 'from': from.toUtc().toIso8601String(),
          if (to != null) 'to': to.toUtc().toIso8601String(),
          'limit': 500,
          if (cursor != null) 'cursor': cursor,
        },
        options: _authOptions(),
      );
      final body = response.data!;
      final page = (body['orders'] as List<dynamic>)
          .map((order) => _decodeOrder(order as Map<String, dynamic>))
          .toList(growable: false);
      await onPage(page);
      final nextCursor = body['nextCursor'] as String?;
      if (nextCursor != null && !seenCursors.add(nextCursor)) {
        throw const FormatException('Orders API returned a repeated cursor');
      }
      cursor = nextCursor;
    } while (cursor != null);
  }

  Future<List<PosOrder>> fetchOrders({DateTime? from, DateTime? to}) async {
    final result = <PosOrder>[];
    await forEachOrderPage(
      from: from,
      to: to,
      onPage: (orders) async => result.addAll(orders),
    );
    return result;
  }

  Future<Map<String, dynamic>> recordVoid(
    String id,
    String reason,
    String idempotencyKey,
  ) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/api/v1/orders/${Uri.encodeComponent(id)}/void',
      data: {'reason': reason, 'idempotencyKey': idempotencyKey},
      options: _authOptions(),
    );
    return response.data!;
  }

  Future<Map<String, dynamic>> recordRefund(
    String id,
    String reason,
    String idempotencyKey, {
    int? amount,
    List<Map<String, Object?>>? lines,
  }) async {
    final response = await _dio.post<Map<String, dynamic>>(
      '/api/v1/orders/${Uri.encodeComponent(id)}/refunds',
      data: {
        'reason': reason,
        'idempotencyKey': idempotencyKey,
        if (amount != null) 'amount': amount,
        if (lines != null) 'lines': lines,
      },
      options: _authOptions(),
    );
    return response.data!;
  }

  Future<PosOrder> updateFulfillment(
    String id,
    FulfillmentStatus status,
  ) async {
    final response = await _dio.patch<Map<String, dynamic>>(
      '/api/v1/orders/${Uri.encodeComponent(id)}/fulfillment',
      data: {'fulfillmentStatus': status.name.toUpperCase()},
      options: _authOptions(),
    );
    return _decodeOrder(response.data!);
  }

  Future<void> setSessionToken(String token) async {
    _token = token;
    await _storage.write(_accessTokenKey, token);
  }

  Future<void> clearSession() async {
    _token = null;
    await Future.wait([
      _storage.delete(_accessTokenKey),
      _storage.delete(_cachedSessionKey),
    ]);
  }

  bool _hasValidUser(Object? user) {
    const userFields = [
      'id',
      'email',
      'name',
      'role',
      'accountRole',
      'outletId',
      'outletName',
    ];
    return user is Map<String, dynamic> &&
        userFields.every((field) =>
            user[field] is String && (user[field] as String).isNotEmpty) &&
        const ['OWNER', 'BARISTA'].contains(user['role']) &&
        const ['OWNER', 'BARISTA'].contains(user['accountRole']) &&
        (user['role'] != 'OWNER' || user['accountRole'] == 'OWNER');
  }

  bool _isTransportFailure(DioExceptionType type) =>
      type == DioExceptionType.connectionTimeout ||
      type == DioExceptionType.sendTimeout ||
      type == DioExceptionType.receiveTimeout ||
      type == DioExceptionType.connectionError;

  Future<void> _storeCachedSession(Map<String, dynamic> session) async {
    final user = session['user'];
    final expiresAt = session['expiresAt'];
    if (expiresAt is! String || !_hasValidUser(user)) {
      throw const FormatException(
          'Authentication API returned an invalid session');
    }
    await _storage.write(
      _cachedSessionKey,
      jsonEncode({
        'expiresAt': expiresAt,
        'user': user,
      }),
    );
  }

  Options _authOptions() => Options(
        headers:
            _token == null ? const {} : {'Authorization': 'Bearer $_token'},
      );

  Map<String, Object?> _orderPayload(PosOrder order) => {
        'idempotencyKey': order.id,
        'createdAt': order.createdAt.toUtc().toIso8601String(),
        'paymentMethod': order.paymentMethod.name.toUpperCase(),
        if (order.paymentMethod == PaymentMethod.cash)
          'amountReceived': order.amountReceived,
        'lines': order.lines
            .map((line) => {
                  'productId': line.productId,
                  'quantity': line.quantity,
                  'modifierIds': line.modifierIds,
                  'options': line.options,
                  if (line.sizeVariantId != null)
                    'sizeVariantId': line.sizeVariantId,
                })
            .toList(growable: false),
      };

  PosOrder _decodeOrder(Map<String, dynamic> json) => PosOrder.fromJson({
        ...json,
        'syncStatus': 'synced',
      });

  Future<void> close() async {
    _dio.close(force: true);
  }
}
