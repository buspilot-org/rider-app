import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/scheduler.dart' show SchedulerBinding, SchedulerPhase;
import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
import '../push/push_alert.dart';
import 'theme.dart';

/// One cycle of the loop: the arc draws in and the dot settles at its end
/// (the bus arriving), a short hold, then the arc clears from its tail as
/// the dot leaves, and the next bus starts again.
const splashDraw = Duration(milliseconds: 730);
const splashHold = Duration(milliseconds: 550);
const splashClear = Duration(milliseconds: 420);

/// The three together (a constant, so that a hot reload picks it up).
const splashCycle = Duration(milliseconds: 1700);

/// Where in a cycle (0 to 1) the dot has settled: the splash ends there.
double get _settled => splashDraw.inMicroseconds / splashCycle.inMicroseconds;

/// The wait before it starts: the system launch screen (Android 12+) is
/// still fading out when Flutter reports its first frame, and the first
/// frames after start-up are often dropped. Measured on the emulator: with
/// 120 ms, half of the arc drew unseen (rider-app#50). Elsewhere (iOS,
/// Android before 12) the still ring then shows a moment longer: accepted.
const splashStartDelay = Duration(milliseconds: 250);

/// The fade into the app at the end (not after a tap: that ends it at once).
const splashFade = Duration(milliseconds: 150);

/// With reduce motion on, the calm 「読み込み中…」 line shows after this.
const splashLoadingNote = Duration(seconds: 1);

/// Size of the symbol's tile, the same as the native launch screen (96 dp).
const splashSymbolSize = 96.0;

/// Whether to show the splash on this start: only on a plain cold start.
/// Opened from a link or a notification, the app goes straight to the stop.
bool splashOnStart({Uri? initialLink, PushAlert? initialAlert}) => initialLink == null && initialAlert == null;

/// Whether the system asks for no motion: Android's animator scale set to
/// off, or iOS Reduce Motion.
/// Read through MediaQuery, so that switching either while the splash or
/// the loading screen shows reaches didChangeDependencies.
bool reduceMotion(BuildContext context) =>
    MediaQuery.maybeDisableAnimationsOf(context) == true || MediaQuery.maybeReduceMotionOf(context) == true;

/// The loop's position, shared by the splash and the loading screen under
/// it: when a tap ends the splash while the app still loads, the loading
/// screen goes on at the same point instead of jumping.
abstract final class _LoopClock {
  static Duration? _origin;

  /// The splash starts its first cycle now.
  static void restart() => _origin = _now;

  /// Where in the cycle (0 to 1) the loop is now.
  static double get position {
    final now = _now;
    final origin = _origin;
    // Nothing started yet, or an origin from before a restart of the clock
    // (tests): start here.
    if (origin == null || origin > now) {
      _origin = now;
      return 0;
    }
    return ((now - origin).inMicroseconds % splashCycle.inMicroseconds) / splashCycle.inMicroseconds;
  }

  static Duration get _now => SchedulerBinding.instance.currentFrameTimeStamp;
}

/// The cold-start splash over the whole app: the brand symbol and the name
/// on the logo tile colour, where the arc draws in and the yellow dot
/// settles at its end (the bus arriving), again and again until the app has
/// loaded. Then it ends once the dot of the current cycle has settled (at
/// once if it already has), and at once on a tap.
class SplashOverlay extends StatefulWidget {
  const SplashOverlay({super.key, required this.ready, required this.onDone});

  /// The app has loaded (what it shows next is ready).
  final bool ready;

  /// Called once when the splash is over; remove it then.
  final VoidCallback onDone;

  /// Completes once the first frame is on screen (widget tests never
  /// rasterize: they replace it).
  @visibleForTesting
  static Future<void> Function() firstFrameShown = () => WidgetsBinding.instance.waitUntilFirstFrameRasterized;

  @override
  State<SplashOverlay> createState() => _SplashOverlayState();
}

