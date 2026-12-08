import 'package:catatan_keuangan_pintar/services/locale_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

final RegExp _emailPattern = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

/// Returns true when [email] has a valid `local@domain.tld` shape after trim.
bool isValidEmail(String? email) =>
    email != null && _emailPattern.hasMatch(email.trim());

/// True when [error] looks like a connectivity/DNS/timeout problem.
bool isNetworkError(Object error) {
  final raw = error is AuthException ? error.message : error.toString();
  final m = raw.toLowerCase();
  return m.contains('failed host lookup') ||
      m.contains('socketexception') ||
      m.contains('clientexception') ||
      m.contains('network is unreachable') ||
      m.contains('network') ||
      m.contains('connection') ||
      m.contains('timed out');
}

/// Turns auth/network errors into short localized messages for the user.
String friendlyAuthError(Object error) {
  final raw = error is AuthException ? error.message : error.toString();
  final m = raw.toLowerCase();

  if (isNetworkError(error)) {
    return tr(
      'Tidak ada koneksi internet. Coba lagi setelah terhubung.',
      'No internet connection. Please try again when connected.',
    );
  }
  if (m.contains('rate limit') ||
      m.contains('security purposes') ||
      m.contains('too many')) {
    return tr(
      'Terlalu sering meminta kode. Tunggu sebentar lalu coba lagi.',
      'Too many requests. Please wait a moment and try again.',
    );
  }
  if (m.contains('expired') ||
      (m.contains('invalid') && (m.contains('token') || m.contains('otp')))) {
    return tr(
      'Kode salah atau sudah kedaluwarsa. Periksa kodenya atau minta kode baru.',
      'Invalid or expired code. Check the code or request a new one.',
    );
  }
  if (m.contains('different from the old') || m.contains('same password')) {
    return tr(
      'Password baru harus berbeda dari password lama.',
      'New password must be different from your current password.',
    );
  }
  if (m.contains('weak') ||
      (m.contains('password') && m.contains('at least'))) {
    return tr(
      'Password terlalu lemah. Gunakan minimal 6 karakter.',
      'Password is too weak. Use at least 6 characters.',
    );
  }
  if (m.contains('not authorized') || m.contains('not allowed')) {
    return tr(
      'Server belum diizinkan mengirim email ke alamat ini. Hubungi admin aplikasi.',
      'Server is not authorized to send email to this address.',
    );
  }
  return tr(
    'Terjadi kesalahan. Coba lagi.',
    'Something went wrong. Try again.',
  );
}
