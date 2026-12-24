import 'dart:async';
import 'dart:io';

import 'package:app_links/app_links.dart';
import 'package:flutter/foundation.dart' show LicenseEntryWithLineBreaks, LicenseRegistry, debugPrint;
import 'package:flutter/services.dart' show rootBundle;
import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:timezone/data/latest_10y.dart' as tzdata;

import 'src/app.dart';
import 'src/area/area_nearby.dart';
import 'src/area/area_service.dart';
import 'src/area/member_area_source.dart';
import 'src/config.dart';
import 'src/data/channel_client.dart';
import 'src/data/file_cache.dart';
import 'src/data/live_api.dart';
import 'src/data/supabase_api.dart';
import 'src/platform/app_folder.dart';
import 'src/platform/app_info.dart';
import 'src/platform/device_position.dart';
import 'src/platform/install_referrer.dart';
import 'src/platform/map_tile_cache.dart';
import 'src/platform/stop_map_store.dart';
import 'src/push/fcm_push_service.dart';
import 'src/push/push_alert.dart';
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
  // Logos, covers and route lines kept across starts (rider-app#145).
  final files = DiskFileCache();
  final api = SupabaseApi(Supabase.instance.client, files: files);
  // iOS has no Firebase configuration yet.
  final PushService push = Platform.isAndroid ? await FcmPushService.create() : const NoPushService();
  final state = AppState(
    api: api,
    engine: AppConfig.engineUrl.isEmpty ? null : HttpEngineLive(baseUrl: AppConfig.engineUrl, token: api.accessToken, files: files),
    channels: CentrifugeConnection.open,
    store: await LocalStore.open(),
    push: push,
    platform: Platform.isIOS ? 'ios' : 'android',
    installReferrer: Platform.isAndroid ? const PlayInstallReferrer() : const NoInstallReferrer(),
    areas: AppConfig.engineUrl.isEmpty
        ? null
        : Areas(
            source: HttpAreaSource(baseUrl: AppConfig.engineUrl),
            cache: FileAreaCache(),
            // Only for signed-in clients, and out of backups (rider-app#199).
            memberSource: MemberAreaSource(baseUrl: AppConfig.engineUrl, token: api.accessToken),
            memberCache: FileAreaCache(folderOutOfBackups, 'member-areas'),
            // Operators working in Office who want to be found (server#113).
            listedSource: HttpAreaSource.listed(baseUrl: AppConfig.engineUrl),
            listedCache: FileAreaCache(null, 'listed-areas'),
          ),
    // Only with open timetables: the position sorts their stops.
    position: AppConfig.engineUrl.isEmpty ? const NoPositionSource() : DevicePositionSource(),
    mapTiles: const MapLibreTileCache(),
    stopMapStore: const MapLibreStopMapStore(),
    files: files,
    captchaSiteKey: AppConfig.turnstileSiteKey,
    buildNumber: AppInfo.buildNumber,
  );
  final appLinks = AppLinks();
  final initialLink = appLinks.getInitialLink().then<Uri?>(
    (uri) => uri,
    onError: (Object e) {
      debugPrint('Initial link unavailable ($e)');
      return null;
    },
  );
  // Read before the first frame (the native launch screen still shows):
  // opened from a link or a notification, no splash. Briefly: when unsure,
  // no splash (an opened notification must never wait behind it).
  final splash = await Future.wait<Object?>([initialLink, push.initialAlert()])
      .then((r) => splashOnStart(initialLink: r[0] as Uri?, initialAlert: r[1] as PushAlert?))
      .timeout(const Duration(milliseconds: 400), onTimeout: () => false);
  // The link that started the app (else, on the first start after
  // installing from a stop's web page, that page's link from the Play
  // install referrer), then links while it runs.
  final links = () async* {
    final initial = await initialLink ?? await state.links.installLink();
    if (initial != null) yield initial;
    yield* appLinks.uriLinkStream;
  }();
  runApp(RiderApp(state: state, links: links, splash: splash));
  unawaited(state.start());
}
