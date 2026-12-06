import 'package:material_ui/material_ui.dart' show ThemeMode;

import 'local_store.dart';

/// Languages the app is translated into: Japanese and English for the first
/// release. The ARB setup stays, so more languages can come back later.
const supportedLanguages = ['ja', 'en'];

/// Language and theme, remembered on this phone only. Part of `AppState`
/// (rider-app#130), which also tells the server and push about a new
/// language.
class Preferences {
  Preferences({required this.store, required this.phoneLanguage, required this.onChanged});

  final LocalStore store;

  /// The phone's language code.
  final String Function() phoneLanguage;
  final void Function() onChanged;

  /// The chosen language, or null to follow the phone. A stored language
  /// that is no longer offered (a device may have chosen German, which is
  /// gone) counts as none, everywhere: MaterialApp, settings, language
  /// screen and the language sent to the engine.
  String? get chosenLanguage {
    final chosen = store.language;
    return chosen != null && supportedLanguages.contains(chosen) ? chosen : null;
  }

  /// The language in use: the chosen one, else the phone's if supported,
  /// else English.
  String get language {
    final chosen = chosenLanguage;
    if (chosen != null) return chosen;
    final phone = phoneLanguage();
    return supportedLanguages.contains(phone) ? phone : 'en';
  }

  /// Auto (follow the phone), light or dark. Anything else stored counts as
  /// Auto.
  ThemeMode get themeMode => switch (store.theme) {
    'light' => ThemeMode.light,
    'dark' => ThemeMode.dark,
    _ => ThemeMode.system,
  };

  Future<void> setThemeMode(ThemeMode mode) async {
    await store.setTheme(switch (mode) {
      ThemeMode.light => 'light',
      ThemeMode.dark => 'dark',
      ThemeMode.system => null,
    });
    onChanged();
  }
}
