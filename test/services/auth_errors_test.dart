import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:catatan_keuangan_pintar/services/auth_errors.dart';

void main() {
  test('wrong or expired code', () {
    for (final msg in [
      'Token has expired or is invalid',
      'Invalid OTP',
      'otp_expired',
    ]) {
      expect(friendlyAuthError(AuthException(msg)), contains('Kode salah'));
    }
  });

  test('rate limits', () {
    expect(
      friendlyAuthError(
        AuthException(
          'For security purposes, you can only request this after 52 seconds.',
        ),
      ),
      contains('Terlalu sering'),
    );
    expect(
      friendlyAuthError(AuthException('email rate limit exceeded')),
      contains('Terlalu sering'),
    );
  });

  test('network and password problems', () {
    expect(
      friendlyAuthError(Exception('Failed host lookup: x.supabase.co')),
      contains('koneksi'),
    );
    expect(
      friendlyAuthError(
        AuthException(
          'New password should be different from the old password.',
        ),
      ),
      contains('berbeda'),
    );
    expect(
      friendlyAuthError(
        AuthException('Password should be at least 6 characters'),
      ),
      contains('minimal 6'),
    );
  });

  test('unknown errors never leak raw text', () {
    final out = friendlyAuthError(StateError('some internal detail 0xDEAD'));
    expect(out, isNot(contains('0xDEAD')));
  });
}
