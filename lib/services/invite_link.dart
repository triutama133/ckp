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

/// The message people receive: a link that opens the app, and the code to
/// type by hand if the link does not open it.
String inviteMessage(String token, {String? groupName}) {
  final where = (groupName == null || groupName.trim().isEmpty)
      ? 'grup keuangan'
      : 'grup "${groupName.trim()}"';
  return 'Kamu diundang ke $where di Catatan Keuangan Pintar.\n'
      'Buka link ini di HP yang sudah terpasang aplikasinya: ${inviteLinkFor(token)}\n\n'
      'Atau buka Gabung grup dan tempel kode ini: $token';
}
