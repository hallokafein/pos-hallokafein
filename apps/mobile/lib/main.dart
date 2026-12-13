import 'dart:async';
import 'dart:math' as math;
import 'dart:ui' show ImageFilter;

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'data/local/app_database.dart';
import 'features/pos/auth_screen.dart';
import 'features/pos/cashier_screen.dart';
import 'features/pos/checkout_screen.dart';
import 'features/pos/discount_provider.dart';
import 'features/pos/pos_controller.dart';
import 'features/pos/owner_inventory_screen.dart';
import 'features/pos/pos_models.dart';
import 'features/pos/pos_api_client.dart';
import 'features/pos/pos_order_repository.dart';
import 'features/pos/pos_session.dart';
import 'features/pos/queue_history_screen.dart';
import 'features/pos/rnd_screen.dart';
import 'shared/app_theme.dart';
import 'shared/motion.dart';
import 'shared/brand_cat_icon.dart';

void main() => runApp(const ProviderScope(child: HalloKafeinApp()));

final posConnectivityProvider = Provider<bool>((ref) {
  final pos = ref.watch(posControllerProvider).value ?? const PosState();
  return pos.isOnline;
});

final posOrderRepositoryProvider = Provider<PosOrderRepository>((ref) {
  final api = ref.watch(posApiClientProvider);
  final outletId =
      ref.watch(posSessionProvider.select((session) => session?.outletId));
  final repository = kIsWeb
      ? MemoryPosOrderRepository(api: outletId == null ? null : api)
      : (DriftPosOrderRepository(
          outletId == null
              ? AppDatabase.forDemo()
              : AppDatabase.forOutlet(outletId),
        )..api = outletId == null ? null : api);
  ref.onDispose(repository.close);
  return repository;
});

GoRouter _createRouter(
  AppRole role, {
  required VoidCallback onLogout,
  required ValueChanged<BuildContext> onOwnerModeAction,
  required ValueChanged<BuildContext> onRndAction,
  required bool canUnlockOwner,
  required bool canViewInventory,
}) =>
    GoRouter(
      initialLocation: '/',
      routes: [
        StatefulShellRoute.indexedStack(
          builder: (_, __, navigationShell) => PosShell(
            navigationShell: navigationShell,
            role: role,
            onLogout: onLogout,
            onOwnerModeAction: onOwnerModeAction,
            onRndAction: onRndAction,
            canUnlockOwner: canUnlockOwner,
            canViewInventory: canViewInventory,
          ),
          branches: [
            StatefulShellBranch(routes: [
              GoRoute(path: '/', builder: (_, __) => const CashierRoute()),
            ]),
            StatefulShellBranch(routes: [
              GoRoute(path: '/queue', builder: (_, __) => const QueueScreen()),
            ]),
            StatefulShellBranch(routes: [
              GoRoute(
                path: '/bi',
                builder: (_, __) => BusinessIntelligenceScreen(
                  isOwner: role == AppRole.owner,
                ),
              ),
            ]),
            StatefulShellBranch(routes: [
              GoRoute(
                path: '/inventory',
                redirect: (_, __) => canViewInventory ? null : '/bi',
                builder: (_, __) => const OwnerInventoryScreen(),
              ),
            ]),
          ],
        ),
      ],
    );

enum AppRole { owner, barista }

extension on AppRole {
  String get label => this == AppRole.owner ? 'Owner' : 'Barista';
}

class HalloKafeinApp extends ConsumerStatefulWidget {
  const HalloKafeinApp({super.key});

  @override
  ConsumerState<HalloKafeinApp> createState() => _HalloKafeinAppState();
}

class _HalloKafeinAppState extends ConsumerState<HalloKafeinApp> {
  AppRole? _role;
  GoRouter? _router;
  String? _sessionError;
  Timer? _ownerIdleTimer;
  Timer? _healthTimer;
  bool _healthPollInFlight = false;
  bool _connectionLocked = false;
  DateTime? _lastOwnerActivitySent;
  final _scaffoldMessengerKey = GlobalKey<ScaffoldMessengerState>();

