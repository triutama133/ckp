import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';
import 'package:catatan_keuangan_pintar/services/auth_errors.dart';
import 'package:catatan_keuangan_pintar/services/locale_service.dart';
import 'package:catatan_keuangan_pintar/services/password_reset_api.dart';

/// Reset a forgotten password with a one-time code sent by email.
/// Three steps: email, code, new password. No link to click.
class ForgotPasswordScreen extends StatefulWidget {
  /// Prefills the email (when opened from Settings).
  final String? initialEmail;

  /// Backend; defaults to Supabase. Replaceable in tests.
  final PasswordResetApi? api;

  const ForgotPasswordScreen({super.key, this.initialEmail, this.api});

  @override
  State<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

enum _Step { email, code, password }

class _ForgotPasswordScreenState extends State<ForgotPasswordScreen> {
  static const _codeLength = 6;
  static const _resendSeconds = 60;

  late final PasswordResetApi _api = widget.api ?? SupabasePasswordResetApi();
  late final TextEditingController _email = TextEditingController(
    text: widget.initialEmail ?? '',
  );
  final _code = TextEditingController();
  final _password = TextEditingController();
  final _confirm = TextEditingController();

  _Step _step = _Step.email;
  bool _busy = false;
  bool _obscure = true;
  bool _obscureConfirm = true;
  bool _finished = false;
  int _resendIn = 0;
  Timer? _timer;

  @override
  void dispose() {
    _timer?.cancel();
    _email.dispose();
    _code.dispose();
    _password.dispose();
    _confirm.dispose();
    // Left halfway after a correct code: don't keep that session open.
    if (!_finished) unawaited(_api.cancel());
    super.dispose();
  }

