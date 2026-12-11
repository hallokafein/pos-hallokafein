import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hallo_kafein_pos/features/pos/auth_screen.dart';
import 'package:hallo_kafein_pos/features/pos/pos_api_client.dart';

void main() {
  testWidgets('rejects a short bootstrap secret before calling the API',
      (tester) async {
    final api = _FakeBootstrapApi(statusCode: 429);
    await _pumpAuth(tester, api);
    await _fillBootstrapForm(tester, secret: '1456');

    await tester.tap(find.text('Buat outlet dan akun owner'));
    await tester.pumpAndSettle();

    expect(find.text('Kode pendaftaran harus minimal 24 karakter'),
        findsOneWidget);
    expect(api.bootstrapCalls, 0);
  });

  testWidgets('shows and hides the login password', (tester) async {
    final api = _FakeBootstrapApi(statusCode: 429);
    await tester.pumpWidget(
      ProviderScope(
        overrides: [posApiClientProvider.overrideWithValue(api)],
        child: MaterialApp(
          home: AuthScreen(onAuthenticated: (_) {}),
        ),
      ),
    );
    await tester.enterText(
        find.byKey(const ValueKey('login-password')), 'password-aman-123');

    EditableText field() => tester.widget<EditableText>(find.descendant(
          of: find.byKey(const ValueKey('login-password')),
          matching: find.byType(EditableText),
        ));

    expect(field().obscureText, isTrue);

    await tester.tap(find.byKey(const ValueKey('login-password-visibility')));
    await tester.pump();
    expect(field().obscureText, isFalse);

    await tester.tap(find.byKey(const ValueKey('login-password-visibility')));
    await tester.pump();
    expect(field().obscureText, isTrue);
  });

  testWidgets('explains the retry delay after bootstrap is rate limited',
      (tester) async {
    final api = _FakeBootstrapApi(statusCode: 429);
    await _pumpAuth(tester, api);
    await _fillBootstrapForm(tester, secret: 'a' * 24);

    await tester.tap(find.text('Buat outlet dan akun owner'));
    await tester.pumpAndSettle();

    expect(api.bootstrapCalls, 1);
    expect(
      find.text(
        'Terlalu banyak percobaan. Coba lagi sekitar 15 menit lagi. '
        'Pastikan kode pendaftaran benar.',
      ),
      findsOneWidget,
    );
  });
}

Future<void> _pumpAuth(WidgetTester tester, _FakeBootstrapApi api) async {
  await tester.pumpWidget(
    ProviderScope(
      overrides: [posApiClientProvider.overrideWithValue(api)],
      child: MaterialApp(
        home: AuthScreen(onAuthenticated: (_) {}),
      ),
    ),
  );
  await tester.tap(find.text('Siapkan outlet pertama'));
  await tester.pumpAndSettle();
}

Future<void> _fillBootstrapForm(
  WidgetTester tester, {
  required String secret,
}) async {
  final fields = find.byType(TextFormField);
  await tester.enterText(fields.at(0), secret);
  await tester.enterText(fields.at(1), 'Yuna Coffee');
  await tester.enterText(fields.at(2), 'Yuna Owner');
  await tester.enterText(fields.at(3), 'yuna@example.com');
  await tester.enterText(fields.at(4), 'password-aman-123');
}

class _FakeBootstrapApi extends PosApiClient {
  _FakeBootstrapApi({required this.statusCode})
      : super(baseUrl: 'https://pos.example.test');

  final int statusCode;
  int bootstrapCalls = 0;

  @override
  Future<Map<String, dynamic>> bootstrap({
    required String secret,
    required String outletName,
    required String ownerName,
    required String email,
    required String password,
  }) async {
    bootstrapCalls += 1;
    final request = RequestOptions(path: '/api/v1/auth/bootstrap');
    throw DioException(
      requestOptions: request,
      response: Response<Map<String, dynamic>>(
        requestOptions: request,
        statusCode: statusCode,
        headers: Headers.fromMap({
          'retry-after': ['900']
        }),
        data: {'message': 'Too many authentication attempts'},
      ),
    );
  }
}
