/// Public links to a stop or a route, printed as QR codes in lobbies and at
/// stops (internal concept/public-web.md, "QR codes in public places"):
///
/// - `https://buspilot.org/s/<code>`: a stop;
/// - `https://buspilot.org/r/<code>`: a route.
///
/// The code is 7 characters of lowercase Crockford base32 without i, l, o
/// and u (server#70). A printed sheet adds `?src=<sheet id>` for the
/// operator's scan count, which the app ignores. Without the app the same
/// link opens the web page; with it, Android App Links and iOS Universal
/// Links open the app.
///
/// An operator may also switch on readable links with a name it chose
/// (server#71), for websites and emails, never on printed sheets:
/// `https://buspilot.org/s/<name>/<stop>` and `/r/<name>/<route>`. The
/// engine turns one into its code ([ReadableLink]).
library;

import 'invite_link.dart' show inviteHost;

enum PublicLinkKind { stop, route }

/// A link to a stop or a route: with its code ([PublicLink]) or readable
/// ([ReadableLink]).
sealed class AnyPublicLink {
  const AnyPublicLink(this.kind);

  final PublicLinkKind kind;

  /// The link itself (without `?src=`).
  Uri get uri;

  String get _prefix => kind == PublicLinkKind.stop ? 's' : 'r';
}

class PublicLink extends AnyPublicLink {
  const PublicLink(super.kind, this.code);

  /// Lower case, as the server stores it.
  final String code;

  @override
  Uri get uri => Uri.https(inviteHost, '/$_prefix/$code');

  @override
  bool operator ==(Object other) => other is PublicLink && other.kind == kind && other.code == code;

  @override
  int get hashCode => Object.hash(kind, code);

  @override
  String toString() => 'PublicLink($kind, $code)';
}

/// A link with the operator's chosen name and the stop's or route's own
/// word: `/s/hotel-sakura/lobby`. It may lead nowhere; the engine knows.
class ReadableLink extends AnyPublicLink {
  const ReadableLink(super.kind, this.name, this.slug);

  final String name;
  final String slug;

  @override
  Uri get uri => Uri.https(inviteHost, '/$_prefix/$name/$slug');

  @override
  bool operator ==(Object other) =>
      other is ReadableLink && other.kind == kind && other.name == name && other.slug == slug;

  @override
  int get hashCode => Object.hash(kind, name, slug);

  @override
  String toString() => 'ReadableLink($kind, $name, $slug)';
}

/// `^[0-9a-hjkmnp-tv-z]{7}$` on the server; any letter case here, as the
/// server matches it in lower case.
final _code = RegExp(r'^[0-9a-hjkmnp-tv-z]{7}$');

/// A part of a readable link, as the server checks it (at most 63
/// characters); any letter case here.
final _word = RegExp(r'^[a-z0-9]+(-[a-z0-9]+)*$');
bool _isWord(String s) => s.length <= 63 && _word.hasMatch(s);

const _hosts = {inviteHost, 'www.$inviteHost'};

/// The public link in a scanned or opened value, or null for anything else
/// (an invite link, another site, a malformed code).
AnyPublicLink? publicLinkFrom(String raw) {
  final uri = Uri.tryParse(raw.trim());
  if (uri == null || uri.scheme != 'https' || !_hosts.contains(uri.host) || uri.hasFragment) return null;
  if (uri.hasPort && uri.port != 443) return null;
  final List<String> segments;
  try {
    segments = uri.pathSegments;
  } on FormatException {
    return null; // A malformed %-escape.
  }
  // A trailing slash leaves an empty last segment.
  final parts = segments.length > 2 && segments.last.isEmpty ? segments.sublist(0, segments.length - 1) : segments;
  if (parts.length < 2 || parts.length > 3) return null;
  final kind = switch (parts.first) {
    's' => PublicLinkKind.stop,
    'r' => PublicLinkKind.route,
    _ => null,
  };
  if (kind == null) return null;
  final first = parts[1].toLowerCase();
  if (parts.length == 2) return _code.hasMatch(first) ? PublicLink(kind, first) : null;
  final slug = parts[2].toLowerCase();
  // `/s/<code>/live` is the web page's own address for its live times.
  if (slug == 'live' && _code.hasMatch(first)) return null;
  return _isWord(first) && _isWord(slug) ? ReadableLink(kind, first, slug) : null;
}

/// The public link in a Google Play install referrer. The website's install
/// banner links to Play with `referrer=link%3D<url-encoded page link>`
/// (website, src/components/public/InstallBanner.astro), and Play hands the
/// app the decoded referrer: `link=https%3A%2F%2Fbuspilot.org%2Fs%2F<code>`.
/// Null for any other referrer (organic installs: `utm_source=google-play…`).
AnyPublicLink? publicLinkFromReferrer(String? referrer) {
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
