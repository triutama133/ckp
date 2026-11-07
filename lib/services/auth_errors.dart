import 'package:supabase_flutter/supabase_flutter.dart';

/// Turns auth/network errors into short Indonesian messages for the user.
String friendlyAuthError(Object error) {
  final raw = error is AuthException ? error.message : error.toString();
  final m = raw.toLowerCase();

  if (m.contains('failed host lookup') ||
      m.contains('socketexception') ||
      m.contains('network is unreachable') ||
      m.contains('connection')) {
    return 'Tidak ada koneksi internet. Coba lagi setelah terhubung.';
  }
  if (m.contains('rate limit') ||
      m.contains('security purposes') ||
      m.contains('too many')) {
    return 'Terlalu sering meminta kode. Tunggu sebentar lalu coba lagi.';
  }
  if (m.contains('expired') ||
      (m.contains('invalid') && (m.contains('token') || m.contains('otp')))) {
    return 'Kode salah atau sudah kedaluwarsa. Periksa kodenya atau minta kode baru.';
  }
  if (m.contains('different from the old') || m.contains('same password')) {
    return 'Password baru harus berbeda dari password lama.';
  }
  if (m.contains('weak') ||
      (m.contains('password') && m.contains('at least'))) {
    return 'Password terlalu lemah. Gunakan minimal 6 karakter.';
  }
  if (m.contains('not authorized') || m.contains('not allowed')) {
    return 'Server belum diizinkan mengirim email ke alamat ini. Hubungi admin aplikasi.';
  }
  return 'Terjadi kesalahan. Coba lagi.';
}
