/// Build-time configuration, passed with `--dart-define-from-file`.
/// See `config/example.json`; the real file (`config/local.json`) is
/// git-ignored.
class AppConfig {
  /// Supabase API URL, e.g. http://127.0.0.1:55321 for the local stack.
  static const supabaseUrl = String.fromEnvironment('SUPABASE_URL');

  /// Supabase publishable (anon) key. Public by design; RLS protects data.
  static const supabaseKey = String.fromEnvironment('SUPABASE_PUBLISHABLE_KEY');

  /// The Buspilot map styles (OpenMapTiles schema), hosted by the website.
  /// `{lang}` becomes `ja` or `en`. Which tiles they load is decided on the
  /// server, so the tile source can change without an app update; the app
  /// never names a tile provider.
  static const buspilotMapStyle = 'https://buspilot.org/maps/styles/buspilot-{lang}.json';
  static const buspilotMapStyleDark = 'https://buspilot.org/maps/styles/buspilot-{lang}-dark.json';

  /// Development only: a MapLibre style URL instead of the Buspilot styles
  /// (`{lang}` allowed), or `none` for a build without maps (arrival times
  /// only). Empty: the Buspilot styles.
  static const _mapStyleOverride = String.fromEnvironment('MAP_STYLE_OVERRIDE');

  /// Development only: the dark style that goes with [_mapStyleOverride].
  /// Empty: the override style in both themes.
  static const _mapStyleOverrideDark = String.fromEnvironment('MAP_STYLE_OVERRIDE_DARK');

  /// Light map style (`{lang}` placeholder). Empty: no map.
  static const mapStyleUrl =
      _mapStyleOverride == '' ? buspilotMapStyle : (_mapStyleOverride == 'none' ? '' : _mapStyleOverride);

  /// Dark map style for the dark theme (`{lang}` placeholder). Empty: the
  /// light style in both themes.
  static const mapStyleUrlDark = _mapStyleOverride == '' ? buspilotMapStyleDark : _mapStyleOverrideDark;

  /// Base URL of the engine's Live API, e.g. http://127.0.0.1:8090 for a
  /// local engine. Empty: live data from Supabase only (polling).
  static const engineUrl = String.fromEnvironment('ENGINE_URL');

  /// Cloudflare Turnstile site key (public) of the Supabase project's
  /// captcha (server#10). Set: the first anonymous sign-in sends a captcha
  /// token. Empty: no captcha (local stack, or a project without one).
  static const turnstileSiteKey = String.fromEnvironment('TURNSTILE_SITE_KEY');

  /// The address the captcha page is loaded as; its host must be one of the
  /// Turnstile widget's hostnames in Cloudflare.
  static const captchaPageUrl = 'https://buspilot.org/';

  /// Where a rider gets a newer version of the app (rider-app#97): the
  /// store listing on Android, the website elsewhere (no App Store listing
  /// yet).
  static const playStoreUrl = 'https://play.google.com/store/apps/details?id=org.buspilot.rider';

  /// The same listing in the Play Store app (rider-app#120); the https link
  /// when no app on the phone handles it.
  static const playStoreAppUrl = 'market://details?id=org.buspilot.rider';
  static const websiteUrl = 'https://buspilot.org/';

  /// The rider app's release notes on the website (rider-app#121,
  /// website#66), opened from "What's new" in settings: Japanese at the
  /// root, English under /en/, as `websiteUri` in settings_screen.dart.
  static const updatesUrlJa = 'https://buspilot.org/updates/rider';
  static const updatesUrlEn = 'https://buspilot.org/en/updates/rider';

  /// The release notes in the app's language [lang].
  static String updatesUrl(String lang) => lang == 'ja' ? updatesUrlJa : updatesUrlEn;

  static bool get isConfigured => supabaseUrl.isNotEmpty && supabaseKey.isNotEmpty;
}