  void _selectSession(Map<String, dynamic> payload) {
    _ownerIdleTimer?.cancel();
    _router?.dispose();
    ref.read(posSessionProvider.notifier).setSession(payload);
    ref.invalidate(posControllerProvider);
    final user = payload['user'] as Map<String, dynamic>;
    final role = user['accountRole'] == 'OWNER' &&
            payload['ownerModeExpiresAt'] is String
        ? AppRole.owner
        : AppRole.barista;
    _activateRole(role);
    _connectionLocked = false;
    _startHealthPolling();

    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        ref.read(posControllerProvider.future).then((_) async {
          if (!mounted) return;
          final controller = ref.read(posControllerProvider.notifier);
          await controller.refreshServerOrders();
        });
      }
    });
  }

  void _activateRole(AppRole role) {
    _sessionError = null;
    _healthTimer?.cancel();
    _ownerIdleTimer?.cancel();
    _lastOwnerActivitySent = null;
    _router?.dispose();
    final session = ref.read(posSessionProvider);
    final canUnlockOwner = session?.accountRole == 'OWNER';
    final canViewInventory = session != null;
    setState(() {
      _role = role;
      _router = _createRouter(
        role,
        onLogout: _logout,
        onOwnerModeAction: (context) => _toggleOwnerMode(context),
        onRndAction: (context) => _openRnd(context),
        canUnlockOwner: canUnlockOwner,
        canViewInventory: canViewInventory,
      );
    });
    if (role == AppRole.owner && canUnlockOwner) _armOwnerIdleTimeout();
  }

  Future<void> _toggleOwnerMode(BuildContext context) async {
    final session = ref.read(posSessionProvider);
    if (session == null || session.accountRole != 'OWNER') return;
    if (_role == AppRole.owner) {
      await _lockOwnerMode();
      return;
    }

    await _unlockOwnerMode(context);
  }

  /// Opens the RnD screen, asking for the Owner PIN first when needed.
  Future<void> _openRnd(BuildContext context) async {
    if (_role != AppRole.owner && !await _unlockOwnerMode(context)) return;
    if (!mounted || !context.mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => const RndScreen()),
    );
  }

  Future<bool> _unlockOwnerMode(BuildContext context) async {
    final pin = await showDialog<String>(
      context: context,
      requestFocus: false,
      builder: (_) => const _OwnerPinDialog(),
    );
    if (pin == null || pin.isEmpty || !mounted) return false;

    try {
      final result = await ref.read(posApiClientProvider).unlockOwnerMode(pin);
      if (!mounted) return false;
      ref.read(posSessionProvider.notifier).setOwnerMode(result);
      ref.invalidate(posControllerProvider);
      _activateRole(AppRole.owner);
      return true;
    } on DioException catch (error) {
      final status = error.response?.statusCode;
      final retryAfter = error.response?.headers.value('retry-after');
      final message = status == 429
          ? 'Terlalu banyak percobaan. Coba lagi dalam ${retryAfter ?? 'beberapa'} detik.'
          : status == 401
              ? 'PIN Owner salah atau sesi ini bukan akun Owner.'
              : status == 404
                  ? 'Mode Owner belum tersedia di aplikasi versi ini. Perbarui aplikasi lalu coba lagi.'
                  : 'Tidak dapat mengaktifkan mode Owner. Periksa koneksi internet.';
      _scaffoldMessengerKey.currentState?.showSnackBar(
        SnackBar(content: Text(message)),
      );
      return false;
    }
  }

  Future<void> _lockOwnerMode() async {
    _ownerIdleTimer?.cancel();
    if (!mounted) return;
    ref.read(posSessionProvider.notifier).lockOwnerMode();
    ref.invalidate(posControllerProvider);
    _activateRole(AppRole.barista);
    try {
      await ref.read(posApiClientProvider).lockOwnerMode();
    } catch (_) {
      // The local interface is already locked if the API is unreachable.
    }
  }

  void _armOwnerIdleTimeout() {
    _ownerIdleTimer?.cancel();
    _ownerIdleTimer = Timer(const Duration(minutes: 20), () {
      if (mounted && _role == AppRole.owner) _lockOwnerMode();
    });
  }

  void _noteOwnerActivity() {
    if (_role != AppRole.owner) return;
    _armOwnerIdleTimeout();
    final now = DateTime.now();
    if (_lastOwnerActivitySent != null &&
        now.difference(_lastOwnerActivitySent!) < const Duration(seconds: 30)) {
      return;
    }
    _lastOwnerActivitySent = now;
    ref.read(posApiClientProvider).recordOwnerActivity().then((result) {
      if (!mounted || _role != AppRole.owner) return;
      ref.read(posSessionProvider.notifier).setOwnerMode(result);
    }).catchError((Object error) {
      if (error is DioException &&
          const [401, 403].contains(error.response?.statusCode) &&
          mounted) {
        _lockOwnerMode();
      }
    });
  }

  void _startHealthPolling() {
    _healthTimer?.cancel();
    _healthTimer = Timer.periodic(const Duration(seconds: 5), (_) {
      unawaited(_pollServerHealth());
    });
    unawaited(_pollServerHealth());
  }

  Future<void> _pollServerHealth() async {
    if (_healthPollInFlight || _role == null) return;
    _healthPollInFlight = true;
    try {
      final api = ref.read(posApiClientProvider);
      final healthy = await api.checkConnection();
      if (!mounted || _role == null) return;
      if (!healthy) {
        if (!_connectionLocked) {
          setState(() => _connectionLocked = true);
          unawaited(ref.read(posControllerProvider.notifier).setOnline(false));
        }
        return;
      }
      try {
        final session = await api.restoreSession();
        if (session == null || !mounted) {
          await _logout();
          return;
        }
        if (_connectionLocked) {
          setState(() => _connectionLocked = false);
          await ref.read(posControllerProvider.notifier).setOnline(true);
        }
      } on DioException catch (error) {
        if (error.response?.statusCode == 401 && mounted) {
          await _logout();
        } else if (mounted && !_connectionLocked) {
          setState(() => _connectionLocked = true);
          unawaited(ref.read(posControllerProvider.notifier).setOnline(false));
        }
      }
    } finally {
      _healthPollInFlight = false;
    }
  }

  Future<void> _logout() async {
    _healthTimer?.cancel();
    _healthTimer = null;
    _ownerIdleTimer?.cancel();
    _router?.dispose();
    _router = null;
    final api = ref.read(posApiClientProvider);
    ref.read(posSessionProvider.notifier).clear();
    ref.invalidate(posControllerProvider);
    setState(() {
      _role = null;
    });
    await api.logout().catchError((Object _) {});
  }

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final api = ref.read(posApiClientProvider);
      try {
        final session = await api.restoreSession();
        if (session != null && mounted) {
          _selectSession(session);
        } else if (mounted && api.isAuthenticated) {
          await api.clearSession();
          setState(() => _sessionError =
              'Sesi tidak dapat diperiksa. Silakan masuk kembali.');
        }
      } on DioException {
        if (mounted) {
          setState(() => _sessionError =
              'Tidak dapat terhubung. Periksa koneksi lalu masuk kembali.');
        }
      }
    });
  }

  @override
  void dispose() {
    _healthTimer?.cancel();
    _ownerIdleTimer?.cancel();
    _router?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final role = _role;
    if (role == null) {
      return MaterialApp(
        title: 'Hallo.Kafein',
        debugShowCheckedModeBanner: false,
        theme: buildAppTheme(),
        home: Builder(
          builder: (_) => AuthScreen(
            onAuthenticated: _selectSession,
            sessionError: _sessionError,
          ),
        ),
      );
    }
    return MaterialApp.router(
      title: 'Hallo.Kafein',
      debugShowCheckedModeBanner: false,
      scaffoldMessengerKey: _scaffoldMessengerKey,
      theme: buildAppTheme(),
      routerConfig: _router!,
      builder: (context, child) => Listener(
        onPointerDown: (_) => _noteOwnerActivity(),
        onPointerMove: (_) => _noteOwnerActivity(),
        child: Stack(
          fit: StackFit.expand,
          children: [
            IgnorePointer(
              ignoring: _connectionLocked,
              child: child ?? const SizedBox.shrink(),
            ),
            if (_connectionLocked)
              ColoredBox(
                color: Colors.black.withValues(alpha: .72),
                child: Center(
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(maxWidth: 360),
                    child: Card(
                      child: Padding(
                        padding: const EdgeInsets.all(24),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.cloud_off_rounded, size: 42),
                            const SizedBox(height: 14),
                            const Text(
                              'Koneksi terputus',
                              style: TextStyle(fontWeight: FontWeight.w700),
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: 8),
                            const Text(
                              'POS dikunci. Pesanan dan perubahan tidak dapat disimpan offline.',
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: 18),
                            FilledButton.icon(
                              onPressed: () => unawaited(_pollServerHealth()),
                              icon: const Icon(Icons.refresh_rounded),
                              label: const Text('Coba sambungkan kembali'),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _OwnerPinDialog extends StatefulWidget {
  const _OwnerPinDialog();

  @override
  State<_OwnerPinDialog> createState() => _OwnerPinDialogState();
}

class _OwnerPinDialogState extends State<_OwnerPinDialog> {
  static const _minimumPinLength = 6;
  static const _maximumPinLength = 12;

  String _pin = '';

  void _appendDigit(String digit) {
    if (_pin.length >= _maximumPinLength) return;
    setState(() => _pin += digit);
  }

  void _deleteDigit() {
    if (_pin.isEmpty) return;
    setState(() => _pin = _pin.substring(0, _pin.length - 1));
  }

  void _clearPin() {
    if (_pin.isEmpty) return;
    setState(() => _pin = '');
  }

  void _submit() {
    if (_pin.length < _minimumPinLength) return;
    Navigator.of(context).pop(_pin);
  }

  @override
  Widget build(BuildContext context) {
    final screen = MediaQuery.sizeOf(context);
    final phone = screen.width < 600;
    final split = screen.width >= 900;

    return Dialog(
      key: const ValueKey('owner-pin-screen'),
      insetPadding: phone ? EdgeInsets.zero : const EdgeInsets.all(24),
      constraints: BoxConstraints(maxWidth: split ? 1120 : 560),
      backgroundColor: AppPalette.surface,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.zero,
      ),
      child: LayoutBuilder(
        builder: (context, constraints) {
          final availableWidth = constraints.maxWidth;
          final availableHeight = constraints.maxHeight;
          final panelWidth = split
              ? math.min(1120.0, availableWidth).toDouble()
              : phone
                  ? availableWidth
                  : math.min(520.0, availableWidth).toDouble();
          final panelHeight = split
              ? math.min(760.0, availableHeight).toDouble()
              : availableHeight;

          return SizedBox(
            width: panelWidth,
            height: panelHeight,
            child: split
                ? Row(
                    children: [
                      Expanded(child: _buildWelcomePanel()),
                      Expanded(child: _buildPinPanel()),
                    ],
                  )
                : SafeArea(child: _buildPinPanel()),
          );
        },
      ),
    );
  }

  Widget _buildWelcomePanel() => DecoratedBox(
        decoration: const BoxDecoration(
          gradient: LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xfff1f7f3), Color(0xffe5f0ea)],
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              SizedBox(
                width: 208,
                height: 164,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    Container(
                      width: 184,
                      height: 148,
                      decoration: BoxDecoration(
                        color: const Color(0xffd8ece6),
                        borderRadius: BorderRadius.zero,
                      ),
                    ),
                    Positioned(
                      top: 8,
                      left: 20,
                      child: _decorationDot(12, AppPalette.turquoise),
                    ),
                    Positioned(
                      right: 14,
                      top: 30,
                      child: _decorationDot(8, AppPalette.roast),
                    ),
                    Container(
                      width: 114,
                      height: 114,
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.zero,
                        boxShadow: const [
                          BoxShadow(
                            color: Color(0x180d3528),
                            blurRadius: 24,
                            offset: Offset(0, 8),
                          ),
                        ],
                      ),
                      alignment: Alignment.center,
                      child: const BrandCatIcon(size: 82),
                    ),
                    Positioned(
                      right: 18,
                      bottom: 8,
                      child: Container(
                        width: 42,
                        height: 42,
                        decoration: const BoxDecoration(
                          color: AppPalette.turquoise,
                          shape: BoxShape.circle,
                        ),
                        child: const Icon(
                          Icons.check_rounded,
                          color: Colors.white,
                          size: 27,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 20),
              const Text(
                'Jualan jadi lebih mudah',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: AppPalette.ink,
                  fontSize: 23,
                  fontWeight: FontWeight.w700,
                  letterSpacing: -.45,
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'Kelola menu, stok, dan performa outlet dalam satu tempat.',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: AppPalette.inkFaint,
                  fontSize: 13,
                  height: 1.5,
                ),
              ),
              const SizedBox(height: 20),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Container(
                    width: 18,
                    height: 4,
                    decoration: BoxDecoration(
                      color: AppPalette.roast,
                      borderRadius: BorderRadius.zero,
                    ),
                  ),
                  const SizedBox(width: 6),
                  _decorationDot(5, AppPalette.lineStrong),
                  const SizedBox(width: 6),
                  _decorationDot(5, AppPalette.lineStrong),
                ],
              ),
            ],
          ),
        ),
      );

  Widget _decorationDot(double size, Color color) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      );

  Widget _buildPinPanel() => LayoutBuilder(
        builder: (context, constraints) {
          final compact = constraints.maxHeight < 560;
          final horizontalPadding = constraints.maxWidth < 360 ? 18.0 : 32.0;
          final diameter =
              ((constraints.maxWidth - horizontalPadding * 2 - 24) / 3)
                  .clamp(42.0, compact ? 54.0 : 64.0)
                  .toDouble();
          final gap = compact ? 12.0 : 18.0;

          return SingleChildScrollView(
            padding: EdgeInsets.symmetric(
              horizontal: horizontalPadding,
              vertical: compact ? 8 : 20,
            ),
            child: ConstrainedBox(
              constraints: BoxConstraints(
                minHeight: math.max(
                  0.0,
                  constraints.maxHeight - (compact ? 16 : 40),
                ),
              ),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Align(
                    alignment: Alignment.centerRight,
                    child: TextButton.icon(
                      onPressed: () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.close_rounded, size: 18),
                      label: const Text('Batal'),
                      style: TextButton.styleFrom(
                        foregroundColor: AppPalette.inkSoft,
                      ),
                    ),
                  ),
                  SizedBox(height: compact ? 0 : 8),
                  const Text(
                    'Masukkan PIN',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: AppPalette.ink,
                      fontSize: 23,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -.4,
                    ),
                  ),
                  const SizedBox(height: 7),
                  const Text(
                    'PIN Owner diperlukan untuk membuka mode admin',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: AppPalette.inkFaint,
                      fontSize: 12,
                    ),
                  ),
                  SizedBox(height: gap),
                  Semantics(
                    label: 'PIN, ${_pin.length} dari maksimal 12 digit',
                    child: Row(
                      key: const ValueKey('owner-pin-display'),
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        for (var index = 0; index < 6; index++) ...[
                          if (index > 0) const SizedBox(width: 13),
                          AnimatedContainer(
                            key: ValueKey('owner-pin-dot-$index'),
                            duration: const Duration(milliseconds: 140),
                            width: 11,
                            height: 11,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: index < math.min(_pin.length, 6)
                                  ? AppPalette.roast
                                  : Colors.transparent,
                              border: Border.all(
                                color: index < math.min(_pin.length, 6)
                                    ? AppPalette.roast
                                    : AppPalette.lineStrong,
                                width: 1.4,
                              ),
                            ),
                          ),
                        ],
                        if (_pin.length > 6) ...[
                          const SizedBox(width: 8),
                          Text(
                            '+${_pin.length - 6}',
                            style: const TextStyle(
                              color: AppPalette.roast,
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ],
                      ],
                    ),
                  ),
                  const SizedBox(height: 5),
                  const Text(
                    '6–12 digit',
                    style: TextStyle(color: AppPalette.inkFaint, fontSize: 11),
                  ),
                  SizedBox(height: gap),
                  _buildKeypad(diameter),
                  SizedBox(height: compact ? 14 : 20),
                  SizedBox(
                    width: double.infinity,
                    height: 52,
                    child: FilledButton(
                      key: const ValueKey('owner-pin-submit'),
                      onPressed:
                          _pin.length >= _minimumPinLength ? _submit : null,
                      style: FilledButton.styleFrom(
                        backgroundColor: AppPalette.roast,
                        disabledBackgroundColor: AppPalette.cremaDark,
                        disabledForegroundColor: AppPalette.inkFaint,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.zero,
                        ),
                      ),
                      child: const Text(
                        'Masuk',
                        style: TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      );

  Widget _buildKeypad(double diameter) {
    final rowWidth = diameter * 3 + 24;
    return SizedBox(
      width: rowWidth,
      child: Column(
        children: [
          for (final digits in const [
            ['1', '2', '3'],
            ['4', '5', '6'],
            ['7', '8', '9'],
          ]) ...[
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                for (final digit in digits) _digitButton(digit, diameter)
              ],
            ),
            const SizedBox(height: 8),
          ],
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              _actionButton(
                key: const ValueKey('owner-pin-clear'),
                tooltip: 'Hapus semua digit',
                icon: Icons.backspace_outlined,
                onPressed: _clearPin,
                diameter: diameter,
              ),
              _digitButton('0', diameter),
              _actionButton(
                key: const ValueKey('owner-pin-delete'),
                tooltip: 'Hapus digit terakhir',
                icon: Icons.backspace_rounded,
                onPressed: _deleteDigit,
                diameter: diameter,
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _digitButton(String digit, double diameter) => _keypadButton(
        key: ValueKey('owner-pin-digit-$digit'),
        label: digit,
        diameter: diameter,
        child: Text(
          digit,
          style: const TextStyle(
            color: AppPalette.ink,
            fontSize: 18,
            fontWeight: FontWeight.w500,
          ),
        ),
        onPressed: () => _appendDigit(digit),
      );

  Widget _actionButton({
    required Key key,
    required String tooltip,
    required IconData icon,
    required VoidCallback onPressed,
    required double diameter,
  }) =>
      _keypadButton(
        key: key,
        label: tooltip,
        diameter: diameter,
        onPressed: onPressed,
        child: Icon(icon, size: 19, color: AppPalette.inkSoft),
      );

  Widget _keypadButton({
    required Key key,
    required String label,
    required double diameter,
    required Widget child,
    required VoidCallback onPressed,
  }) =>
      Semantics(
        button: true,
        label: label,
        child: Tooltip(
          message: label,
          child: Material(
            key: key,
            color: AppPalette.surfaceSoft,
            shape: const CircleBorder(),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: onPressed,
              child: SizedBox(
                width: diameter,
                height: diameter,
                child: Center(child: child),
              ),
            ),
          ),
        ),
      );
}

class RoleSelectionScreen extends StatelessWidget {
  const RoleSelectionScreen({super.key, required this.onSelected});

  final ValueChanged<AppRole> onSelected;

  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(24),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 460),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const BrandCatIcon(size: 44),
                    const SizedBox(height: 20),
                    const Text('Pilih tampilan kerja',
                        style: TextStyle(
                            fontSize: 26,
                            fontWeight: FontWeight.w800,
                            letterSpacing: -.7)),
                    const SizedBox(height: 6),
                    const Text('Lanjutkan sesuai peran Anda hari ini.',
                        style: TextStyle(
                            color: AppPalette.inkFaint, fontSize: 13)),
                    const SizedBox(height: 24),
                    SizedBox(
                      width: double.infinity,
                      height: 54,
                      child: FilledButton.icon(
                        onPressed: () => onSelected(AppRole.owner),
                        icon: const Icon(Icons.storefront_outlined),
                        label: const Text('Lanjutkan sebagai Owner'),
                        style: FilledButton.styleFrom(
                          backgroundColor: AppPalette.roast,
                          foregroundColor: Colors.white,
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.zero),
                        ),
                      ),
                    ),
                    const SizedBox(height: 11),
                    SizedBox(
                      width: double.infinity,
                      height: 54,
                      child: OutlinedButton.icon(
                        onPressed: () => onSelected(AppRole.barista),
                        icon: const Icon(Icons.local_cafe_outlined),
                        label: const Text('Lanjutkan sebagai Barista'),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: AppPalette.roast,
                          side: const BorderSide(color: AppPalette.lineStrong),
                          shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.zero),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
}

class CashierRoute extends ConsumerStatefulWidget {
  const CashierRoute({super.key});

  @override
  ConsumerState<CashierRoute> createState() => _CashierRouteState();
}

class _CashierRouteState extends ConsumerState<CashierRoute> {
  Future<PosOrder?> _openReceiptConfirmation(
    PaymentMethod method,
    int? amountReceived,
  ) async {
    final pos = ref.read(posControllerProvider).value ?? const PosState();
    String? discountPresetId;
    var discountAmount = 0;
    if (pos.usesServerCatalog) {
      final quote = await ref.read(discountQuoteProvider.future);
      if (!mounted) return null;
      discountPresetId = 'automatic';
      discountAmount = quote?.discount ?? 0;
    }
    final order = await completeOrderAndShowReceipt(
      context: context,
      ref: ref,
      method: method,
      amountReceived: amountReceived,
      discountPresetId: discountPresetId,
      discountAmount: discountAmount,
    );
    if (order != null && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text('Pesanan #${order.id} tercatat dan masuk antrean.')),
      );
      context.go('/queue');
    }
    return order;
  }

  Future<void> _openCheckout() async {
    final order = await showModalBottomSheet<PosOrder>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.transparent,
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * .94,
      ),
      builder: (_) => const CheckoutScreen(),
    );
    if (order != null && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
            content: Text('Pesanan #${order.id} tercatat dan masuk antrean.')),
      );
      context.go('/queue');
    }
  }

  @override
  Widget build(BuildContext context) => CashierScreen(
        onCheckout: _openCheckout,
        onCompleteOrder: _openReceiptConfirmation,
      );
}

