import 'dart:async';
import 'dart:convert';

import 'package:material_ui/material_ui.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:webview_flutter/webview_flutter.dart';

import '../config.dart';
import 'widgets.dart';

/// Builds the captcha that gets a token before the first anonymous sign-in
/// ([TurnstileView]; tests pass a stand-in). It calls [onToken] once with a
/// token, or [onFailed] when no token can be had (offline, blocked).
typedef CaptchaViewBuilder = Widget Function(
  BuildContext context, {
  required String siteKey,
  required String language,
  required bool dark,
  required void Function(String token) onToken,
  required VoidCallback onFailed,
});

Widget turnstileViewBuilder(
  BuildContext context, {
  required String siteKey,
  required String language,
  required bool dark,
  required void Function(String token) onToken,
  required VoidCallback onFailed,
}) => TurnstileView(siteKey: siteKey, language: language, dark: dark, onToken: onToken, onFailed: onFailed);

/// Cloudflare Turnstile in a web view (Turnstile runs only in a browser).
/// Appearance "interaction-only": nothing shows unless Cloudflare asks the
/// person to tick the box, so most first starts see only the loading screen.
/// The page is loaded with [AppConfig.captchaPageUrl] as its address, which
/// must be one of the widget's hostnames in Cloudflare.
class TurnstileView extends StatefulWidget {
  const TurnstileView({
    super.key,
    required this.siteKey,
    required this.language,
    required this.dark,
    required this.onToken,
    required this.onFailed,
  });

  final String siteKey;
  final String language;
  final bool dark;
  final void Function(String token) onToken;
  final VoidCallback onFailed;

  /// No token and no request to interact within this time: give up (the
  /// start screen then offers to try again).
  static const timeout = Duration(seconds: 30);

  /// Once the person is asked to tick the box: how long they have.
  static const interactiveTimeout = Duration(minutes: 3);

  @override
  State<TurnstileView> createState() => _TurnstileViewState();
}

class _TurnstileViewState extends State<TurnstileView> {
  late final WebViewController _controller;
  Timer? _timeout;
  bool _interactive = false;
  bool _done = false;

  @override
  void initState() {
    super.initState();
    _controller = WebViewController()
      ..setJavaScriptMode(JavaScriptMode.unrestricted)
      ..setBackgroundColor(const Color(0x00000000))
      ..addJavaScriptChannel('Captcha', onMessageReceived: (m) => _message(m.message))
      ..setNavigationDelegate(
        NavigationDelegate(
          onNavigationRequest: _navigation,
          onWebResourceError: (e) {
            if (e.isForMainFrame ?? true) _fail('load: ${e.errorCode} ${e.description}');
          },
        ),
      )
      ..loadHtmlString(
        turnstileHtml(siteKey: widget.siteKey, language: widget.language, dark: widget.dark),
        baseUrl: AppConfig.captchaPageUrl,
      );
    _timeout = Timer(TurnstileView.timeout, () => _fail('timeout'));
  }

  /// Only the captcha page and Cloudflare's challenge frames load here;
  /// links in the widget (privacy, terms) open in the browser.
  NavigationDecision _navigation(NavigationRequest request) {
    final uri = Uri.tryParse(request.url);
    if (uri == null) return NavigationDecision.prevent;
    if (request.url == AppConfig.captchaPageUrl ||
        uri.scheme == 'about' ||
        uri.scheme == 'data' ||
        uri.host == 'challenges.cloudflare.com') {
      return NavigationDecision.navigate;
    }
    if (request.isMainFrame && (uri.scheme == 'https' || uri.scheme == 'http')) {
      unawaited(launchUrl(uri, mode: LaunchMode.externalApplication));
    }
    return NavigationDecision.prevent;
  }

  void _message(String message) {
    if (_done || !mounted) return;
    if (message.startsWith('token:')) {
      _done = true;
      _timeout?.cancel();
      widget.onToken(message.substring('token:'.length));
    } else if (message == 'interactive') {
      // The person has to tick the box: show it, and wait for them.
      _timeout?.cancel();
      _timeout = Timer(TurnstileView.interactiveTimeout, () => _fail('no answer'));
      setState(() => _interactive = true);
    } else {
      _fail(message);
    }
  }

  void _fail(String why) {
    if (_done) return;
    _done = true;
    _timeout?.cancel();
    debugPrint('Captcha failed: $why');
    widget.onFailed();
  }

  @override
  void dispose() {
    _timeout?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final view = SizedBox(
      // Turnstile's widget is 300 x 65; invisible until it needs the person.
      width: 320,
      height: _interactive ? 80 : 1,
      child: WebViewWidget(controller: _controller),
    );
    // Invisible: nothing for screen readers or taps.
    if (!_interactive) return ExcludeSemantics(child: IgnorePointer(child: view));
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 16, 8, 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Text(context.l10n.captchaHint, textAlign: TextAlign.center),
            ),
            const SizedBox(height: 8),
            view,
          ],
        ),
      ),
    );
  }
}

/// The page that runs Turnstile and reports to the app through the
/// `Captcha` channel: `token:<token>`, `interactive`, or `error:<code>`.
String turnstileHtml({required String siteKey, required String language, required bool dark}) {
  final options = jsonEncode({
    'sitekey': siteKey,
    'appearance': 'interaction-only',
    'language': language,
    'theme': dark ? 'dark' : 'light',
    // Each token is checked once by Supabase Auth; the app asks for a new
    // one (a new page) when it needs another. An error is final here (the
    // app offers to try again) rather than Turnstile retrying unseen.
    'refresh-expired': 'never',
    'retry': 'never',
  });
  return '''<!doctype html>
<html><head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<style>html,body{margin:0;background:transparent;display:flex;justify-content:center}</style>
<script>
function send(m){Captcha.postMessage(m)}
function onTurnstileLoad(){
  var o=$options;
  o.callback=function(t){send('token:'+t)};
  o['before-interactive-callback']=function(){send('interactive')};
  o['error-callback']=function(c){send('error:'+c);return true};
  o['expired-callback']=function(){send('error:expired')};
  o['timeout-callback']=function(){send('error:timeout')};
  o['unsupported-callback']=function(){send('error:unsupported')};
  turnstile.render('#captcha',o);
}
</script>
<script src="https://challenges.cloudflare.com/turnstile/v0/api.js?onload=onTurnstileLoad&render=explicit" async defer onerror="send('error:load')"></script>
</head><body><div id="captcha"></div></body></html>''';
}
