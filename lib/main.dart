import 'dart:async';
import 'dart:io';

import 'package:app_links/app_links.dart';
import 'package:flutter/foundation.dart' show LicenseEntryWithLineBreaks, LicenseRegistry;
import 'package:flutter/services.dart' show rootBundle;
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:timezone/data/latest_10y.dart' as tzdata;

import 'src/app.dart';
import 'src/config.dart';
import 'src/data/live_api.dart';
import 'src/data/supabase_api.dart';
import 'src/platform/install_referrer.dart';
import 'src/push/fcm_push_service.dart';
import 'src/push/push_service.dart';
import 'src/state/app_state.dart';
import 'src/state/local_store.dart';
import 'src/ui/splash.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // The bundled brand font's licence, shown on the licence screen.
  LicenseRegistry.addLicense(() async* {
    yield LicenseEntryWithLineBreaks(['M PLUS Rounded 1c'], await rootBundle.loadString('assets/fonts/OFL.txt'));
  });
  if (!AppConfig.isConfigured) {
    runApp(const NotConfiguredApp());
    return;
  }
  tzdata.initializeTimeZones();
  await Supabase.initialize(
    url: AppConfig.supabaseUrl,
    publishableKey: AppConfig.supabaseKey,
    debug: false,
    // No auth deep links (anonymous sign-in only). Otherwise the Supabase
    // client would also read the link that opened the app.
    authOptions: const FlutterAuthClientOptions(detectSessionInUri: false),
  );
  final api = SupabaseApi(Supabase.instance.client);
  // iOS has no Firebase configuration yet.
  final PushService push = Platform.isAndroid ? await FcmPushService.create() : const NoPushService();
  final state = AppState(
    api: api,
    engine: AppConfig.engineUrl.isEmpty ? null : HttpEngineLive(baseUrl: AppConfig.engineUrl, token: api.accessToken),
    store: await LocalStore.open(),
    push: push,
    platform: Platform.isIOS ? 'ios' : 'android',
    installReferrer: Platform.isAndroid ? const PlayInstallReferrer() : const NoInstallReferrer(),
  );
  final appLinks = AppLinks();
  // Read before the first frame (the native launch screen still shows):
  // opened from a link or a notification, no splash.
  final initialLink = await appLinks.getInitialLink();
  final splash = splashOnStart(initialLink: initialLink, initialAlert: await push.initialAlert());
  // The link that started the app (else, on the first start after
  // installing from a stop's web page, that page's link from the Play
  // install referrer), then links while it runs.
  final links = () async* {
    final initial = initialLink ?? await state.installLink();
    if (initial != null) yield initial;
    yield* appLinks.uriLinkStream;
  }();
  runApp(RiderApp(state: state, links: links, splash: splash));
  unawaited(state.start());
}
