import 'dart:async';

import 'package:cupertino_ui/cupertino_ui.dart' show GlobalCupertinoLocalizations;
import 'package:flutter_localizations/flutter_localizations.dart' show GlobalWidgetsLocalizations;
import 'package:material_ui/material_ui.dart';

import 'data/invite_link.dart';
import 'data/models.dart' show Catalog, Subscription, isImportedId, parsePostCategory;
import 'data/pattern_dates.dart';
import 'data/public_link.dart';
import 'data/route_editions.dart';
import 'l10n/app_localizations.dart';
import 'push/push_alert.dart';
import 'state/app_state.dart';
import 'ui/alert_settings_screen.dart';
import 'ui/captcha_view.dart';
import 'ui/home_screen.dart';
import 'ui/join_screen.dart';
import 'ui/language_screen.dart';
import 'ui/live_trip_screen.dart';
import 'ui/news_screen.dart';
import 'ui/public_link_screen.dart';
import 'ui/route_screen.dart';
import 'ui/splash.dart';
import 'ui/theme.dart';
import 'ui/widgets.dart';

class RiderApp extends StatefulWidget {
  const RiderApp({
    super.key,
    required this.state,
    this.links,
    this.splash = false,
    this.captchaView = turnstileViewBuilder,
  });

  final AppState state;

  /// The captcha before the first anonymous sign-in ([TurnstileView]).
  final CaptchaViewBuilder captchaView;

  /// Show the animated splash ([SplashOverlay]): on a plain cold start, not
  /// when opened from a link or a notification ([splashOnStart]).
  final bool splash;

  /// Invite links opened while the app runs (and the one that started it).
  final Stream<Uri>? links;

  @override
  State<RiderApp> createState() => _RiderAppState();
}

class _RiderAppState extends State<RiderApp> with WidgetsBindingObserver {
  final _navigator = GlobalKey<NavigatorState>();
  final _messenger = GlobalKey<ScaffoldMessengerState>();
  StreamSubscription<Uri>? _linkSub;
  StreamSubscription<PushAlert>? _foregroundSub;
  StreamSubscription<PushAlert>? _openedSub;
  String? _pendingCode;

  /// A public stop or route link (printed QR code), opened once ready.
  AnyPublicLink? _pendingPublic;

  /// The first start was finished for a public link (no language screen).
  bool _quickStarted = false;

  /// A tapped notification, opened once the app is ready.
  PushAlert? _pendingAlert;
  Uri? _lastUri;
  DateTime? _lastAt;

  late bool _splash = widget.splash;