class PosShell extends ConsumerWidget {
  const PosShell({
    super.key,
    required this.navigationShell,
    required this.role,
    required this.onLogout,
    required this.onOwnerModeAction,
    required this.onRndAction,
    required this.canUnlockOwner,
    required this.canViewInventory,
  });

  final StatefulNavigationShell navigationShell;
  final AppRole role;
  final VoidCallback onLogout;
  final ValueChanged<BuildContext> onOwnerModeAction;
  final ValueChanged<BuildContext> onRndAction;
  final bool canUnlockOwner;
  final bool canViewInventory;

  List<_Destination> get _destinations => [
        const _Destination(
            'Kasir', Icons.point_of_sale_outlined, Icons.point_of_sale, 0),
        const _Destination(
            'Antrean', Icons.receipt_long_outlined, Icons.receipt_long, 1),
        if (canViewInventory)
          const _Destination(
              'Inventory', Icons.inventory_2_outlined, Icons.inventory_2, 3),
        const _Destination(
            'Laporan', Icons.insights_outlined, Icons.insights, 2),
      ];

  void _selectDestination(int index) {
    navigationShell.goBranch(_destinations[index].branchIndex);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final pos = ref.watch(posControllerProvider).value ?? const PosState();
    final screenWidth = MediaQuery.sizeOf(context).width;
    final wide = screenWidth >= 900;
    final compact = screenWidth < 420;
    final destinations = _destinations;
    final connectivity = ref.watch(posConnectivityProvider);
    final selectedIndex = destinations.indexWhere((destination) =>
        destination.branchIndex == navigationShell.currentIndex);
    final shellActions = [
      if (screenWidth >= 360)
        compact
            ? IconButton(
                onPressed: () =>
                    ref.read(posControllerProvider.notifier).checkConnection(),
                icon: Icon(
                  connectivity ? Icons.wifi_rounded : Icons.wifi_off_rounded,
                  size: 19,
                  color: connectivity ? AppPalette.success : AppPalette.warning,
                ),
                tooltip: connectivity
                    ? 'Tersambung'
                    : 'Belum tersambung',
              )
            : TextButton.icon(
                onPressed: () =>
                    ref.read(posControllerProvider.notifier).checkConnection(),
                icon: Icon(
                  pos.isOnline ? Icons.wifi_rounded : Icons.wifi_off_rounded,
                  size: 15,
                ),
                label: Text(connectivity ? 'Terhubung' : 'Coba hubungkan'),
                style: TextButton.styleFrom(
                  foregroundColor:
                      connectivity ? AppPalette.success : AppPalette.warning,
                  textStyle: const TextStyle(
                    fontWeight: FontWeight.w700,
                    fontSize: 11,
                  ),
                ),
              ),
      if (!connectivity)
        IconButton(
          key: const ValueKey('retry-server-connection'),
          onPressed: () =>
              ref.read(posControllerProvider.notifier).checkConnection(),
          tooltip: 'Coba sambungkan',
          icon: const Icon(Icons.refresh_rounded),
        ),
      if (canUnlockOwner) ...[
        _ShellModeButton(
          key: const ValueKey('owner-mode-button'),
          icon: role == AppRole.owner
              ? Icons.lock_rounded
              : Icons.lock_open_rounded,
          label: role == AppRole.owner ? 'Owner aktif' : 'Mode Owner',
          tooltip:
              role == AppRole.owner ? 'Kunci mode Owner' : 'Buka mode Owner',
          active: role == AppRole.owner,
          compact: compact,
          onPressed: () => onOwnerModeAction(context),
        ),
        _ShellModeButton(
          key: const ValueKey('rnd-mode-button'),
          icon: Icons.science_outlined,
          label: 'RnD',
          tooltip: 'Buka mode RnD',
          active: false,
          compact: compact,
          onPressed: () => onRndAction(context),
        ),
      ],
      IconButton(
        onPressed: onLogout,
        icon: const Icon(Icons.logout_outlined),
        tooltip: 'Keluar dari akun (${role.label})',
      ),
      if (!compact) const SizedBox(width: 8),
    ];
    final shellContent = Column(children: [
      if (!connectivity)
        Container(
          key: const ValueKey('server-connection-required'),
          width: double.infinity,
          margin: const EdgeInsets.fromLTRB(16, 5, 16, 0),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          decoration: const BoxDecoration(color: AppPalette.warningBg),
          child: Row(children: [
            const Icon(Icons.cloud_off_rounded,
                size: 15, color: AppPalette.warning),
            const SizedBox(width: 8),
            const Expanded(
              child: Text(
                'Kasir butuh koneksi internet. Fitur dinonaktifkan sampai tersambung.',
                style: TextStyle(
                    color: AppPalette.warning,
                    fontSize: 10,
                    fontWeight: FontWeight.w600),
              ),
            ),
            TextButton(
              onPressed: () =>
                  ref.read(posControllerProvider.notifier).checkConnection(),
              child: const Text('Coba lagi'),
            ),
          ]),
        ),
      if (pos.syncingOrders)
        Container(
          key: const ValueKey('orders-sync-banner'),
          width: double.infinity,
          margin: const EdgeInsets.fromLTRB(16, 5, 16, 0),
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
          decoration: const BoxDecoration(color: AppPalette.surfaceSoft),
          child: Row(children: [
            const SizedBox(
              width: 12,
              height: 12,
              child: CircularProgressIndicator(strokeWidth: 2),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                pos.syncedOrderCount == 0
                    ? 'Memuat riwayat transaksi…'
                    : 'Memuat riwayat transaksi… ${pos.syncedOrderCount} dimuat',
                style: const TextStyle(
                  fontSize: 10,
                  fontWeight: FontWeight.w600,
                  color: AppPalette.inkSoft,
                ),
              ),
            ),
          ]),
        ),
      Expanded(
        child: _BranchEntrance(
          branchIndex: navigationShell.currentIndex,
          child: navigationShell,
        ),
      ),
    ]);
    return Scaffold(
      appBar: wide
          ? null
          : AppBar(
              titleSpacing: compact ? 10 : 18,
              title: Row(children: [
                const BrandCatIcon(size: 34),
                const SizedBox(width: 10),
                const Expanded(
                  child: Text(
                    'Hallo.Kafein',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
                  ),
                ),
              ]),
              actions: shellActions,
            ),
      body: wide
          ? Row(children: [
              _DesktopSidebar(
                destinations: destinations,
                selectedBranch: navigationShell.currentIndex,
                onSelect: _selectDestination,
              ),
              Expanded(
                child: Column(children: [
                  SizedBox(
                    height: 64,
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: shellActions,
                      ),
                    ),
                  ),
                  Expanded(child: shellContent),
                ]),
              ),
            ])
          : shellContent,
      bottomNavigationBar: wide
          ? null
          : _MobileNavigationBar(
              destinations: destinations,
              selectedIndex: selectedIndex,
              onSelect: _selectDestination,
            ),
    );
  }
}