class _SplashOverlayState extends State<SplashOverlay> with SingleTickerProviderStateMixin {
  late final _ticker = createTicker(_tick);
  Timer? _start;
  Timer? _note;
  bool? _still;
  bool _looping = false;
  bool _restart = false;
  double _t = 0;
  bool _showNote = false;
  bool _fading = false;
  bool _done = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_still != null) return;
    final still = reduceMotion(context);
    _still = still;
    if (still) {
      // Nothing to wait for but loading.
      WidgetsBinding.instance.addPostFrameCallback((_) => _maybeEnd());
    }
    // Times count from the first frame on screen, not from the first build:
    // on a slow phone the system launch screen stays up a while longer.
    // (Not for ever, should the engine never report it: a slow first frame
    // on a cheap phone can take over a second, then the start would run
    // under the launch screen and the first cycle would not be seen.)
    SplashOverlay.firstFrameShown().timeout(const Duration(seconds: 2), onTimeout: () {}).then((_) {
      if (!mounted || _done) return;
      if (still) {
        _note = Timer(splashLoadingNote, () {
          if (mounted) setState(() => _showNote = true);
        });
        return;
      }
      _start = Timer(splashStartDelay, () {
        if (!mounted || _done) return;
        _looping = true;
        _restart = true;
        _ticker.start();
      });
    });
  }

  void _tick(Duration _) {
    if (_restart) {
      _restart = false;
      _LoopClock.restart();
    }
    final before = _t;
    setState(() => _t = _LoopClock.position);
    // Ready meanwhile: out once this cycle's dot has settled (or a dropped
    // frame skipped past it into the next cycle).
    if (widget.ready && (_t >= _settled || _t < before)) _end(instant: false);
  }

  @override
  void didUpdateWidget(SplashOverlay old) {
    super.didUpdateWidget(old);
    // Not during this build: ending removes this widget from its parent.
    if (widget.ready != old.ready) WidgetsBinding.instance.addPostFrameCallback((_) => _maybeEnd());
  }

  @override
  void dispose() {
    _start?.cancel();
    _note?.cancel();
    _ticker.dispose();
    super.dispose();
  }

  void _maybeEnd() {
    if (!widget.ready || _done) return;
    // Still: at once. Looping: at once if the dot has settled (the hold or
    // the clearing arc), otherwise _tick ends it when it settles. Before
    // the first cycle: _tick, after the first dot has settled.
    if (_still == true || (_looping && !_restart && _t >= _settled)) _end(instant: false);
  }

  void _end({required bool instant}) {
    if (_done || !mounted) return;
    if (instant || _still == true) {
      _finish();
    } else if (!_fading) {
      setState(() => _fading = true);
    }
  }

  void _finish() {
    if (_done) return;
    _done = true;
    _start?.cancel();
    _note?.cancel();
    _ticker.stop();
    widget.onDone();
  }

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: GestureDetector(
        key: const Key('splash'),
        behavior: HitTestBehavior.opaque,
        // A tap anywhere ends it at once (and goes no further).
        onTapDown: (_) => _end(instant: true),
        // Screen readers: a double tap ends it too.
        excludeFromSemantics: true,
        child: Semantics(
          onTap: () => _end(instant: true),
          child: AnimatedOpacity(
            opacity: _fading ? 0 : 1,
            duration: splashFade,
            onEnd: () {
              if (_fading) _finish();
            },
            child: SplashLayout(symbol: _still == true ? const SplashSymbol() : SplashSymbol.loopAt(_t), note: _showNote),
          ),
        ),
      ),
    );
  }
}

/// The loading screen: the same lockup and loop as the splash (no spinner),
/// so a cold start and a slow load look the same. With reduce motion, the
/// still lockup and, after a second, a calm 「読み込み中…」 line.
class SplashLoading extends StatefulWidget {
  const SplashLoading({super.key});

  @override
  State<SplashLoading> createState() => _SplashLoadingState();
}

class _SplashLoadingState extends State<SplashLoading> with SingleTickerProviderStateMixin {
  late final _ticker = createTicker((_) => setState(() {}));
  Timer? _note;
  bool? _still;
  double _t = 0;
  bool _showNote = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final still = reduceMotion(context);
    if (still == _still) return;
    _still = still;
    // Switched while showing: the line belongs to the still lockup only.
    _note?.cancel();
    _note = null;
    _showNote = false;
    if (still) {
      _ticker.stop();
      _note = Timer(splashLoadingNote, () {
        if (mounted) setState(() => _showNote = true);
      });
    } else if (!_ticker.isActive) {
      _ticker.start();
    }
  }

  @override
  void dispose() {
    _note?.cancel();
    _ticker.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AnnotatedRegion<SystemUiOverlayStyle>(
    value: SystemUiOverlayStyle.light,
    child: SplashLayout(symbol: _still == true ? const SplashSymbol() : SplashSymbol.loopAt(_position()), note: _showNote),
  );

  /// Read while building too, not only on ticks: under the splash the
  /// ticker is muted, and the first frame after the splash has gone must
  /// already show the loop where the splash had it.
  double _position() {
    // Rebuilt in the frame that uncovers it (not only on its next tick).
    TickerMode.valuesOf(context);
    // The frame's time is known only while a frame is being produced.
    if (SchedulerBinding.instance.schedulerPhase != SchedulerPhase.idle) _t = _LoopClock.position;
    return _t;
  }
}

