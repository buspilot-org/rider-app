import 'package:flutter/widgets.dart' show Brightness;

/// The MapLibre styles of this build: light and dark, with the label
/// language. Part of `AppState` (rider-app#130).
class MapStyle {
  const MapStyle({required this.url, required this.urlDark});

  /// MapLibre style, with `{lang}` for the map language; empty: no maps in
  /// this build. See `AppConfig.mapStyleUrl`.
  final String url;

  /// Dark MapLibre style for the dark theme (`{lang}` as in [url]); empty:
  /// [url] in both.
  final String urlDark;

  /// Whether maps are dark in a theme of [brightness].
  bool isDark(Brightness brightness) => brightness == Brightness.dark && url.isNotEmpty && urlDark.isNotEmpty;

  /// The map style for a theme of [brightness] and the app's [language]:
  /// Japanese map labels for `ja`, English for everything else.
  String styleFor(Brightness brightness, String language) =>
      (isDark(brightness) ? urlDark : url).replaceAll('{lang}', language == 'ja' ? 'ja' : 'en');
}
