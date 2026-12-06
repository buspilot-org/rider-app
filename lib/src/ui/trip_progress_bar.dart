// The progress bar of a live trip on the stop card (moved out of
// stop_card.dart to keep that file smaller).

import 'package:material_ui/material_ui.dart';

import 'theme.dart';

/// The trip so far: a track in the brand tint, the part driven in `primary`,
/// and the bus as a yamabuki dot (fill only). The status chip carries the
/// status colour, so the bar stays calm.
class TripProgressBar extends StatelessWidget {
  const TripProgressBar({super.key, required this.value});

  final double value;

  static const _dot = 14.0;
  static const _track = 6.0;

  @override
  Widget build(BuildContext context) {
    final b = context.brand;
    // Decorative: the ETA text above says the same for screen readers.
    return ExcludeSemantics(
      child: SizedBox(
        height: _dot,
        child: LayoutBuilder(
          builder: (context, box) {
            final w = box.maxWidth;
            final x = (w - _dot) * value;
            return Stack(
              alignment: Alignment.centerLeft,
              children: [
                Container(
                  height: _track,
                  decoration: BoxDecoration(color: b.primaryTint, borderRadius: BorderRadius.circular(_track / 2)),
                ),
                Container(
                  width: x + _dot / 2,
                  height: _track,
                  decoration: BoxDecoration(color: b.primary, borderRadius: BorderRadius.circular(_track / 2)),
                ),
                Positioned(
                  left: x,
                  child: Container(
                    key: const ValueKey('bus-dot'),
                    width: _dot,
                    height: _dot,
                    decoration: BoxDecoration(
                      color: b.accent,
                      shape: BoxShape.circle,
                      border: Border.all(color: b.surface, width: 2),
                    ),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}
