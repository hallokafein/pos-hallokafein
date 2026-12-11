import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../shared/app_theme.dart';
import '../../shared/brand_cat_icon.dart';
import 'pos_api_client.dart';

class AuthScreen extends ConsumerStatefulWidget {
  const AuthScreen({
    super.key,
    required this.onAuthenticated,
    this.sessionError,
  });

  final ValueChanged<Map<String, dynamic>> onAuthenticated;
  final String? sessionError;

  @override
  ConsumerState<AuthScreen> createState() => _AuthScreenState();
}

class _AuthScreenState extends ConsumerState<AuthScreen> {
  final _formKey = GlobalKey<FormState>();
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _secret = TextEditingController();
  final _outlet = TextEditingController();
  final _name = TextEditingController();
  bool _isBootstrap = false;
  bool _busy = false;
  bool _obscureSecret = true;
  bool _obscurePassword = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _error = widget.sessionError;
  }

  @override
  void didUpdateWidget(covariant AuthScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.sessionError != widget.sessionError &&
        widget.sessionError != null) {
      _error = widget.sessionError;
    }
  }

  @override
  void dispose() {
    _email.dispose();
    _password.dispose();
    _secret.dispose();
    _outlet.dispose();
    _name.dispose();
    super.dispose();
  }

  String? _required(String? value) =>
      value == null || value.trim().isEmpty ? 'Wajib diisi' : null;

  String? _validateBootstrapSecret(String? value) {
    final secret = value?.trim() ?? '';
    if (secret.isEmpty) return 'Wajib diisi';
    if (secret.length < 24) {
      return 'Kode pendaftaran harus minimal 24 karakter';
    }
    return null;
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final api = ref.read(posApiClientProvider);
      final session = _isBootstrap
          ? await api.bootstrap(
              secret: _secret.text.trim(),
              outletName: _outlet.text.trim(),
              ownerName: _name.text.trim(),
              email: _email.text.trim(),
              password: _password.text,
            )
          : await api.login(
              email: _email.text.trim(),
              password: _password.text,
            );
      if (mounted) widget.onAuthenticated(session);
    } on DioException catch (error) {
      final statusCode = error.response?.statusCode;
      final responseBody = error.response?.data;
      final message =
          responseBody is Map<String, dynamic> ? responseBody['message'] : null;
      if (statusCode == 429) {
        final retryAfter = int.tryParse(
          error.response?.headers.value('retry-after') ?? '',
        );
        final waitText = retryAfter == null
            ? 'beberapa menit lagi'
            : retryAfter >= 60
                ? 'sekitar ${(retryAfter / 60).ceil()} menit lagi'
                : '$retryAfter detik lagi';
        setState(() => _error =
            'Terlalu banyak percobaan. Coba lagi $waitText. Pastikan kode pendaftaran benar.');
      } else if (_isBootstrap && statusCode == 401) {
        setState(() => _error =
            'Kode pendaftaran tidak cocok. Minta kode terbaru ke admin.');
      } else if (_isBootstrap && statusCode == 409 && message is String) {
        setState(() => _error = message.contains('closed')
            ? 'Owner pertama sudah dibuat. Silakan masuk dengan akun Owner.'
            : message);
      } else {
        setState(() => _error = message is String
            ? message
            : 'Tidak dapat terhubung. Periksa koneksi internet.');
      }
    } catch (_) {
      setState(() => _error = 'Gagal masuk. Periksa kembali data akun.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
        body: SafeArea(
          child: Center(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 460),
                child: Form(
                  key: _formKey,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const BrandCatIcon(size: 44),
                      const SizedBox(height: 18),
                      Text(
                        _isBootstrap
                            ? 'Siapkan outlet pertama'
                            : 'Masuk ke POS',
                        style: const TextStyle(
                          fontSize: 25,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -.6,
                        ),
                      ),
                      const SizedBox(height: 5),
                      const Text(
                        'Gunakan akun yang terdaftar untuk outlet Anda.',
                        style: TextStyle(
                          color: AppPalette.inkFaint,
                          fontSize: 12,
                        ),
                      ),
                      const SizedBox(height: 20),
                      if (_isBootstrap) ...[
                        TextFormField(
                          controller: _secret,
                          key: const ValueKey('bootstrap-secret'),
                          obscureText: _obscureSecret,
                          autocorrect: false,
                          enableSuggestions: false,
                          decoration: InputDecoration(
                            labelText: 'Kode pendaftaran (min. 24 karakter)',
                            border: const OutlineInputBorder(),
                            suffixIcon: IconButton(
                              tooltip: _obscureSecret
                                  ? 'Tampilkan rahasia'
                                  : 'Sembunyikan rahasia',
                              onPressed: () => setState(
                                () => _obscureSecret = !_obscureSecret,
                              ),
                              icon: Icon(_obscureSecret
                                  ? Icons.visibility_outlined
                                  : Icons.visibility_off_outlined),
                            ),
                          ),
                          validator: _validateBootstrapSecret,
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: _outlet,
                          decoration: const InputDecoration(
                            labelText: 'Nama outlet',
                            border: OutlineInputBorder(),
                          ),
                          validator: _required,
                        ),
                        const SizedBox(height: 12),
                        TextFormField(
                          controller: _name,
                          decoration: const InputDecoration(
                            labelText: 'Nama owner',
                            border: OutlineInputBorder(),
                          ),
                          validator: _required,
                        ),
                        const SizedBox(height: 12),
                      ],
                      TextFormField(
                        controller: _email,
                        keyboardType: TextInputType.emailAddress,
                        decoration: const InputDecoration(
                          labelText: 'Email',
                          border: OutlineInputBorder(),
                        ),
                        validator: (value) =>
                            value != null && value.contains('@')
                                ? null
                                : 'Masukkan email yang valid',
                      ),
                      const SizedBox(height: 12),
                      TextFormField(
                        controller: _password,
                        key: const ValueKey('login-password'),
                        obscureText: _obscurePassword,
                        decoration: InputDecoration(
                          labelText: 'Kata sandi (minimal 12 karakter)',
                          border: const OutlineInputBorder(),
                          suffixIcon: IconButton(
                            key: const ValueKey('login-password-visibility'),
                            tooltip: _obscurePassword
                                ? 'Tampilkan kata sandi'
                                : 'Sembunyikan kata sandi',
                            onPressed: () => setState(
                              () => _obscurePassword = !_obscurePassword,
                            ),
                            icon: Icon(_obscurePassword
                                ? Icons.visibility_outlined
                                : Icons.visibility_off_outlined),
                          ),
                        ),
                        validator: (value) =>
                            value != null && value.length >= 12
                                ? null
                                : 'Minimal 12 karakter',
                      ),
                      if (_error != null) ...[
                        const SizedBox(height: 12),
                        Text(_error!,
                            style: const TextStyle(color: AppPalette.warning)),
                      ],
                      const SizedBox(height: 18),
                      SizedBox(
                        width: double.infinity,
                        child: FilledButton(
                          onPressed: _busy ? null : _submit,
                          child: Text(_busy
                              ? 'Memproses…'
                              : _isBootstrap
                                  ? 'Buat outlet dan akun owner'
                                  : 'Masuk'),
                        ),
                      ),
                      const SizedBox(height: 8),
                      TextButton(
                        onPressed: _busy
                            ? null
                            : () => setState(() {
                                  _isBootstrap = !_isBootstrap;
                                  _error = null;
                                }),
                        child: Text(_isBootstrap
                            ? 'Sudah punya akun? Masuk'
                            : 'Siapkan outlet pertama'),
                      ),
                      const SizedBox(height: 5),
                      const Text(
                        'Akun Owner pertama dibuat oleh admin dengan kode pendaftaran.',
                        style: TextStyle(
                          fontSize: 10,
                          height: 1.4,
                          color: AppPalette.inkFaint,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      );
}
