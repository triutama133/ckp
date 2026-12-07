/// The link that brings someone into a group: `ckp://invite?token=…`.
String inviteLinkFor(String token) => Uri(
  scheme: 'ckp',
  host: 'invite',
  queryParameters: {'token': token},
).toString();

/// Pulls the invite code out of an incoming link, or null when [uri] is not an
/// invite link. Accepts `ckp://invite?token=…` and `ckp:///invite?token=…`.
String? inviteTokenFrom(Uri uri) {
  if (uri.scheme != 'ckp') return null;
  final isInvite =
      uri.host == 'invite' || uri.path == '/invite' || uri.path == 'invite';
  if (!isInvite) return null;
  final token = uri.queryParameters['token']?.trim();
  return (token == null || token.isEmpty) ? null : token;
}

/// An invite link that arrived before the app could show it (cold start, or
/// the person was not logged in yet). The router hands it to the join screen
/// the next time the person reaches Home.
class PendingInvite {
  PendingInvite._();
  static String? _token;

  static void set(String token) => _token = token;

  /// Returns the waiting code once, then forgets it.
  static String? take() {
    final t = _token;
    _token = null;
    return t;
  }
}