/// The stacked lockup on the logo tile colour: the symbol in the middle of
/// the screen (where the native launch screen has it), the name under it,
/// and the optional loading line under that.
class SplashLayout extends StatelessWidget {
  const SplashLayout({super.key, required this.symbol, this.note = false});

  final Widget symbol;

  /// Show 「読み込み中…」 (reduce motion only: otherwise the loop says it).
  final bool note;

  @override
  // The splash sits above the app's Material: without a text style of its
  // own, its text would get the yellow "no style" underline.
  Widget build(BuildContext context) => DefaultTextStyle(
    style: const TextStyle(fontFamily: brandFontFamily, color: Color(0xFFFFFFFF), decoration: TextDecoration.none),
    child: ColoredBox(
      color: BuspilotColors.brandTile,
      child: LayoutBuilder(
        builder: (context, box) => Stack(
          children: [
            Center(child: symbol),
            Positioned(
              left: 16,
              right: 16,
              top: box.maxHeight / 2 + splashSymbolSize / 2 + SplashWordmark.gap,
              child: Column(
                children: [
                  const SplashWordmark(),
                  const SizedBox(height: 32),
                  AnimatedOpacity(
                    opacity: note ? 1 : 0,
                    duration: const Duration(milliseconds: 400),
                    // Said aloud when it appears.
                    child: Semantics(
                      liveRegion: true,
                      child: Text(
                        AppLocalizations.of(context).loading,
                        key: const Key('splash-loading'),
                        textAlign: TextAlign.center,
                        textScaler: MediaQuery.textScalerOf(context).clamp(maxScaleFactor: 1.6),
                        style: TextStyle(
                          fontFamily: brandFontFamily,
                          fontSize: 15,
                          fontWeight: FontWeight.w500,
                          color: const Color(0xFFFFFFFF).withValues(alpha: 0.85),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

/// "Buspilot" and バスパイロット, stacked, in white: the stacked lockup's
/// text (brand Logo board, scaled from its 88 to our 96 dp symbol). Set in
/// M PLUS Rounded 1c until the outlined lockup SVG exists (brand#8); then
/// only this widget changes. A logo: it does not grow with the text size,
/// and screen readers hear the name once, from the symbol.
class SplashWordmark extends StatelessWidget {
  const SplashWordmark({super.key});

  /// Space between the symbol and the name.
  static const gap = 13.0;

  static const _scale = splashSymbolSize / 88;

  @override
  Widget build(BuildContext context) => const ExcludeSemantics(
    child: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          'Buspilot',
          textScaler: TextScaler.noScaling,
          style: TextStyle(
            fontFamily: brandFontFamily,
            fontSize: 38 * _scale,
            fontWeight: FontWeight.w800,
            height: 1,
            letterSpacing: -0.015 * 38 * _scale,
            color: Color(0xFFFFFFFF),
          ),
        ),
        SizedBox(height: 4 * _scale),
        // Letter spacing also follows the last character: as much on the
        // left keeps the line centred under the symbol.
        Padding(
          padding: EdgeInsets.only(left: 0.16 * 14 * _scale),
          child: Text(
            'バスパイロット',
            locale: Locale('ja'),
            textScaler: TextScaler.noScaling,
            style: TextStyle(
              fontFamily: brandFontFamily,
              fontSize: 14 * _scale,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.16 * 14 * _scale,
              color: Color(0xFFFFFFFF),
            ),
          ),
        ),
      ],
    ),
  );
}

/// The brand symbol for the logo tile colour (brand logo/symbol-outline.svg:
/// the tile with a white outline, as on the native launch screen), drawn at
/// a point of the splash animation.
class SplashSymbol extends StatelessWidget {
  const SplashSymbol({super.key, this.arc = 1, this.tail = 0, this.dotScale = 1, this.size = splashSymbolSize});

  /// The symbol at [t] (0 to 1) of drawing in: the arc draws in over the
  /// first 70 %; the dot pops up at its start and rides its head, then
  /// settles with a small swell.
  factory SplashSymbol.at(double t, {Key? key}) {
    final arc = Curves.easeInOutCubic.transform(const Interval(0, 0.7).transform(t));
    final pop = Curves.easeOut.transform(const Interval(0, 0.15).transform(t));
    final settle = const Interval(0.7, 1).transform(t);
    final swell = 0.18 * math.sin(math.pi * settle);
    return SplashSymbol(key: key, arc: arc, dotScale: pop * (1 + swell));
  }

  /// The symbol at [t] (0 to 1) of a loop cycle ([splashCycle]): drawing
  /// in, the hold, then the arc clears from its tail towards the dot, which
  /// shrinks away as the tail reaches it (the bus has left).
  factory SplashSymbol.loopAt(double t, {Key? key}) {
    final cycle = splashCycle.inMicroseconds;
    final draw = splashDraw.inMicroseconds / cycle;
    final clear = (splashDraw + splashHold).inMicroseconds / cycle;
    if (t < draw) return SplashSymbol.at(t / draw, key: key);
    if (t < clear) return SplashSymbol(key: key);
    final c = (t - clear) / (1 - clear);
    final tail = Curves.easeInOutCubic.transform(c);
    final leave = Curves.easeIn.transform(const Interval(0.55, 1).transform(c));
    return SplashSymbol(key: key, tail: tail, dotScale: 1 - leave);
  }

  /// The share of the arc drawn (0 to 1); the dot sits at its head.
  final double arc;

  /// The share of the arc cleared from its start (0 to 1, at most [arc]).
  final double tail;

  /// The yellow dot's scale (1: its size in the logo).
  final double dotScale;

  final double size;

  @override
  Widget build(BuildContext context) => Semantics(
    image: true,
    label: 'Buspilot',
    child: CustomPaint(
      size: Size.square(size),
      painter: SymbolPainter(arc: arc, tail: tail, dotScale: dotScale),
    ),
  );
}

/// Paints logo/symbol-outline.svg (a 48-unit square); the tile itself in the
/// background colour, so only its outline shows.
class SymbolPainter extends CustomPainter {
  const SymbolPainter({required this.arc, this.tail = 0, required this.dotScale});

  final double arc;
  final double tail;
  final double dotScale;

  static const _centre = Offset(24, 24);
  static const _radius = 15.0;
  static const _stroke = 5.0;

  // The arc path in the SVG: from (9.9, 29.13) clockwise to (31.5, 11.01).
  static final _start = math.atan2(29.13 - 24, 9.9 - 24);
  static final _sweep = math.atan2(11.01 - 24, 31.5 - 24) + 2 * math.pi - _start;

  @override
  void paint(Canvas canvas, Size size) {
    canvas.scale(size.width / 48, size.height / 48);
    const white = Color(0xFFFFFFFF);
    canvas.drawRRect(
      RRect.fromRectAndRadius(const Rect.fromLTWH(1, 1, 46, 46), const Radius.circular(11)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..color = white,
    );
    final ring = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = _stroke;
    // The faint track, the whole ring.
    canvas.drawCircle(_centre, _radius, ring..color = white.withValues(alpha: 0.28));
    final sweep = _sweep * arc;
    final from = _sweep * tail;
    // Not a zero-length arc: its round caps would still draw a white dot.
    if (arc - tail > 0.002) {
      canvas.drawArc(
        Rect.fromCircle(center: _centre, radius: _radius),
        _start + from,
        sweep - from,
        false,
        ring
          ..color = white
          ..strokeCap = StrokeCap.round,
      );
    }
    if (dotScale > 0) {
      final angle = _start + sweep;
      final dot = _centre + Offset(math.cos(angle), math.sin(angle)) * _radius;
      final r = 5.5 * dotScale;
      canvas.drawCircle(dot, r, Paint()..color = BuspilotColors.light.accent);
      canvas.drawCircle(
        dot,
        r,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2 * dotScale
          ..color = BuspilotColors.brandTile,
      );
    }
    canvas.drawCircle(_centre, 5, Paint()..color = white);
  }

  @override
  bool shouldRepaint(SymbolPainter old) => old.arc != arc || old.tail != tail || old.dotScale != dotScale;
}
