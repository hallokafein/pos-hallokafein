import 'package:flutter_riverpod/flutter_riverpod.dart';

class PosSession {
  const PosSession({
    required this.accessToken,
    required this.email,
    required this.name,
    required this.role,
    required this.accountRole,
    required this.ownerModeExpiresAt,
    required this.outletId,
    required this.outletName,
    required this.expiresAt,
  });

  final String accessToken;
  final String email;
  final String name;
  final String role;
  final String accountRole;
  final DateTime? ownerModeExpiresAt;
  final String outletId;
  final String outletName;
  final DateTime expiresAt;
}

class PosSessionNotifier extends Notifier<PosSession?> {
  @override
  PosSession? build() => null;

  void setSession(Map<String, dynamic> payload) {
    final user = payload['user'] as Map<String, dynamic>;
    state = PosSession(
      accessToken: payload['accessToken'] as String,
      email: user['email'] as String,
      name: user['name'] as String,
      role: user['role'] as String,
      accountRole: user['accountRole'] as String? ?? user['role'] as String,
      ownerModeExpiresAt: user['accountRole'] == 'OWNER' &&
              payload['ownerModeExpiresAt'] is String
          ? DateTime.parse(payload['ownerModeExpiresAt'] as String)
          : null,
      outletId: user['outletId'] as String,
      outletName: user['outletName'] as String,
      expiresAt: DateTime.parse(payload['expiresAt'] as String),
    );
  }

  void setOwnerMode(Map<String, dynamic> payload) {
    final current = state;
    if (current == null || current.accountRole != 'OWNER') return;
    state = PosSession(
      accessToken: current.accessToken,
      email: current.email,
      name: current.name,
      role: payload['role'] == 'OWNER' ? 'OWNER' : 'BARISTA',
      accountRole: current.accountRole,
      ownerModeExpiresAt:
          DateTime.parse(payload['ownerModeExpiresAt'] as String),
      outletId: current.outletId,
      outletName: current.outletName,
      expiresAt: current.expiresAt,
    );
  }

  void lockOwnerMode() {
    final current = state;
    if (current == null) return;
    state = PosSession(
      accessToken: current.accessToken,
      email: current.email,
      name: current.name,
      role: 'BARISTA',
      accountRole: current.accountRole,
      ownerModeExpiresAt: null,
      outletId: current.outletId,
      outletName: current.outletName,
      expiresAt: current.expiresAt,
    );
  }

  void clear() => state = null;
}

final posSessionProvider =
    NotifierProvider<PosSessionNotifier, PosSession?>(PosSessionNotifier.new);