  void _toast(String message, {bool error = false}) {
    if (!mounted) return;
    final cs = Theme.of(context).colorScheme;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            message,
            style: error ? TextStyle(color: cs.onErrorContainer) : null,
          ),
          backgroundColor: error ? cs.errorContainer : null,
        ),
      );
  }

  void _startCooldown() {
    _timer?.cancel();
    setState(() => _resendIn = _resendSeconds);
    _timer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return t.cancel();
      setState(() => _resendIn--);
      if (_resendIn <= 0) t.cancel();
    });
  }

  Future<void> _sendCode({bool resend = false}) async {
    final email = _email.text.trim();
    if (!isValidEmail(email)) {
      _toast(
        tr('Masukkan email yang valid', 'Enter a valid email address'),
        error: true,
      );
      return;
    }
    setState(() => _busy = true);
    try {
      await _api.requestCode(email);
      if (!mounted) return;
      _startCooldown();
      _code.clear();
      setState(() => _step = _Step.code);
      if (resend) _toast(tr('Kode baru dikirim', 'New code sent'));
    } catch (e) {
      _toast(friendlyAuthError(e), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _verify() async {
    final code = _code.text.trim();
    if (code.length != _codeLength || _busy) return;
    setState(() => _busy = true);
    try {
      await _api.verifyCode(_email.text.trim(), code);
      if (!mounted) return;
      setState(() => _step = _Step.password);
    } catch (e) {
      _code.clear();
      _toast(friendlyAuthError(e), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _savePassword() async {
    final pw = _password.text;
    if (pw.length < 6) {
      _toast(
        tr(
          'Password minimal 6 karakter',
          'Password must be at least 6 characters',
        ),
        error: true,
      );
      return;
    }
    if (pw != _confirm.text) {
      _toast(
        tr(
          'Konfirmasi password tidak sama',
          'Password confirmation does not match',
        ),
        error: true,
      );
      return;
    }
    setState(() => _busy = true);
    try {
      final mustLogin = await _api.setNewPassword(pw);
      _finished = true;
      if (!mounted) return;
      _toast(tr('Password berhasil diubah.', 'Password updated.'));
      if (mustLogin) {
        context.go('/login');
      } else if (context.canPop()) {
        context.pop();
      } else {
        context.go('/home');
      }
    } catch (e) {
      _toast(friendlyAuthError(e), error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _back() {
    if (_step == _Step.code) {
      setState(() => _step = _Step.email);
    } else if (context.canPop()) {
      context.pop();
    } else {
      context.go('/login');
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final tt = Theme.of(context).textTheme;

    final (IconData icon, String title, String subtitle) = switch (_step) {
      _Step.email => (
        Icons.lock_reset_rounded,
        tr('Lupa password?', 'Forgot password?'),
        tr(
          'Masukkan email akunmu. Kami kirim kode 6 digit ke email itu.',
          'Enter your account email. We will send a 6-digit verification code.',
        ),
      ),
      _Step.code => (
        Icons.mark_email_read_outlined,
        tr('Masukkan kode', 'Enter code'),
        tr(
          'Kode 6 digit dikirim ke ${_email.text.trim()}. Cek juga folder spam.',
          'A 6-digit code was sent to ${_email.text.trim()}. Check spam too.',
        ),
      ),
      _Step.password => (
        Icons.password_rounded,
        tr('Buat password baru', 'Create new password'),
        tr(
          'Kode benar. Pilih password baru untuk akunmu.',
          'Code verified. Choose a new password for your account.',
        ),
      ),
    };

    return Scaffold(
      appBar: AppBar(
        leading: BackButton(onPressed: _busy ? null : _back),
        title: Text(tr('Lupa password', 'Forgot password')),
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Icon(icon, size: 64, color: cs.primary),
                const SizedBox(height: 16),
                Text(
                  title,
                  textAlign: TextAlign.center,
                  style: tt.headlineSmall,
                ),
                const SizedBox(height: 8),
                Text(
                  subtitle,
                  textAlign: TextAlign.center,
                  style: tt.bodyMedium?.copyWith(color: cs.onSurfaceVariant),
                ),
                const SizedBox(height: 28),
                AnimatedSwitcher(
                  duration: const Duration(milliseconds: 200),
                  child: KeyedSubtree(
                    key: ValueKey(_step),
                    child: switch (_step) {
                      _Step.email => _emailStep(),
                      _Step.code => _codeStep(cs, tt),
                      _Step.password => _passwordStep(),
                    },
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _busyChild(String label) => _busy
      ? SizedBox(
          height: 20,
          width: 20,
          child: CircularProgressIndicator(
            strokeWidth: 2,
            color: Theme.of(
              context,
            ).colorScheme.onSurface.withValues(alpha: 0.5),
          ),
        )
      : Text(label);

  Widget _emailStep() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: _email,
          enabled: !_busy,
          keyboardType: TextInputType.emailAddress,
          autofillHints: const [AutofillHints.email],
          autocorrect: false,
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => _busy ? null : _sendCode(),
          decoration: InputDecoration(
            labelText: 'Email',
            hintText: tr('nama@email.com', 'name@email.com'),
            prefixIcon: const Icon(Icons.email_outlined),
          ),
        ),
        const SizedBox(height: 20),
        FilledButton(
          onPressed: _busy ? null : _sendCode,
          child: _busyChild(tr('Kirim kode', 'Send code')),
        ),
      ],
    );
  }

  Widget _codeStep(ColorScheme cs, TextTheme tt) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: _code,
          autofocus: true,
          enabled: !_busy,
          keyboardType: TextInputType.number,
          textAlign: TextAlign.center,
          maxLength: _codeLength,
          autofillHints: const [AutofillHints.oneTimeCode],
          inputFormatters: [FilteringTextInputFormatter.digitsOnly],
          style: tt.headlineMedium?.copyWith(
            letterSpacing: 12,
            fontWeight: FontWeight.w700,
          ),
          decoration: const InputDecoration(
            counterText: '',
            hintText: '······',
          ),
          // Verify as soon as the last digit is typed or pasted.
          onChanged: (v) {
            setState(() {}); // enables/disables the Verifikasi button
            if (v.length == _codeLength) _verify();
          },
        ),
        const SizedBox(height: 20),
        FilledButton(
          onPressed: _busy || _code.text.length != _codeLength ? null : _verify,
          child: _busyChild(tr('Verifikasi', 'Verify')),
        ),
        const SizedBox(height: 8),
        TextButton(
          onPressed: (_busy || _resendIn > 0)
              ? null
              : () => _sendCode(resend: true),
          child: Text(
            _resendIn > 0
                ? tr(
                    'Kirim ulang kode ($_resendIn dtk)',
                    'Resend code (${_resendIn}s)',
                  )
                : tr('Kirim ulang kode', 'Resend code'),
          ),
        ),
        TextButton(
          onPressed: _busy ? null : () => setState(() => _step = _Step.email),
          child: Text(tr('Ganti email', 'Change email')),
        ),
      ],
    );
  }

  Widget _passwordStep() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: _password,
          enabled: !_busy,
          obscureText: _obscure,
          autofocus: true,
          autofillHints: const [AutofillHints.newPassword],
          textInputAction: TextInputAction.next,
          decoration: InputDecoration(
            labelText: tr('Password baru', 'New password'),
            helperText: tr('Minimal 6 karakter', 'Minimum 6 characters'),
            prefixIcon: const Icon(Icons.lock_outline),
            suffixIcon: IconButton(
              tooltip: _obscure
                  ? tr('Tampilkan', 'Show')
                  : tr('Sembunyikan', 'Hide'),
              icon: Icon(
                _obscure
                    ? Icons.visibility_outlined
                    : Icons.visibility_off_outlined,
              ),
              onPressed: () => setState(() => _obscure = !_obscure),
            ),
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _confirm,
          enabled: !_busy,
          obscureText: _obscureConfirm,
          autofillHints: const [AutofillHints.newPassword],
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => _busy ? null : _savePassword(),
          decoration: InputDecoration(
            labelText: tr('Ulangi password baru', 'Repeat new password'),
            prefixIcon: const Icon(Icons.lock_outline),
            suffixIcon: IconButton(
              tooltip: _obscureConfirm
                  ? tr('Tampilkan', 'Show')
                  : tr('Sembunyikan', 'Hide'),
              icon: Icon(
                _obscureConfirm
                    ? Icons.visibility_outlined
                    : Icons.visibility_off_outlined,
              ),
              onPressed: () =>
                  setState(() => _obscureConfirm = !_obscureConfirm),
            ),
          ),
        ),
        const SizedBox(height: 20),
        FilledButton(
          onPressed: _busy ? null : _savePassword,
          child: _busyChild(tr('Simpan password', 'Save password')),
        ),
      ],
    );
  }
}
