import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/services.dart' show rootBundle;
import 'package:material_ui/material_ui.dart';

import 'theme.dart';

/// Pixel ratio of the painted marker images (the 3.0x marker assets).
const busMarkerPixelRatio = 3.0;

/// The bus marker with its labels, drawn in code because they contain text
/// (brand README, "Open items"):
///
/// - [eta]: the yamabuki label on the left, "あと5分" (brand App board and
///   Colour board "On the map"): accent fill, onAccent text.
/// - [delay]: the badge at the top right, "+5分" (brand Icons board,
///   "Delayed · badge"): delayed fill, onStatus text, white border like the
///   marker's.
///
/// [markerAsset] is one of the marker PNGs (its 3.0x variant is used). The
/// image is symmetric around the bus, so the symbol's anchor (the centre)
/// stays on the bus position. [colors] is the palette of the map (light or
/// dark), not necessarily of the app.
Future<Uint8List> paintBusMarker({
  required String markerAsset,
  required BuspilotColors colors,
  String? eta,
  String? delay,
}) async {
  final marker = await _loadImage(_variant3x(markerAsset));
  try {
    return await _paint(marker, colors: colors, eta: eta, delay: delay);
  } finally {
    marker.dispose();
  }
}

/// 'assets/markers/bus-marker.png' -> 'assets/markers/3.0x/bus-marker.png'.
String _variant3x(String asset) {
  final slash = asset.lastIndexOf('/');
  return '${asset.substring(0, slash)}/3.0x${asset.substring(slash)}';
}

Future<ui.Image> _loadImage(String asset) async {
  final data = await rootBundle.load(asset);
  final codec = await ui.instantiateImageCodec(data.buffer.asUint8List());
  try {
    return (await codec.getNextFrame()).image;
  } finally {
    codec.dispose();
  }
}

/// White border around the badge, as the 3 px border of the bus tile.
const _badgeBorder = 2.0;

TextPainter _text(String text, double size, Color color) => TextPainter(
  text: TextSpan(
    text: text,
    style: TextStyle(
      fontFamily: brandFontFamily,
      fontFamilyFallback: const ['Hiragino Maru Gothic ProN', 'BIZ UDPGothic', 'sans-serif'],
      fontSize: size,
      fontWeight: FontWeight.w700,
      height: 1.4,
      color: color,
    ),
  ),
  textDirection: TextDirection.ltr,
  maxLines: 1,
)..layout();

Future<Uint8List> _paint(ui.Image marker, {required BuspilotColors colors, String? eta, String? delay}) async {
  // Everything in dp around the bus centre (0, 0).
  final markerSize = marker.width / busMarkerPixelRatio;
  final half = markerSize / 2;
  // The tile without the halo or border: 40 dp (brand README, Map markers).
  const tileHalf = 20.0;
  final markerRect = Rect.fromCenter(center: Offset.zero, width: markerSize, height: markerSize);
  var bounds = markerRect;

  // ETA label: label style (14, bold), tucked under the tile's left edge.
  final etaText = eta == null ? null : _text(eta, 14, colors.onAccent);
  Rect? etaRect;
  if (etaText != null) {
    final w = etaText.width + 2 * 8;
    final h = etaText.height + 2 * 2;
    final right = -tileHalf + 6;
    etaRect = Rect.fromLTWH(right - w, -h / 2, w, h);
    bounds = bounds.expandToInclude(etaRect);
  }

  // Delayed badge: caption size (12, the minimum), bold, on the top-right
  // corner of the tile.
  final delayText = delay == null ? null : _text(delay, 12, colors.onStatus);
  Rect? delayRect;
  if (delayText != null) {
    final w = delayText.width + 2 * 6 + 2 * _badgeBorder;
    final h = delayText.height + 2 * _badgeBorder;
    delayRect = Rect.fromLTWH(tileHalf - 12, -tileHalf - h / 2 + 2, w, h);
    bounds = bounds.expandToInclude(delayRect);
  }

  // Symmetric around the bus, so the image centre is the bus.
  final hx = math.max(half, math.max(-bounds.left, bounds.right)).ceilToDouble();
  final hy = math.max(half, math.max(-bounds.top, bounds.bottom)).ceilToDouble();

  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder)
    ..scale(busMarkerPixelRatio)
    ..translate(hx, hy);

  if (etaRect != null && etaText != null) {
    final pill = RRect.fromRectAndRadius(etaRect, Radius.circular(etaRect.height / 2));
    canvas.drawRRect(pill, Paint()..color = colors.accent);
    etaText.paint(canvas, Offset(etaRect.left + 8, etaRect.top + 2));
  }

  canvas.drawImageRect(
    marker,
    Rect.fromLTWH(0, 0, marker.width.toDouble(), marker.height.toDouble()),
    markerRect,
    Paint()..filterQuality = FilterQuality.high,
  );

  if (delayRect != null && delayText != null) {
    final outer = RRect.fromRectAndRadius(delayRect, Radius.circular(delayRect.height / 2));
    canvas.drawRRect(outer, Paint()..color = const Color(0xFFFFFFFF));
    canvas.drawRRect(outer.deflate(_badgeBorder), Paint()..color = colors.delayed);
    delayText.paint(canvas, Offset(delayRect.left + _badgeBorder + 6, delayRect.top + _badgeBorder));
  }

  etaText?.dispose();
  delayText?.dispose();
  final picture = recorder.endRecording();
  final image = await picture.toImage((2 * hx * busMarkerPixelRatio).round(), (2 * hy * busMarkerPixelRatio).round());
  picture.dispose();
  try {
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    return bytes!.buffer.asUint8List();
  } finally {
    image.dispose();
  }
}