  AppState get state => widget.state;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    state.addListener(_maybeOpenPending);
    _linkSub = widget.links?.listen(_onLink);
    final push = state.push;
    _foregroundSub = push.foregroundAlerts.listen(_onForegroundAlert);
    _openedSub = push.openedAlerts.listen(_onOpenedAlert);
    push.initialAlert().then((a) {
      if (a != null && mounted) _onOpenedAlert(a);
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    state.removeListener(_maybeOpenPending);
    _linkSub?.cancel();
    _foregroundSub?.cancel();
    _openedSub?.cancel();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState s) {
    if (s == AppLifecycleState.resumed) state.resumed();
    if (s == AppLifecycleState.paused) state.paused();
    // iOS kills from the app switcher without `paused`: the cache file
    // first (rider-app#142).
    if (s == AppLifecycleState.inactive || s == AppLifecycleState.hidden || s == AppLifecycleState.detached) state.saveCache();
  }

  void _onLink(Uri uri) {
    final public = publicLinkFrom(uri.toString());
    final code = public == null ? inviteCodeFrom(uri.toString()) : null;
    // uriLinkStream may repeat the initial link right away; a later tap on
    // the same link opens the join screen again.
    final now = DateTime.now();
    if ((code == null && public == null) ||
        (uri == _lastUri && _lastAt != null && now.difference(_lastAt!) < const Duration(seconds: 3))) {
      return;
    }
    _lastUri = uri;
    _lastAt = now;
    // A link arrived after all (the Play install referrer, or while the
    // splash runs): straight to it.
    _endSplash();
    if (public != null) {
      _pendingPublic = public;
    } else {
      _pendingCode = code;
    }
    _maybeOpenPending();
  }

  /// The system shows nothing while the app is in the foreground: show the
  /// server's text in a snack bar with a button to the stop, and refresh.
  void _onForegroundAlert(PushAlert alert) {
    // Not before start or after "delete my data" (signed out).
    if (!state.isReady) return;
    // A post or a follow notice is in the catalog; an arrival or a
    // cancellation only needs the live state (rider-app#140).
    unawaited(
      alert.kind == AlertKind.news || alert.kind == AlertKind.followNotice
          ? state.refresh()
          : state.refreshLive(now: true),
    );
    // News of a category the rider hid in the list: no banner either. The
    // system still shows it when the app is in the background (the filter
    // is on this phone only; server#136).
    if (alert.kind == AlertKind.news && state.news.hiddenCategories.contains(parsePostCategory(alert.category))) return;
    final context = _navigator.currentContext;
    final messenger = _messenger.currentState;
    final text = [?alert.title, ?alert.body].join('\n');
    if (context == null || messenger == null || text.isEmpty) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(text),
          duration: const Duration(seconds: 8),
          action: SnackBarAction(
            label: AppLocalizations.of(context).alertShow,
            onPressed: () => _onOpenedAlert(alert),
          ),
        ),
      );
  }

  void _onOpenedAlert(PushAlert alert) {
    _endSplash();
    _pendingAlert = alert;
    _maybeOpenPending();
  }

  /// Opens the route (or live trip) of a notification at its stop. Loads
  /// fresh data first when the catalog does not have it yet (the app was
  /// started from the notification, or the trip is new).
  Future<void> _openAlert(PushAlert alert) async {
    // A follow ended or lost routes: the note is on home.
    if (alert.kind == AlertKind.followNotice) {
      // Behind it: on a weak link the app must not seem stuck (rider-app#174).
      final read = state.refresh();
      _navigator.currentState?.popUntil((r) => r.isFirst);
      // Moved to the new timetable: the follow that goes on, over home.
      if (alert.newSubscriptionId case final id?) {
        Subscription? follow() => state.catalog.subscriptions.where((s) => s.id == id).firstOrNull;
        if (follow() == null) await read;
        final found = state.isReady ? follow() : null;
        // Not over a page the rider opened meanwhile.
        if (found != null && !(_navigator.currentState?.canPop() ?? true)) {
          unawaited(
            _navigator.currentState?.push(MaterialPageRoute(builder: (_) => AlertSettingsScreen(subscription: found))),
          );
        }
        return;
      }
      unawaited(read);
      return;
    }
    // A news post: the news at once, scrolled to the post; when the post is
    // newer than the catalog, as soon as the refresh behind it brings it.
    if (alert.kind == AlertKind.news) {
      unawaited(state.refresh());
      final nav = _navigator.currentState;
      nav?.popUntil((r) => r.isFirst);
      unawaited(nav?.push(MaterialPageRoute(builder: (_) => NewsScreen(highlightPostId: alert.postId))));
      return;
    }
    Widget? screen() {
      final catalog = state.catalog;
      final seq = alert.stopSequence;
      if (alert.patternId case final patternId?) {
        final found = catalog.pattern(patternId);
        if (found == null) return null;
        return RouteScreen(
          routeId: found.$1.id,
          patternId: patternId,
          highlightSequence: seq,
          tripInstanceId: alert.tripInstanceId,
        );
      }
      if (alert.patternId == null && alert.stopId != null && isImportedId(alert.stopId!)) {
        return _importedAlertScreen(catalog, alert, state.clock());
      }
      if (alert.tripInstanceId case final tripId?) {
        if (state.liveTrip(tripId) == null) return null;
        return LiveTripScreen(tripInstanceId: tripId, highlightSequence: seq);
      }
      return null;
    }

    var target = screen();
    if (target == null) {
      await state.refresh();
      target = screen();
    }
    // Not visible any more, or the data was deleted meanwhile: stay put.
    if (target == null || !state.isReady) return;
    final page = target;
    unawaited(_navigator.currentState?.push(MaterialPageRoute(builder: (_) => page)));
  }

  /// An imported route's alert (by refs): the pattern of its trip, else
  /// the first that stops there, at the stop; without a route, the first
  /// route of the catalog that stops there (its timetable of today).
  static Widget? _importedAlertScreen(Catalog catalog, PushAlert alert, DateTime now) {
    final route = alert.routeId != null
        ? catalog.route(alert.routeId!)
        : (alert.tripId == null ? null : catalog.routeOfTrip(alert.tripId!)) ??
              catalog.eachLineOnce(catalog.routesServing(alert.stopId!, now), now).firstOrNull;
    if (route == null) return null;
    final patterns = route.patterns;
    final withTrip = patterns.where((p) => p.trips.any((t) => t.id == alert.tripId));
    for (final p in [...withTrip, ...patterns]) {
      final stops = p.stops.where((s) => s.stopId == alert.stopId).toList();
      if (stops.isEmpty) continue;
      final seq = stops.any((s) => s.sequence == alert.stopSequence) ? alert.stopSequence! : stops.first.sequence;
      return RouteScreen(routeId: route.id, patternId: p.id, highlightSequence: seq, tripId: alert.tripId);
    }
    return null;
  }

  /// Opens the join screen for a link, or the stop of a tapped
  /// notification, once the app is ready (after the language was chosen and
  /// the device signed in).
  void _maybeOpenPending() {
    // This build cannot sign in any more (rider-app#97): nothing on top of
    // the update screen. Links and notifications wait (the app is not
    // ready), which is moot: only the updated app opens them.
    if (state.updateRequired) {
      _navigator.currentState?.popUntil((route) => route.isFirst);
      return;
    }
    // After "delete my data" (back to the language screen) a tapped
    // notification of the deleted device is stale.
    if (state.startup == StartupState.chooseLanguage) _pendingAlert = null;
    if (state.startup != StartupState.chooseLanguage) _quickStarted = false;
    // First start from a stop's QR code: no language screen first (the
    // phone's language, changeable in settings); the bus comes first. Also
    // after "delete my data" (back at the language screen): the link is a
    // clear sign of what the rider wants.
    if (state.startup == StartupState.chooseLanguage && _pendingPublic != null && !_quickStarted) {
      _quickStarted = true;
      unawaited(state.finishOnboarding(null));
      return;
    }
    final nav = _navigator.currentState;
    // Not while Settings goes back after "delete my data": kept for the
    // language screen.
    if (nav == null || !state.isReady || _opening) return;
    final alert = _pendingAlert;
    final code = _pendingCode;
    final public = _pendingPublic;
    if (alert == null && code == null && public == null) return;
    _pendingAlert = null;
    _pendingCode = null;
    _pendingPublic = null;
    _opening = true;
    // After the frame that shows home. One at a time: the notification's
    // screen first, then the join screen on top of it.
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      try {
        if (alert != null) await _openAlert(alert);
        if (public != null) {
          unawaited(_navigator.currentState?.push(MaterialPageRoute(builder: (_) => PublicLinkScreen(link: public))));
        }
        if (code != null) {
          unawaited(_navigator.currentState?.push(
            MaterialPageRoute(builder: (_) => JoinScreen(initialCode: code)),
          ));
        }
      } finally {
        _opening = false;
      }
      // Anything that arrived meanwhile.
      _maybeOpenPending();
    });
    WidgetsBinding.instance.scheduleFrame();
  }

  bool _opening = false;

  void _endSplash() {
    if (_splash && mounted) setState(() => _splash = false);
  }

  @override
  Widget build(BuildContext context) {
    return AppScope(
      state: state,
      child: ListenableBuilder(
        listenable: state,
        builder: (context, _) {
          final chosen = state.preferences.chosenLanguage;
          return MaterialApp(
            navigatorKey: _navigator,
            scaffoldMessengerKey: _messenger,
            onGenerateTitle: (c) => AppLocalizations.of(c).appTitle,
            debugShowCheckedModeBanner: false,
            theme: buildTheme(Brightness.light),
            darkTheme: buildTheme(Brightness.dark),
            themeMode: state.preferences.themeMode,
            locale: chosen == null ? null : Locale(chosen),
            supportedLocales: AppLocalizations.supportedLocales,
            // Not AppLocalizations.localizationsDelegates: the generated list
            // still uses the Material and Cupertino localizations of
            // flutter_localizations, which material_ui does not read.
            localizationsDelegates: const [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
            ],
            localeResolutionCallback: (locale, supported) {
              for (final s in supported) {
                if (s.languageCode == locale?.languageCode) return s;
              }
              return const Locale('en');
            },
            // One root route that switches its content: replacing `home`
            // would reset the navigator and drop a join screen opened from
            // an invite link meanwhile.
            home: const _Root(),
            builder: (context, child) => Stack(
              fit: StackFit.expand,
              children: [
                // Screen readers too: nothing underneath while it shows, and no
                // ticking (the loading screen's loop reads the shared clock,
                // so it goes on at the same point when uncovered).
                if (child != null)
                  TickerMode(
                    enabled: !_splash,
                    child: ExcludeSemantics(excluding: _splash, child: child),
                  ),
                if (_splash) SplashOverlay(ready: state.startup != StartupState.loading, onDone: _endSplash),
                // Above everything, splash included: a sign-in can need it at
                // the start or later (a join that finds the session gone).
                if (state.captcha.pending)
                  _Captcha(key: ValueKey(state.captcha.attempt), captchaView: widget.captchaView),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _Root extends StatelessWidget {
  const _Root();

  @override
  Widget build(BuildContext context) => switch (AppScope.of(context).startup) {
    StartupState.loading => const SplashLoading(),
    StartupState.chooseLanguage => const LanguageScreen(onboarding: true),
    StartupState.offlineNoData => const _OfflineStart(),
    StartupState.updateRequired => const UpdateRequiredScreen(),
    StartupState.ready => const HomeScreen(),
  };
}

/// The captcha at the bottom of the screen while a sign-in waits for a
/// token: invisible unless Cloudflare asks the person to tick the box.
class _Captcha extends StatelessWidget {
  const _Captcha({super.key, required this.captchaView});

  final CaptchaViewBuilder captchaView;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.read(context);
    return Align(
      alignment: Alignment.bottomCenter,
      child: SafeArea(
        minimum: const EdgeInsets.only(bottom: 32),
        child: Material(
          type: MaterialType.transparency,
          child: captchaView(
            context,
            siteKey: state.captchaSiteKey,
            language: Localizations.localeOf(context).languageCode,
            dark: Theme.of(context).brightness == Brightness.dark,
            onToken: state.captcha.solved,
            onFailed: state.captcha.failed,
          ),
        ),
      ),
    );
  }
}

class _OfflineStart extends StatelessWidget {
  const _OfflineStart();

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.cloud_off, size: 64),
              const SizedBox(height: 16),
              Text(l.startOfflineTitle, style: Theme.of(context).textTheme.titleLarge),
              const SizedBox(height: 8),
              Text(l.startOfflineBody, textAlign: TextAlign.center),
              const SizedBox(height: 24),
              FilledButton(
                onPressed: () => AppScope.read(context).retry(),
                child: Text(l.retry),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// This build cannot sign in any more: Supabase Auth wants a captcha token
/// it cannot get (rider-app#97). Only a newer version helps, so the one
/// thing to do is to update.
class UpdateRequiredScreen extends StatelessWidget {
  const UpdateRequiredScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.system_update, size: 64),
              const SizedBox(height: 16),
              Text(l.updateRequiredTitle, style: Theme.of(context).textTheme.titleLarge, textAlign: TextAlign.center),
              const SizedBox(height: 8),
              Text(l.updateRequiredBody, textAlign: TextAlign.center),
              const SizedBox(height: 24),
              FilledButton(
                key: const Key('update-app'),
                onPressed: () => openStorePage(context),
                child: Text(l.updateRequiredButton),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Shown when the build has no server configured.
class NotConfiguredApp extends StatelessWidget {
  const NotConfiguredApp({super.key});

  @override
  Widget build(BuildContext context) => const MaterialApp(
    home: Scaffold(
      body: Center(
        child: Padding(
          padding: EdgeInsets.all(32),
          child: Text(
            'Buspilot: no server configured.\n'
            'Build with --dart-define-from-file=config/local.json '
            '(see README).',
            textAlign: TextAlign.center,
          ),
        ),
      ),
    ),
  );
}
