import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/services.dart' show SystemUiOverlayStyle;
import 'package:material_ui/material_ui.dart';

import '../push/push_alert.dart';
import 'brand/buspilot_tokens.dart';

/// How long the symbol animation runs. The start delay, the animation and
/// the fade fit in splashMax with a few frames to spare (980 + 150 ms, the
/// cap starts the fade at 1050 ms), so the dot normally settles before the
/// fade; after a long stall the cap wins and the symbol may still be moving
/// as it fades out.
const splashAnimation = Duration(milliseconds: 730);

/// The wait before it starts: the system launch screen (Android 12+) is
/// still fading out when Flutter reports its first frame, and the first
/// frames after start-up are often dropped. Measured on the emulator: with
/// 120 ms, half of the arc drew unseen (rider-app#50). Elsewhere (iOS,
/// Android before 12) the still ring then shows a moment longer: accepted.
const splashStartDelay = Duration(milliseconds: 250);

/// The splash never stays longer than this after its first frame on screen
/// (fade included), even if loading takes longer (then the loading screen, the same still symbol, shows underneath).
const splashMax = Duration(milliseconds: 1200);

/// The fade into the app at the end (not after a tap: that ends it at once).
const splashFade = Duration(milliseconds: 150);

/// Size of the symbol's tile, the same as the native launch screen (96 dp).
const splashSymbolSize = 96.0;

/// Whether to show the splash on this start: only on a plain cold start.
/// Opened from a link or a notification, the app goes straight to the stop.
bool splashOnStart({Uri? initialLink, PushAlert? initialAlert}) => initialLink == null && initialAlert == null;

/// Whether the system asks for no motion: Android's animator scale set to
/// off, or iOS Reduce Motion.
bool reduceMotion(BuildContext context) =>
    MediaQuery.maybeDisableAnimationsOf(context) == true || View.of(context).platformDispatcher.accessibilityFeatures.reduceMotion;

/// The cold-start splash over the whole app: the brand symbol on the logo
/// tile colour, where the arc draws in and the yellow dot settles at its
/// end (the bus arriving). Ends when the animation is done and the app has
/// loaded, after [splashMax] at the latest, and at once on a tap.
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
  late final _controller = AnimationController(vsync: this, duration: splashAnimation);
  Timer? _cap;
  Timer? _start;
  bool? _still;
  bool _animationDone = false;
  bool _fading = false;
  bool _done = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_still != null) return;
    final still = reduceMotion(context);
    _still = still;
    if (still) {
      _controller.value = 1;
      _animationDone = true;
      // Nothing to wait for but loading.
      WidgetsBinding.instance.addPostFrameCallback((_) => _maybeEnd());
    }
    // Times count from the first frame on screen, not from the first build:
    // on a slow phone the system launch screen stays up a while longer.
    // (Not for ever, should the engine never report it: a slow first frame
    // on a cheap phone can take over a second, then the timers would run
    // under the launch screen and the animation would not be seen. The
    // timeout can only end the splash earlier, never hold it longer.)
    SplashOverlay.firstFrameShown().timeout(const Duration(seconds: 2), onTimeout: () {}).then((_) {
      if (!mounted || _done) return;
      // The fade counts: gone after splashMax.
      _cap = Timer(splashMax - splashFade, () => _end(instant: false));
      if (still) return;
      _start = Timer(splashStartDelay, () {
        _controller.forward().whenCompleteOrCancel(() {
          _animationDone = true;
          _maybeEnd();
        });
      });
    });
  }

  @override
  void didUpdateWidget(SplashOverlay old) {
    super.didUpdateWidget(old);
    // Not during this build: ending removes this widget from its parent.
    if (widget.ready != old.ready) WidgetsBinding.instance.addPostFrameCallback((_) => _maybeEnd());
  }

  @override
  void dispose() {
    _cap?.cancel();
    _start?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _maybeEnd() {
    if (_animationDone && widget.ready) _end(instant: false);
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
    _cap?.cancel();
    _start?.cancel();
    _controller.stop();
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
            child: ColoredBox(
              color: BuspilotColors.brandTile,
              child: Center(
                child: AnimatedBuilder(animation: _controller, builder: (context, _) => SplashSymbol.at(_controller.value)),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The brand symbol for the logo tile colour (brand logo/symbol-outline.svg:
/// the tile with a white outline, as on the native launch screen), drawn at
/// a point of the splash animation.
class SplashSymbol extends StatelessWidget {
  const SplashSymbol({super.key, this.arc = 1, this.dotScale = 1, this.size = splashSymbolSize});

  /// The symbol at [t] (0 to 1) of the splash animation.
  factory SplashSymbol.at(double t, {Key? key}) {
    // The arc draws in over the first 70 %; the dot pops up at its start
    // and rides its head, then settles with a small swell.
    final arc = Curves.easeInOutCubic.transform(const Interval(0, 0.7).transform(t));
    final pop = Curves.easeOut.transform(const Interval(0, 0.15).transform(t));
    final settle = const Interval(0.7, 1).transform(t);
    final swell = 0.18 * math.sin(math.pi * settle);
    return SplashSymbol(key: key, arc: arc, dotScale: pop * (1 + swell));
  }

  /// The share of the arc drawn (0 to 1); the dot sits at its head.
  final double arc;

  /// The yellow dot's scale (1: its size in the logo).
  final double dotScale;

  final double size;

  @override
  Widget build(BuildContext context) => Semantics(
    image: true,
    label: 'Buspilot',
    child: CustomPaint(
      size: Size.square(size),
      painter: SymbolPainter(arc: arc, dotScale: dotScale),
    ),
  );
}

/// Paints logo/symbol-outline.svg (a 48-unit square); the tile itself in the
/// background colour, so only its outline shows.
class SymbolPainter extends CustomPainter {
  const SymbolPainter({required this.arc, required this.dotScale});

  final double arc;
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
    if (arc > 0) {
      canvas.drawArc(
        Rect.fromCircle(center: _centre, radius: _radius),
        _start,
        sweep,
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
  bool shouldRepaint(SymbolPainter old) => old.arc != arc || old.dotScale != dotScale;
}