/// Where the label of a first or last stop goes, relative to the marker.
enum LabelSide { below, above, left, right }

/// A first or last stop marker ([markerAsset], one of the start, destination
/// or loop PNGs) with its label on [side] (「始発」/「終点」), drawn in code
/// because it contains text (brand README, "First and last stop": labels
/// next to the marker, never inside it). Text in the map's text colour with
/// a halo in [casing] (white on light maps, the background on dark ones), as
/// the casing of the markers. The image fits tightly around marker and label
/// (no empty half that would push chevrons and basemap labels away);
/// [offset] in dp moves the image so the marker's centre stays on the stop
/// (the symbol's `icon-offset`).
Future<({Uint8List png, Offset offset})> paintTerminalMarker({
  required String markerAsset,
  required String label,
  required BuspilotColors colors,
  required Color casing,
  LabelSide side = LabelSide.below,
}) async {
  final marker = await _loadImage(_variant3x(markerAsset));
  try {
    final w = marker.width / busMarkerPixelRatio;
    final h = marker.height / busMarkerPixelRatio;
    final fill = _text(label, 13, colors.text);
    final halo = TextPainter(
      text: TextSpan(
        text: label,
        style: (fill.text! as TextSpan).style!.copyWith(
          color: null,
          foreground: Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 3
            ..strokeJoin = StrokeJoin.round
            ..color = casing,
        ),
      ),
      textDirection: TextDirection.ltr,
      maxLines: 1,
    )..layout();
    const gap = 1.0;
    final tw = fill.width, th = fill.height;
    final at = switch (side) {
      LabelSide.below => Offset(-tw / 2, h / 2 + gap),
      LabelSide.above => Offset(-tw / 2, -h / 2 - gap - th),
      LabelSide.right => Offset(w / 2 + gap + 2, -th / 2),
      LabelSide.left => Offset(-w / 2 - gap - 2 - tw, -th / 2),
    };
    // Room for the halo around the text.
    final box = Rect.fromLTWH(at.dx, at.dy, tw, th).inflate(2);
    final bounds = Rect.fromCenter(center: Offset.zero, width: w, height: h).expandToInclude(box);
    final left = bounds.left.floorToDouble(), top = bounds.top.floorToDouble();
    final width = bounds.right.ceilToDouble() - left, height = bounds.bottom.ceilToDouble() - top;

    final recorder = ui.PictureRecorder();
    final canvas = Canvas(recorder)
      ..scale(busMarkerPixelRatio)
      ..translate(-left, -top);
    canvas.drawImageRect(
      marker,
      Rect.fromLTWH(0, 0, marker.width.toDouble(), marker.height.toDouble()),
      Rect.fromCenter(center: Offset.zero, width: w, height: h),
      Paint()..filterQuality = FilterQuality.high,
    );
    halo.paint(canvas, at);
    fill.paint(canvas, at);
    fill.dispose();
    halo.dispose();

    final picture = recorder.endRecording();
    final image = await picture.toImage((width * busMarkerPixelRatio).round(), (height * busMarkerPixelRatio).round());
    picture.dispose();
    try {
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      return (png: bytes!.buffer.asUint8List(), offset: Offset(width / 2 + left, height / 2 + top));
    } finally {
      image.dispose();
    }
  } finally {
    marker.dispose();
  }
}

