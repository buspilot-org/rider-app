import 'dart:async';

/// The captcha for anonymous sign-in (server#10): a sign-in asks for a
/// token, the captcha view over everything answers. Part of [AppState]
/// (rider-app#130).
class CaptchaGate {
  CaptchaGate(this._onChanged);

  /// [pending] or [attempt] changed.
  final void Function() _onChanged;

  Completer<String?>? _waiting;

  /// Whether a sign-in waits for a captcha token: the app shows the captcha
  /// over everything ([attempt] keys it, so each request gets a new page and
  /// a new token).
  bool get pending => _waiting != null;
  int attempt = 0;

  /// A captcha token for the next anonymous sign-in; null when none can be
  /// had (offline, blocked).
  Future<String?> token() async {
    final previous = _waiting;
    if (previous != null && !previous.isCompleted) previous.complete(null);
    final c = _waiting = Completer<String?>();
    attempt++;
    _onChanged();
    try {
      return await c.future;
    } finally {
      if (identical(_waiting, c)) {
        _waiting = null;
        _onChanged();
      }
    }
  }

  /// The captcha's token (from the captcha view).
  void solved(String token) {
    final c = _waiting;
    if (c != null && !c.isCompleted) c.complete(token);
  }

  /// The captcha could not get a token (from the captcha view), or the
  /// sign-in gives up.
  void failed() {
    final c = _waiting;
    if (c != null && !c.isCompleted) c.complete(null);
  }
}
