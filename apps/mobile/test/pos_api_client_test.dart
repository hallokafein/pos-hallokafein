import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hallo_kafein_pos/features/pos/pos_api_client.dart';

void main() {
  late _MemoryTokenStorage storage;
  late _FakeAdapter adapter;
  late PosApiClient client;

  setUp(() {
    storage = _MemoryTokenStorage()..values['pos_access_token'] = 'saved-token';
    adapter = _FakeAdapter((request) async => ResponseBody.fromString(
          jsonEncode({
            'expiresAt': DateTime.now()
                .add(const Duration(days: 1))
                .toUtc()
                .toIso8601String(),
            'user': {
              'id': 'user-id',
              'email': 'owner@example.com',
              'name': 'Owner',
              'role': 'OWNER',
              'accountRole': 'OWNER',
              'outletId': 'outlet-id',
              'outletName': 'Outlet',
            },
          }),
          200,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType]
          },
        ));
    final dio = Dio(BaseOptions(baseUrl: 'https://pos.example.test'))
      ..httpClientAdapter = adapter;
    client = PosApiClient(
        baseUrl: 'https://pos.example.test', storage: storage, dio: dio);
  });

  tearDown(() async => client.close());

  test('uploads workbook bytes for preview and import with the saved session',
      () async {
    await client.setSessionToken('owner-token');
    final bytes = Uint8List.fromList([80, 75, 3, 4]);
    adapter.onRequest = (request, requestBytes) {
      expect(request.headers['Authorization'], 'Bearer owner-token');
      expect(request.data, isA<FormData>());
      expect((request.data as FormData).files.single.key, 'file');
      expect(requestBytes, containsAll(bytes));
    };
    adapter.respond = (_) async => ResponseBody.fromString(
          jsonEncode({'safeToImport': true, 'additions': 1}),
          201,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        );

    final preview = await client.previewOutletWorkbook(bytes);
    expect(preview['safeToImport'], isTrue);
    expect(adapter.lastRequest?.path, '/api/v1/data-transfer/outlet/preview');
    expect(adapter.lastRequest?.method, 'POST');
    expect(adapter.lastRequest?.headers['Authorization'], 'Bearer owner-token');
    expect(adapter.lastRequest?.data, isA<FormData>());
    expect((adapter.lastRequest?.data as FormData).files.single.key, 'file');

    await client.importOutletWorkbook(bytes);
    expect(adapter.lastRequest?.path, '/api/v1/data-transfer/outlet/import');
  });

  test('exports the full report with an optional UTC range', () async {
    adapter.respond = (_) async => ResponseBody.fromBytes(
          [80, 75, 3, 4],
          200,
          headers: {
            Headers.contentTypeHeader: [
              'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
            ],
          },
        );
    final bytes = await client.exportStockUsageReport(
      from: '2026-10-05',
      to: '2026-10-06',
    );
    expect(bytes, [80, 75, 3, 4]);
    expect(adapter.lastRequest?.path,
        '/api/v1/data-transfer/outlet/stock-usage-report');
    expect(adapter.lastRequest?.queryParameters, {
      'from': '2026-10-05',
      'to': '2026-10-06',
    });
    await expectLater(
      client.exportStockUsageReport(from: '2026-10-05'),
      throwsArgumentError,
    );
  });

  test('fetches role-safe summary and Owner analysis for explicit period',
      () async {
    await client.setSessionToken('report-token');
    adapter.respond = (_) async => ResponseBody.fromString(
          jsonEncode({
            'summary': {'transactions': 3}
          }),
          200,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType]
          },
        );

    final summary = await client.fetchSalesReport(
      from: '2026-10-01',
      to: '2026-10-07',
    );
    expect(summary['summary'], {'transactions': 3});
    expect(adapter.lastRequest?.path, '/api/v1/reports/sales');
    expect(adapter.lastRequest?.queryParameters, {
      'from': '2026-10-01',
      'to': '2026-10-07',
    });
    expect(
        adapter.lastRequest?.headers['Authorization'], 'Bearer report-token');

    await client.fetchSalesReport(ownerAnalysis: true);
    expect(adapter.lastRequest?.path, '/api/v1/reports/sales/analysis');
    expect(adapter.lastRequest?.queryParameters, isEmpty);

    await client.fetchSalesReport(allHistory: true);
    expect(adapter.lastRequest?.path, '/api/v1/reports/sales');
    expect(adapter.lastRequest?.queryParameters, {'allHistory': 'true'});
    await expectLater(
      client.fetchSalesReport(from: '2026-10-01'),
      throwsArgumentError,
    );
  });

  test('fetches forecast for the selected inventory item with auth', () async {
    await client.setSessionToken('forecast-token');
    adapter.respond = (_) async => ResponseBody.fromString(
          jsonEncode({'inventoryItemId': 'item-1', 'forecast': {}}),
          200,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType],
          },
        );

    final result = await client.fetchForecast('item-1');

    expect(result['inventoryItemId'], 'item-1');
    expect(adapter.lastRequest?.path, '/api/v1/analytics/forecast');
    expect(adapter.lastRequest?.queryParameters, {'inventoryItemId': 'item-1'});
    expect(
        adapter.lastRequest?.headers['Authorization'], 'Bearer forecast-token');
  });

  test('restores identity from server and sends saved token as bearer',
      () async {
    final session = await client.restoreSession();

    expect(session?['accessToken'], 'saved-token');
    expect((session?['user'] as Map<String, dynamic>)['outletId'], 'outlet-id');
    expect(client.isAuthenticated, isTrue);
    expect(adapter.lastRequest?.method, 'GET');
    expect(adapter.lastRequest?.path, '/api/v1/auth/session');
    expect(adapter.lastRequest?.headers['Authorization'], 'Bearer saved-token');
    expect(storage.values['pos_access_token'], 'saved-token');
  });

  test('logout revokes the remote session and clears the local token',
      () async {
    await client.restoreSession();
    adapter.respond = (_) async => ResponseBody.fromString(
          jsonEncode({'status': 'ok'}),
          200,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType]
          },
        );

    await client.logout();

    expect(adapter.lastRequest?.method, 'POST');
    expect(adapter.lastRequest?.path, '/api/v1/auth/logout');
    expect(adapter.lastRequest?.headers['Authorization'], 'Bearer saved-token');
    expect(client.isAuthenticated, isFalse);
    expect(storage.values, isEmpty);
  });

  test('clears the local token before a logout request can hang', () async {
    await client.restoreSession();
    final pendingResponse = Completer<ResponseBody>();
    adapter.respond = (_) => pendingResponse.future;

    final logout = client.logout();
    await Future<void>.delayed(Duration.zero);
    expect(client.isAuthenticated, isFalse);
    expect(storage.values, isEmpty);
    pendingResponse.complete(ResponseBody.fromString(
      jsonEncode({'status': 'ok'}),
      200,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType]
      },
    ));
    await logout;
  });

  test('clears a persisted token when the session response is malformed',
      () async {
    adapter.respond = (_) async => ResponseBody.fromString(
          jsonEncode({
            'user': {'role': 'OWNER'}
          }),
          200,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType]
          },
        );

    expect(await client.restoreSession(), isNull);
    expect(client.isAuthenticated, isFalse);
    expect(storage.values, isEmpty);
  });

  test(
      'does not admit a cached session while offline and retains token for retry',
      () async {
    storage.values['pos_cached_session'] = jsonEncode({
      'expiresAt':
          DateTime.now().add(const Duration(days: 1)).toUtc().toIso8601String(),
      'user': {
        'id': 'user-id',
        'email': 'owner@example.com',
        'name': 'Owner',
        'role': 'OWNER',
        'accountRole': 'OWNER',
        'outletId': 'outlet-id',
        'outletName': 'Outlet',
      },
    });
    adapter.respond = (_) async => throw DioException(
          requestOptions: RequestOptions(path: '/api/v1/auth/session'),
          type: DioExceptionType.connectionTimeout,
        );

    await expectLater(client.restoreSession(), throwsA(isA<DioException>()));

    expect(client.isAuthenticated, isFalse);
    expect(client.isOfflineSession, isFalse);
    expect(storage.values['pos_access_token'], 'saved-token');
    expect(storage.values['pos_cached_session'], isNotNull);
  });

  test('clears an expired cached session when the API is unreachable',
      () async {
    storage.values['pos_cached_session'] = jsonEncode({
      'expiresAt': DateTime.now()
          .subtract(const Duration(minutes: 1))
          .toUtc()
          .toIso8601String(),
      'user': {
        'id': 'user-id',
        'email': 'owner@example.com',
        'name': 'Owner',
        'role': 'OWNER',
        'accountRole': 'OWNER',
        'outletId': 'outlet-id',
        'outletName': 'Outlet',
      },
    });
    adapter.respond = (_) async => throw DioException(
          requestOptions: RequestOptions(path: '/api/v1/auth/session'),
          type: DioExceptionType.connectionTimeout,
        );

    await expectLater(client.restoreSession(), throwsA(isA<DioException>()));
    expect(client.isAuthenticated, isFalse);
    expect(client.isOfflineSession, isFalse);
    expect(storage.values['pos_access_token'], 'saved-token');
    expect(storage.values['pos_cached_session'], isNotNull);
  });

  test('does not admit a corrupt cached session while the API is unreachable',
      () async {
    storage.values['pos_cached_session'] = '{invalid-json';
    adapter.respond = (_) async => throw DioException(
          requestOptions: RequestOptions(path: '/api/v1/auth/session'),
          type: DioExceptionType.connectionError,
        );

    await expectLater(client.restoreSession(), throwsA(isA<DioException>()));
    expect(client.isAuthenticated, isFalse);
    expect(client.isOfflineSession, isFalse);
    expect(storage.values['pos_access_token'], 'saved-token');
    expect(storage.values['pos_cached_session'], '{invalid-json');
  });

  test('does not use the cached session for a non-401 HTTP failure', () async {
    storage.values['pos_cached_session'] = jsonEncode({
      'expiresAt':
          DateTime.now().add(const Duration(days: 1)).toUtc().toIso8601String(),
      'user': {
        'id': 'user-id',
        'email': 'owner@example.com',
        'name': 'Owner',
        'role': 'OWNER',
        'accountRole': 'OWNER',
        'outletId': 'outlet-id',
        'outletName': 'Outlet',
      },
    });
    adapter.respond = (_) async => ResponseBody.fromString(
          jsonEncode({'message': 'Service unavailable'}),
          503,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType]
          },
        );

    await expectLater(client.restoreSession(), throwsA(isA<DioException>()));
    expect(client.isAuthenticated, isTrue);
    expect(client.isOfflineSession, isFalse);
    expect(storage.values['pos_cached_session'], isNotNull);
  });

  test(
      'sends direct recipe lines and subrecipe components on create and update',
      () async {
    await client.setSessionToken('recipe-token');
    adapter.respond = (_) async => ResponseBody.fromString(
          jsonEncode({'id': 'recipe-1'}),
          200,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType]
          },
        );
    final lines = <Map<String, Object?>>[
      {'inventoryItemId': 'milk-id', 'quantity': 150},
    ];
    final components = <Map<String, Object?>>[
      {'recipeId': 'espresso-recipe', 'quantity': 1},
    ];
    final sizeVariants = <Map<String, Object?>>[
      {
        'name': 'Large',
        'lines': [
          {'inventoryItemId': 'cup-id', 'quantity': 1},
        ],
      },
    ];

    await client.createInventoryRecipe(
      name: 'Latte',
      category: 'Coffee',
      menuCode: 'latte',
      lines: lines,
      components: components,
      sizeVariants: sizeVariants,
    );
    expect(adapter.lastRequest?.method, 'POST');
    expect(adapter.lastRequest?.path, '/api/v1/inventory/recipes');
    expect(adapter.lastRequest?.data, {
      'name': 'Latte',
      'category': 'Coffee',
      'menuCode': 'latte',
      'createMenu': false,
      'lines': lines,
      'components': components,
      'sizeVariants': sizeVariants,
    });
    expect(
        adapter.lastRequest?.headers['Authorization'], 'Bearer recipe-token');

    await client.updateInventoryRecipe(
      id: 'latte-recipe',
      name: 'Latte',
      category: 'Coffee',
      menuCode: 'latte',
      lines: lines,
      components: components,
      sizeVariants: sizeVariants,
      modifierGroups: [
        {
          'groupId': 'milk',
          'modifierIds': ['oat'],
          'required': false,
          'minSelections': 0,
          'maxSelections': 1,
        },
      ],
    );
    expect(adapter.lastRequest?.method, 'PATCH');
    expect(adapter.lastRequest?.path, '/api/v1/inventory/recipes/latte-recipe');
    expect(adapter.lastRequest?.data, containsPair('components', components));
    expect(adapter.lastRequest?.data, containsPair('lines', lines));
    expect(
        adapter.lastRequest?.data, containsPair('sizeVariants', sizeVariants));
    expect(
        adapter.lastRequest?.data,
        containsPair('modifierGroups', [
          {
            'groupId': 'milk',
            'modifierIds': ['oat'],
            'required': false,
            'minSelections': 0,
            'maxSelections': 1,
          },
        ]));
  });

  test('includes reusable modifier configuration when saving recipes',
      () async {
    await client.setSessionToken('recipe-token');
    adapter.respond = (_) async => ResponseBody.fromString(
          jsonEncode({'id': 'recipe-1'}),
          200,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType]
          },
        );
    final modifierGroups = <Map<String, Object?>>[
      {
        'groupId': 'milk',
        'modifierIds': ['oat'],
        'required': false,
        'minSelections': 0,
        'maxSelections': 1,
      },
    ];

    await client.createInventoryRecipe(
      name: 'Latte',
      category: 'Coffee',
      createMenu: true,
      lines: [
        {'inventoryItemId': 'beans', 'quantity': 18},
      ],
      modifierGroups: modifierGroups,
    );
    expect(adapter.lastRequest?.data,
        containsPair('modifierGroups', modifierGroups));
  });

  test('clears an expired persisted token when the API rejects it', () async {
    adapter.respond = (_) async => ResponseBody.fromString(
          jsonEncode({'message': 'Session expired'}),
          401,
          headers: {
            Headers.contentTypeHeader: [Headers.jsonContentType]
          },
        );

    await expectLater(client.restoreSession(), throwsA(isA<DioException>()));

    expect(client.isAuthenticated, isFalse);
    expect(storage.values, isEmpty);
  });
}

class _MemoryTokenStorage implements PosTokenStorage {
  final Map<String, String> values = {};

  @override
  Future<String?> read(String key) async => values[key];

  @override
  Future<void> write(String key, String value) async => values[key] = value;

  @override
  Future<void> delete(String key) async => values.remove(key);
}

class _FakeAdapter implements HttpClientAdapter {
  _FakeAdapter(this.respond);

  Future<ResponseBody> Function(RequestOptions request) respond;
  void Function(RequestOptions request, List<int> bytes)? onRequest;
  RequestOptions? lastRequest;

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    lastRequest = options;
    final body = requestStream == null
        ? <int>[]
        : await requestStream
            .fold<List<int>>(<int>[], (all, chunk) => all..addAll(chunk));
    onRequest?.call(options, body);
    return respond(options);
  }

  @override
  void close({bool force = false}) {}
}
