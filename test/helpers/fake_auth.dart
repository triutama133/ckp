import 'dart:convert';

import 'fake_supabase.dart';

String _b64(Object o) =>
    base64Url.encode(utf8.encode(jsonEncode(o))).replaceAll('=', '');

/// A token the client accepts as unexpired.
String jwt(String userId) {
  final exp = DateTime.now().add(const Duration(hours: 1));
  return '${_b64({'alg': 'HS256', 'typ': 'JWT'})}.'
      '${_b64({'sub': userId, 'exp': exp.millisecondsSinceEpoch ~/ 1000, 'role': 'authenticated'})}.sig';
}

Map<String, dynamic> userJson(String id, String email, {String? name}) => {
  'id': id,
  'aud': 'authenticated',
  'role': 'authenticated',
  'email': email,
  'created_at': DateTime(2026).toUtc().toIso8601String(),
  'app_metadata': <String, dynamic>{},
  'user_metadata': {if (name != null) 'full_name': name},
};

Map<String, dynamic> sessionJson(String id, String email, {String? name}) => {
  'access_token': jwt(id),
  'token_type': 'bearer',
  'expires_in': 3600,
  'refresh_token': 'refresh-$id',
  'user': userJson(id, email, name: name),
};

/// Makes the fake server accept any password sign-in for [id].
void serverAcceptsSignIn(
  FakeSupabaseHttp api,
  String id,
  String email, {
  String? name,
}) {
  api.on(
    'POST',
    '/auth/v1/token',
    (r) => FakeReply.ok(sessionJson(id, email, name: name)),
  );
}
