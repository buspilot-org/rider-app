/// Invite links. Canonical (README): `https://buspilot.org/join#code=<code>`.
/// The code is in the fragment, which browsers never send to a server, and
/// buspilot.org is the host the app links (Android App Links, iOS Universal
/// Links) are verified for. Also accepted:
///
/// - `https://buspilot.org/join/<code>` (the first format, in the concept);
/// - `https://app.buspilot.org/join#code=<code>` (the admin console's
///   default before the canonical format was settled).
const inviteHost = 'buspilot.org';

const _hosts = {inviteHost, 'www.$inviteHost', 'app.$inviteHost'};

/// The invite code in a scanned or opened value: a join link or a bare code.
/// Returns null for anything else (other URLs, empty text).
String? inviteCodeFrom(String raw) {
  final text = normalizeInviteInput(raw);
  if (text.isEmpty) return null;
  final uri = Uri.tryParse(text);
  if (uri != null && uri.hasScheme) {
    if (uri.scheme != 'https' || !_hosts.contains(uri.host)) return null;
    final segments = uri.pathSegments.where((s) => s.isNotEmpty).toList();
    if (segments.isEmpty || segments.first != 'join') return null;
    // https://<host>/join#code=<code>
    if (segments.length == 1 && uri.fragment.isNotEmpty) {
      final String? code;
      try {
        code = Uri.splitQueryString(uri.fragment)['code'];
      } on ArgumentError {
        return null; // A malformed %-escape.
      }
      return code == null ? null : _codeOrNull(code, decoded: true);
    }
    // https://buspilot.org/join/<code> (not on the admin console host).
    if (segments.length == 2 && uri.host != 'app.$inviteHost' && !uri.hasFragment) {
      return _codeOrNull(segments[1]);
    }
    return null;
  }
  return _codeOrNull(text);
}

/// Codes are letters and digits, typed with or without dashes and spaces.
String? _codeOrNull(String value, {bool decoded = false}) {
  final String v;
  try {
    v = (decoded ? value : Uri.decodeComponent(value)).trim();
  } on ArgumentError {
    return null; // A malformed %-escape.
  }
  if (!RegExp(r'^[A-Za-z0-9][A-Za-z0-9 \-]{3,40}$').hasMatch(v)) return null;
  return v.toUpperCase();
}

/// [raw] with full-width letters, digits and spaces (typed with a Japanese
/// keyboard) as ASCII, dash look-alikes as '-', and trimmed. The server
/// drops everything but A–Z and 0–9 before checking the code, so a
/// full-width code would otherwise never match.
String normalizeInviteInput(String raw) {
  final out = StringBuffer();
  for (final rune in raw.runes) {
    if (rune >= 0xFF01 && rune <= 0xFF5E) {
      out.writeCharCode(rune - 0xFEE0); // Full-width ASCII.
    } else if (rune == 0x3000 || rune == 0x00A0) {
      out.write(' '); // Ideographic and no-break space.
    } else if (_invisible.contains(rune)) {
      continue; // Pasted text: zero-width characters, soft hyphen.
    } else if (_dashes.contains(rune)) {
      out.write('-');
    } else {
      out.writeCharCode(rune);
    }
  }
  return out.toString().trim();
}

/// Hyphens, dashes, the minus sign and the long-vowel marks.
const _dashes = {0x2010, 0x2011, 0x2012, 0x2013, 0x2014, 0x2015, 0x2043, 0x2212, 0x30FC, 0xFE63, 0xFF70};

/// Zero-width space, non-joiner, joiner, byte order mark, soft hyphen.
const _invisible = {0x200B, 0x200C, 0x200D, 0xFEFF, 0x00AD};
