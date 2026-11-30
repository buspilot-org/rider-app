/// Public links to a stop or a route, printed as QR codes in lobbies and at
/// stops (internal concept/public-web.md, "QR codes in public places"):
///
/// - `https://buspilot.org/s/<code>`: a stop;
/// - `https://buspilot.org/r/<code>`: a route.
///
/// The code is 7 characters of lowercase Crockford base32 without i, l, o
/// and u (server#70). A printed sheet adds `?src=<sheet id>` for the
/// operator's scan count, which the app ignores. There is no operator name
/// in the path. Without the app the same link opens the web page; with it,
/// Android App Links and iOS Universal Links open the app.
library;

import 'invite_link.dart' show inviteHost;

enum PublicLinkKind { stop, route }

class PublicLink {
  const PublicLink(this.kind, this.code);

  final PublicLinkKind kind;

  /// Lower case, as the server stores it.
  final String code;

  /// The link as printed (without `?src=`).
  Uri get uri => Uri.https(inviteHost, '/${kind == PublicLinkKind.stop ? 's' : 'r'}/$code');

  @override
  bool operator ==(Object other) => other is PublicLink && other.kind == kind && other.code == code;

  @override
  int get hashCode => Object.hash(kind, code);

  @override
  String toString() => 'PublicLink($kind, $code)';
}

/// `^[0-9a-hjkmnp-tv-z]{7}$` on the server; any letter case here, as the
/// server matches it in lower case.
final _code = RegExp(r'^[0-9a-hjkmnp-tv-z]{7}$');

const _hosts = {inviteHost, 'www.$inviteHost'};

/// The public link in a scanned or opened value, or null for anything else
/// (an invite link, another site, a malformed code).
PublicLink? publicLinkFrom(String raw) {
  final uri = Uri.tryParse(raw.trim());
  if (uri == null || uri.scheme != 'https' || !_hosts.contains(uri.host) || uri.hasFragment) return null;
  if (uri.hasPort && uri.port != 443) return null;
  final segments = uri.pathSegments;
  // A trailing slash leaves an empty last segment.
  final parts = segments.length == 3 && segments.last.isEmpty ? segments.sublist(0, 2) : segments;
  if (parts.length != 2) return null;
  final kind = switch (parts.first) {
    's' => PublicLinkKind.stop,
    'r' => PublicLinkKind.route,
    _ => null,
  };
  final code = parts[1].toLowerCase();
  if (kind == null || !_code.hasMatch(code)) return null;
  return PublicLink(kind, code);
}

/// The public link in a Google Play install referrer. The website's install
/// banner links to Play with `referrer=link%3D<url-encoded page link>`
/// (website, src/components/public/InstallBanner.astro), and Play hands the
/// app the decoded referrer: `link=https%3A%2F%2Fbuspilot.org%2Fs%2F<code>`.
/// Null for any other referrer (organic installs: `utm_source=google-play…`).
PublicLink? publicLinkFromReferrer(String? referrer) {
  if (referrer == null || referrer.isEmpty) return null;
  final Map<String, String> params;
  try {
    params = Uri.splitQueryString(referrer);
  } on ArgumentError {
    return null; // A malformed %-escape.
  }
  final link = params['link'];
  return link == null ? null : publicLinkFrom(link);
}