class _MobileNavigationBar extends StatelessWidget {
  const _MobileNavigationBar({
    required this.destinations,
    required this.selectedIndex,
    required this.onSelect,
  });

  final List<_Destination> destinations;
  final int selectedIndex;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return ClipRect(
      child: BackdropFilter(
        filter: ImageFilter.blur(sigmaX: 16, sigmaY: 16),
        child: Container(
          key: const ValueKey('mobile-navigation-bar'),
          decoration: BoxDecoration(
            color: AppPalette.roastDeep.withValues(alpha: .84),
            border: Border(
              top: BorderSide(
                color: Colors.white.withValues(alpha: .22),
                width: 1,
              ),
            ),
          ),
          child: SafeArea(
            top: false,
            child: SizedBox(
              height: 70,
              child: Row(
                children: [
                  for (var index = 0; index < destinations.length; index++)
                    Expanded(
                      child: _MobileNavigationItem(
                        destination: destinations[index],
                        selected: index == selectedIndex,
                        onTap: () => onSelect(index),
                        animationDuration: reduceMotion
                            ? Duration.zero
                            : MotionDuration.resolve(
                                context,
                                MotionDuration.state,
                              ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _MobileNavigationItem extends StatelessWidget {
  const _MobileNavigationItem({
    required this.destination,
    required this.selected,
    required this.onTap,
    required this.animationDuration,
  });

  final _Destination destination;
  final bool selected;
  final VoidCallback onTap;
  final Duration animationDuration;

  @override
  Widget build(BuildContext context) => Semantics(
        key: ValueKey('mobile-nav-semantic-${destination.label}'),
        button: true,
        selected: selected,
        label: destination.label,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 6),
          child: Material(
            type: MaterialType.transparency,
            child: InkWell(
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 3),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    AnimatedSwitcher(
                      duration: animationDuration,
                      transitionBuilder: (child, animation) => ScaleTransition(
                        scale: animation,
                        child: FadeTransition(opacity: animation, child: child),
                      ),
                      child: Icon(
                        selected ? destination.selectedIcon : destination.icon,
                        key: ValueKey(selected),
                        size: 20,
                        color: selected ? Colors.white : AppPalette.cremaDark,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Flexible(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(
                          destination.label,
                          maxLines: 1,
                          style: TextStyle(
                            color:
                                selected ? Colors.white : AppPalette.cremaDark,
                            fontSize: 10,
                            fontWeight:
                                selected ? FontWeight.w800 : FontWeight.w600,
                            letterSpacing: .05,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 4),
                    AnimatedContainer(
                      key:
                          ValueKey('mobile-nav-underline-${destination.label}'),
                      duration: animationDuration,
                      curve: Curves.easeOutCubic,
                      width: selected ? 26 : 0,
                      height: 2,
                      decoration: BoxDecoration(
                        color: selected
                            ? AppPalette.turquoise
                            : Colors.transparent,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
}

class _BranchEntrance extends StatefulWidget {
  const _BranchEntrance({required this.branchIndex, required this.child});

  final int branchIndex;
  final Widget child;

  @override
  State<_BranchEntrance> createState() => _BranchEntranceState();
}

class _BranchEntranceState extends State<_BranchEntrance>
    with SingleTickerProviderStateMixin {
  static const _duration = Duration(milliseconds: 420);

  late final AnimationController _controller = AnimationController(
    vsync: this,
    duration: _duration,
    value: 1,
  );
  late final Animation<double> _opacity = CurvedAnimation(
    parent: _controller,
    curve: Curves.easeInOutCubic,
  );
  late final Animation<Offset> _position = Tween<Offset>(
    begin: const Offset(0, .035),
    end: Offset.zero,
  ).animate(CurvedAnimation(
    parent: _controller,
    curve: Curves.easeOutCubic,
  ));

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    _controller.duration = MotionDuration.resolve(context, _duration);
    if (MediaQuery.disableAnimationsOf(context)) _controller.value = 1;
  }

  @override
  void didUpdateWidget(covariant _BranchEntrance oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.branchIndex == widget.branchIndex) return;
    if (MediaQuery.disableAnimationsOf(context)) {
      _controller.value = 1;
    } else {
      _controller.forward(from: 0);
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
        key: const ValueKey('branch-entry-fade'),
        opacity: _opacity,
        child: SlideTransition(position: _position, child: widget.child),
      );
}

class _DesktopSidebar extends StatelessWidget {
  const _DesktopSidebar({
    required this.destinations,
    required this.selectedBranch,
    required this.onSelect,
  });

  final List<_Destination> destinations;
  final int selectedBranch;
  final ValueChanged<int> onSelect;

  @override
  Widget build(BuildContext context) => Container(
        key: const ValueKey('desktop-sidebar'),
        width: 232,
        height: double.infinity,
        decoration: const BoxDecoration(
          color: AppPalette.surface,
          border: Border(right: BorderSide(color: AppPalette.line)),
        ),
        child: SafeArea(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Container(
                key: const ValueKey('desktop-sidebar-brand'),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(24, 22, 20, 34),
                  child: Row(children: [
                    const BrandCatIcon(size: 38),
                    const SizedBox(width: 11),
                    const Expanded(
                      child: Text(
                        'Hallo.Kafein',
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: AppPalette.ink,
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -.45,
                        ),
                      ),
                    ),
                  ]),
                ),
              ),
              for (var index = 0; index < destinations.length; index++)
                _DesktopSidebarItem(
                  key: ValueKey('desktop-nav-${destinations[index].label}'),
                  label: destinations[index].label,
                  selected: destinations[index].branchIndex == selectedBranch,
                  onTap: () => onSelect(index),
                ),
            ],
          ),
        ),
      );
}

class _DesktopSidebarItem extends StatelessWidget {
  const _DesktopSidebarItem({
    super.key,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Semantics(
        key: ValueKey('desktop-nav-semantic-$label'),
        button: true,
        selected: selected,
        label: label,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 14, 20, 0),
            child: Align(
              alignment: Alignment.centerLeft,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    label,
                    style: TextStyle(
                      color:
                          selected ? AppPalette.roastDeep : AppPalette.inkSoft,
                      fontSize: 16,
                      fontWeight: selected ? FontWeight.w800 : FontWeight.w500,
                    ),
                  ),
                  const SizedBox(height: 8),
                  AnimatedContainer(
                    key: ValueKey('desktop-nav-underline-$label'),
                    duration: MotionDuration.resolve(
                      context,
                      MotionDuration.state,
                    ),
                    curve: Curves.easeOutCubic,
                    constraints: BoxConstraints.tightFor(
                      width: selected ? 156 : 0,
                      height: 2,
                    ),
                    decoration: BoxDecoration(
                      color: selected ? AppPalette.roast : Colors.transparent,
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
              ),
            ),
          ),
        ),
      );
}

/// Pill button for the Owner and RnD modes in the top bar.
class _ShellModeButton extends StatelessWidget {
  const _ShellModeButton({
    super.key,
    required this.icon,
    required this.label,
    required this.tooltip,
    required this.active,
    required this.compact,
    required this.onPressed,
  });

  final IconData icon;
  final String label;
  final String tooltip;
  final bool active;
  final bool compact;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    final foreground = active ? Colors.white : AppPalette.roast;
    return Tooltip(
      message: tooltip,
      child: compact
          ? IconButton(
              onPressed: onPressed,
              icon: Icon(icon, size: 20, color: foreground),
            )
          : Padding(
              padding: const EdgeInsets.symmetric(horizontal: 2),
              child: TextButton.icon(
                onPressed: onPressed,
                icon: Icon(icon, size: 15),
                label: Text(label),
                style: TextButton.styleFrom(
                  foregroundColor: foreground,
                  backgroundColor:
                      active ? AppPalette.roast : AppPalette.crema,
                  padding:
                      const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                  minimumSize: Size.zero,
                  tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  shape: const StadiumBorder(),
                  textStyle: const TextStyle(
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.1,
                  ),
                ),
              ),
            ),
    );
  }
}

class _Destination {
  const _Destination(
      this.label, this.icon, this.selectedIcon, this.branchIndex);

  final String label;
  final IconData icon;
  final IconData selectedIcon;
  final int branchIndex;
}
