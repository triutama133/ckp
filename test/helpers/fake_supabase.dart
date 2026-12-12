import 'dart:convert';

import 'package:http/http.dart' as http;

/// What the app sent to the fake Supabase server.
class FakeRequest {
  final String method;
  final Uri url;
  final Map<String, String> headers;
  final String body;
  FakeRequest(this.method, this.url, this.headers, this.body);

  String get path => url.path;
  dynamic get json => body.isEmpty ? null : jsonDecode(body);

  /// `.single()` / `.maybeSingle()` ask for one object instead of a list.
  bool get wantsObject =>
      (headers['accept'] ?? '').contains('vnd.pgrst.object+json');
}

class FakeReply {
  final int status;
  final Object? body;
  const FakeReply(this.status, [this.body]);

  /// A normal answer: JSON `body`.
  const FakeReply.ok(Object? body) : this(200, body);

  /// Postgres/PostgREST error as the app would see it.
  FakeReply.error(int status, String code, [String message = 'error'])
    : this(status, {'code': code, 'message': message, 'details': null});
}

typedef FakeHandler = FakeReply Function(FakeRequest request);

/// A stand-in for the Supabase REST API, so cloud-mode code runs in tests
/// without a network. Register answers with [on]; anything not registered
/// gets an empty list (reads) or a plain success (writes).
class FakeSupabaseHttp extends http.BaseClient {
  final List<FakeRequest> requests = [];
  final Map<String, FakeHandler> _routes = {};

  /// `on('POST', '/rest/v1/rpc/find_user_by_email', (r) => ...)`
  void on(String method, String path, FakeHandler handler) {
    _routes['${method.toUpperCase()} $path'] = handler;
  }

  void clearRoutes() => _routes.clear();
  void clearRequests() => requests.clear();

  Iterable<FakeRequest> sent(String method, String path) =>
      requests.where((r) => r.method == method.toUpperCase() && r.path == path);

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    final body = request is http.Request ? request.body : '';
    final headers = {
      for (final e in request.headers.entries) e.key.toLowerCase(): e.value,
    };
    final method = request.method.toUpperCase();
    final fake = FakeRequest(method, request.url, headers, body);
    requests.add(fake);

    final handler = _routes['$method ${request.url.path}'];
    FakeReply reply;
    if (handler != null) {
      reply = handler(fake);
    } else if (method == 'GET') {
      reply = fake.wantsObject
          ? FakeReply.error(406, 'PGRST116', 'The result contains 0 rows')
          : const FakeReply.ok([]);
    } else {
      reply = const FakeReply(201, []);
    }

    final encoded = reply.body == null ? '' : jsonEncode(reply.body);
    return http.StreamedResponse(
      Stream.value(utf8.encode(encoded)),
      reply.status,
      headers: {'content-type': 'application/json'},
      request: request,
    );
  }
}