/// The direction chevron (brand `markers/route-arrow.svg`, 6 × 6 dp,
/// pointing along +x) in [color], at [busMarkerPixelRatio]. Painted in code,
/// so each colour gets a sharp image (an SDF made from the PNG would come out
/// thin at this size).
Future<Uint8List> paintChevron(Color color) async {
  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder)..scale(busMarkerPixelRatio);
  canvas.drawPath(
    Path()
      ..moveTo(1.75, 1.25)
      ..lineTo(4.25, 3)
      ..lineTo(1.75, 4.75),
    Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.4
      ..strokeCap = StrokeCap.round
      ..strokeJoin = StrokeJoin.round,
  );
  final picture = recorder.endRecording();
  final size = (6 * busMarkerPixelRatio).round();
  final image = await picture.toImage(size, size);
  picture.dispose();
  try {
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    return bytes!.buffer.asUint8List();
  } finally {
    image.dispose();
  }
}

/// The bus of a timetable-only trip where it should be by the timetable
/// (rider-app#80): the size of the live bus tile, but hollow and
/// semi-transparent (an outline in the brand colour, a yamabuki ring in the middle),
/// so it never looks like a live position. No ETA label, no badge. With
/// [label] (「時刻表での位置（目安）」) under it, in the text colour with a
/// halo in [casing]. Symmetric around the bus, as [paintBusMarker].
Future<Uint8List> paintEstimatedBusMarker({
  required BuspilotColors colors,
  required Color casing,
  String? label,
}) async {
  const tileHalf = 18.0;
  final fill = label == null ? null : _text(label, 12, colors.text);
  final halo = label == null
      ? null
      : (TextPainter(
          text: TextSpan(
            text: label,
            style: (fill!.text! as TextSpan).style!.copyWith(
              color: null,
              foreground: Paint()
                ..style = PaintingStyle.stroke
                ..strokeWidth = 3
                ..strokeJoin = StrokeJoin.round
                ..color = casing,
            ),
          ),
          textDirection: TextDirection.ltr,
          maxLines: 1,
        )..layout());
  const gap = 4.0;
  final hx = math.max(tileHalf + 2, (fill?.width ?? 0) / 2 + 3).ceilToDouble();
  final hy = (tileHalf + 2 + (fill == null ? 0 : gap + fill.height + 2)).ceilToDouble();

  final recorder = ui.PictureRecorder();
  final canvas = Canvas(recorder)
    ..scale(busMarkerPixelRatio)
    ..translate(hx, hy);
  final tile = RRect.fromRectAndRadius(
    Rect.fromCenter(center: Offset.zero, width: 2 * tileHalf, height: 2 * tileHalf),
    const Radius.circular(10),
  );
  canvas.drawRRect(tile, Paint()..color = casing.withValues(alpha: 0.7));
  canvas.drawRRect(
    tile,
    Paint()
      ..color = colors.primary.withValues(alpha: 0.85)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3,
  );
  // The ring in yamabuki, as the hollow bus in the stop list.
  canvas.drawCircle(
    Offset.zero,
    7,
    Paint()
      ..color = colors.accent
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3,
  );
  if (fill != null && halo != null) {
    final at = Offset(-fill.width / 2, tileHalf + gap);
    halo.paint(canvas, at);
    fill.paint(canvas, at);
  }
  fill?.dispose();
  halo?.dispose();
  final picture = recorder.endRecording();
  final image = await picture.toImage((2 * hx * busMarkerPixelRatio).round(), (2 * hy * busMarkerPixelRatio).round());
  picture.dispose();
  try {
    final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
    return bytes!.buffer.asUint8List();
  } finally {
    image.dispose();
  }
}
