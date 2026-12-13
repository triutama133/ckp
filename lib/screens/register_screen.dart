import 'package:catatan_keuangan_pintar/widgets/coinvlo_icons.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:catatan_keuangan_pintar/core/theme/finance_palette.dart';
import 'package:catatan_keuangan_pintar/services/auth_errors.dart';
import 'package:catatan_keuangan_pintar/services/auth_service.dart';
import 'package:catatan_keuangan_pintar/services/locale_service.dart';

class RegisterScreen extends StatefulWidget {
  const RegisterScreen({super.key});

  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _emailController = TextEditingController();
  final _passwordController = TextEditingController();
  final _confirmPasswordController = TextEditingController();
  bool _isLoading = false;
  bool _obscurePassword = true;
  bool _obscureConfirmPassword = true;
  bool _agreeToTerms = false;

  @override
  void dispose() {
    _nameController.dispose();
    _emailController.dispose();
    _passwordController.dispose();
    _confirmPasswordController.dispose();
    super.dispose();
  }

  Future<void> _signUpWithEmail() async {
    if (!_formKey.currentState!.validate()) return;

    if (!_agreeToTerms) {
      final cs = Theme.of(context).colorScheme;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            tr(
              'Anda harus menyetujui syarat dan ketentuan',
              'You must agree to the Terms & Conditions',
            ),
            style: TextStyle(color: cs.onErrorContainer),
          ),
          backgroundColor: cs.errorContainer,
        ),
      );
      return;
    }

    setState(() => _isLoading = true);

    try {
      final response = await AuthService.instance.signUpWithEmail(
        email: _emailController.text.trim(),
        password: _passwordController.text,
        fullName: _nameController.text.trim(),
      );

      if (!mounted) return;
      final hasSession =
          response.session != null || AuthService.instance.isLoggedIn;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            hasSession
                ? tr(
                    'Registrasi berhasil! Selamat datang!',
                    'Registration successful! Welcome!',
                  )
                : tr(
                    'Akun dibuat. Cek email Anda untuk verifikasi lalu login.',
                    'Account created. Check your email to verify, then sign in.',
                  ),
          ),
          backgroundColor: context.finance.income,
        ),
      );
      context.go(hasSession ? '/home' : '/login');
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '${tr('Registrasi gagal', 'Sign-up failed')}: ${_getErrorMessage(e)}',
            ),
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  // ignore: unused_element
  Future<void> _signUpWithGoogle() async {
    setState(() => _isLoading = true);

    try {
      final response = await AuthService.instance.signInWithGoogle();

      if (response == null) {
        return;
      }

      if (mounted) {
        context.go('/home');
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              '${tr('Registrasi Google gagal', 'Google sign-up failed')}: ${_getErrorMessage(e)}',
            ),
            backgroundColor: Theme.of(context).colorScheme.error,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isLoading = false);
    }
  }

  void _showTermsDialog() {
    showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(tr('Syarat & Ketentuan', 'Terms & Conditions')),
        content: SingleChildScrollView(
          child: Text(
            tr(
              'Dengan membuat akun CoinVlo, data grup bersama Anda disinkronkan secara aman ke cloud, sementara transaksi pribadi tersimpan lokal di perangkat kecuali Anda mencadangkannya.',
              'By creating a CoinVlo account, your shared group data syncs securely to the cloud while personal entries remain local to your device unless backed up.',
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: Text(tr('Tutup', 'Close')),
          ),
          FilledButton(
            onPressed: () {
              setState(() => _agreeToTerms = true);
              Navigator.of(ctx).pop();
            },
            child: Text(tr('Setuju', 'Agree')),
          ),
        ],
      ),
    );
  }

  String _getErrorMessage(Object error) {
    final msg = error.toString();
    if (msg.contains('User already registered') ||
        msg.contains('already been registered')) {
      return tr(
        'Email sudah terdaftar. Silakan login atau reset password',
        'Email already registered. Please sign in or reset password',
      );
    } else if (msg.contains('Password should be at least')) {
      return tr(
        'Password minimal 6 karakter',
        'Password must be at least 6 characters',
      );
    } else if (isNetworkError(error)) {
      return tr('Tidak ada koneksi internet', 'No internet connection');
    } else if (msg.contains('Invalid email')) {
      return tr('Format email tidak valid', 'Invalid email format');
    }
    return tr(
      'Terjadi kesalahan. Coba lagi',
      'Something went wrong. Try again',
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          onPressed: () => context.pop(),
        ),
        title: Text(tr('Daftar Akun', 'Create Account')),
        centerTitle: true,
      ),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Form(
              key: _formKey,
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  // Icon
                  Icon(
                    Icons.person_add_rounded,
                    size: 64,
                    color: Theme.of(context).colorScheme.primary,
                  ),
                  const SizedBox(height: 24),

                  // Full Name Field
                  TextFormField(
                    controller: _nameController,
                    keyboardType: TextInputType.name,
                    autofillHints: const [AutofillHints.name],
                    textInputAction: TextInputAction.next,
                    textCapitalization: TextCapitalization.words,
                    decoration: InputDecoration(
                      labelText: tr('Nama Lengkap', 'Full Name'),
                      hintText: tr(
                        'Masukkan nama lengkap',
                        'Enter your full name',
                      ),
                      prefixIcon: const CoinVloIcon(
                        CoinVloIconKind.person,
                        inheritColor: true,
                      ),
                    ),
                    validator: (value) {
                      final trimmed = value?.trim() ?? '';
                      if (trimmed.isEmpty) {
                        return tr('Nama harus diisi', 'Name is required');
                      }
                      if (trimmed.length < 3) {
                        return tr(
                          'Nama minimal 3 karakter',
                          'Name must be at least 3 characters',
                        );
                      }
                      return null;
                    },
                    enabled: !_isLoading,
                  ),
                  const SizedBox(height: 16),

                  // Email Field
                  TextFormField(
                    controller: _emailController,
                    keyboardType: TextInputType.emailAddress,
                    autofillHints: const [AutofillHints.email],
                    textInputAction: TextInputAction.next,
                    decoration: InputDecoration(
                      labelText: 'Email',
                      hintText: tr('nama@email.com', 'name@email.com'),
                      prefixIcon: const Icon(Icons.email_outlined),
                    ),
                    validator: (value) {
                      final trimmed = value?.trim() ?? '';
                      if (trimmed.isEmpty) {
                        return tr('Email harus diisi', 'Email is required');
                      }
                      if (!isValidEmail(trimmed)) {
                        return tr('Email tidak valid', 'Invalid email address');
                      }
                      return null;
                    },
                    enabled: !_isLoading,
                  ),
                  const SizedBox(height: 16),

                  // Password Field
                  TextFormField(
                    controller: _passwordController,
                    obscureText: _obscurePassword,
                    autofillHints: const [AutofillHints.newPassword],
                    textInputAction: TextInputAction.next,
                    decoration: InputDecoration(
                      labelText: 'Password',
                      hintText: tr(
                        'Minimal 6 karakter',
                        'Minimum 6 characters',
                      ),
                      prefixIcon: const Icon(Icons.lock_outlined),
                      suffixIcon: IconButton(
                        icon: Icon(
                          _obscurePassword
                              ? Icons.visibility_outlined
                              : Icons.visibility_off_outlined,
                        ),
                        onPressed: () {
                          setState(() => _obscurePassword = !_obscurePassword);
                        },
                      ),
                    ),
                    validator: (value) {
                      if (value == null || value.isEmpty) {
                        return tr(
                          'Password harus diisi',
                          'Password is required',
                        );
                      }
                      if (value.length < 6) {
                        return tr(
                          'Password minimal 6 karakter',
                          'Password must be at least 6 characters',
                        );
                      }
                      return null;
                    },
                    enabled: !_isLoading,
                  ),
                  const SizedBox(height: 16),

                  // Confirm Password Field
                  TextFormField(
                    controller: _confirmPasswordController,
                    obscureText: _obscureConfirmPassword,
                    autofillHints: const [AutofillHints.newPassword],
                    textInputAction: TextInputAction.done,
                    onFieldSubmitted: (_) =>
                        _isLoading ? null : _signUpWithEmail(),
                    decoration: InputDecoration(
                      labelText: tr('Konfirmasi Password', 'Confirm Password'),
                      hintText: tr(
                        'Masukkan password lagi',
                        'Re-enter your password',
                      ),
                      prefixIcon: const Icon(Icons.lock_outlined),
                      suffixIcon: IconButton(
                        icon: Icon(
                          _obscureConfirmPassword
                              ? Icons.visibility_outlined
                              : Icons.visibility_off_outlined,
                        ),
                        onPressed: () {
                          setState(
                            () => _obscureConfirmPassword =
                                !_obscureConfirmPassword,
                          );
                        },
                      ),
                    ),
                    validator: (value) {
                      if (value == null || value.isEmpty) {
                        return tr(
                          'Konfirmasi password harus diisi',
                          'Please confirm your password',
                        );
                      }
                      if (value != _passwordController.text) {
                        return tr(
                          'Password tidak cocok',
                          'Passwords do not match',
                        );
                      }
                      return null;
                    },
                    enabled: !_isLoading,
                  ),
                  const SizedBox(height: 16),

                  // Terms Agreement Checkbox
                  Row(
                    children: [
                      Checkbox(
                        value: _agreeToTerms,
                        onChanged: _isLoading
                            ? null
                            : (value) {
                                setState(() => _agreeToTerms = value ?? false);
                              },
                      ),
                      Expanded(
                        child: GestureDetector(
                          onTap: _isLoading
                              ? null
                              : () {
                                  setState(
                                    () => _agreeToTerms = !_agreeToTerms,
                                  );
                                },
                          child: Text.rich(
                            TextSpan(
                              text: tr(
                                'Saya setuju dengan ',
                                'I agree to the ',
                              ),
                              style: TextStyle(
                                color: Theme.of(
                                  context,
                                ).colorScheme.onSurfaceVariant,
                              ),
                              children: [
                                TextSpan(
                                  text: tr(
                                    'Syarat & Ketentuan',
                                    'Terms & Conditions',
                                  ),
                                  recognizer: TapGestureRecognizer()
                                    ..onTap = _isLoading
                                        ? null
                                        : _showTermsDialog,
                                  style: TextStyle(
                                    color: Theme.of(
                                      context,
                                    ).colorScheme.primary,
                                    fontWeight: FontWeight.bold,
                                    decoration: TextDecoration.underline,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 24),

                  // Register Button
                  ElevatedButton(
                    onPressed: _isLoading ? null : _signUpWithEmail,
                    style: ElevatedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      backgroundColor: Theme.of(context).colorScheme.primary,
                      foregroundColor: Theme.of(context).colorScheme.onPrimary,
                    ),
                    child: _isLoading
                        ? SizedBox(
                            height: 20,
                            width: 20,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              valueColor: AlwaysStoppedAnimation<Color>(
                                Theme.of(context).colorScheme.onPrimary,
                              ),
                            ),
                          )
                        : Text(
                            tr('Daftar', 'Sign Up'),
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                  ),
                  const SizedBox(height: 24),

                  /* Google Sign-In temporarily disabled
                  // Divider
                  Row(
                    children: [
                      Expanded(child: Divider(color: Theme.of(context).colorScheme.outlineVariant)),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 16),
                        child: Text(
                          tr('atau', 'or'),
                          style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
                        ),
                      ),
                      Expanded(child: Divider(color: Theme.of(context).colorScheme.outlineVariant)),
                    ],
                  ),
                  const SizedBox(height: 16),

                  // Google Sign Up Button
                  OutlinedButton.icon(
                    onPressed: _isLoading ? null : _signUpWithGoogle,
                    style: OutlinedButton.styleFrom(
                      padding: const EdgeInsets.symmetric(vertical: 16),
                      shape: RoundedRectangleBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                      side: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
                    ),
                    icon: Image.asset(
                      'assets/google_logo.png',
                      height: 24,
                      width: 24,
                      errorBuilder: (_, __, ___) => const Icon(Icons.login, size: 24),
                    ),
                    label: const Text(
                      tr('Daftar dengan Google', 'Sign up with Google'),
                      style: TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  */

                  // Login Link
                  Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        tr('Sudah punya akun? ', 'Already have an account? '),
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                      GestureDetector(
                        onTap: _isLoading ? null : () => context.pop(),
                        child: Text(
                          tr('Login', 'Sign In'),
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.primary,
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                    ],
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
