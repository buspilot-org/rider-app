import 'package:material_ui/material_ui.dart';

import '../data/pattern_choices.dart';
import 'theme.dart';
import 'widgets.dart';

/// How [choice] differs from others with the same name, in the app's
/// language (「市民病院前 経由」); null when its name is enough.
String? patternDetail(BuildContext context, PatternChoice choice) {
  final l = context.l10n;
  final parts = [
    for (final t in choice.traits)
      switch (t.kind) {
        PatternTraitKind.via => l.patternVia(t.stop),
        PatternTraitKind.notVia => l.patternNotVia(t.stop),
        PatternTraitKind.order => l.patternOrder(t.stop, t.then!),
        PatternTraitKind.times => l.patternTimes(t.stop, t.count),
      },
    if (choice.number case final n?) l.patternNumber(n),
  ];
  return parts.isEmpty ? null : parts.join(l.listSeparator);
}

/// Which way of the route the page shows (rider-app#231): buttons for two
/// or three short names, else the shown one with the others in a list.
class PatternPicker extends StatelessWidget {
  const PatternPicker({super.key, required this.choices, required this.selected, required this.onSelected});

  final List<PatternChoice> choices;
  final PatternChoice selected;
  final ValueChanged<PatternChoice> onSelected;

  /// Whether every name fits its button on one line in [width].
  bool _fitButtons(BuildContext context, double width) {
    if (choices.length > 3 || choices.any((c) => patternDetail(context, c) != null)) return false;
    final style = Theme.of(context).textTheme.labelLarge;
    // Beside the text: the button's padding and the selected one's tick.
    final room = width / choices.length - 56;
    return choices.every((c) {
      final painter = TextPainter(
        text: TextSpan(text: c.name, style: style),
        textDirection: Directionality.of(context),
        textScaler: MediaQuery.textScalerOf(context),
        maxLines: 1,
      )..layout();
      final fits = painter.width <= room;
      painter.dispose();
      return fits;
    });
  }

  Future<void> _pick(BuildContext context) async {
    final picked = await showModalBottomSheet<PatternChoice>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (context) => ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.7),
        child: SafeArea(
          child: ListView(
            key: const Key('patterns-sheet'),
            shrinkWrap: true,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                child: Semantics(
                  header: true,
                  child: Text(context.l10n.patternsTitle, style: Theme.of(context).textTheme.titleMedium),
                ),
              ),
              for (final (i, c) in choices.indexed)
                _PatternRow(key: ValueKey('pattern-$i'), choice: c, selected: identical(c, selected)),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
    if (picked != null && !identical(picked, selected)) onSelected(picked);
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      if (_fitButtons(context, box.maxWidth - 32)) {
        return Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: SegmentedButton<int>(
            segments: [for (final (i, c) in choices.indexed) ButtonSegment(value: i, label: Text(c.name))],
            selected: {choices.indexOf(selected)},
            onSelectionChanged: (s) => onSelected(choices[s.first]),
          ),
        );
      }
      final detail = patternDetail(context, selected);
      return MergeSemantics(
        child: Semantics(
          button: true,
          child: ListTile(
            key: const Key('pattern-shown'),
            leading: const Icon(Icons.alt_route),
            title: Text(selected.name),
            subtitle: Text([?detail, context.l10n.patternsOther(choices.length - 1)].join('\n')),
            trailing: const Icon(Icons.expand_more),
            onTap: () => _pick(context),
          ),
        ),
      );
    },
  );
}

class _PatternRow extends StatelessWidget {
  const _PatternRow({super.key, required this.choice, required this.selected});

  final PatternChoice choice;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final detail = patternDetail(context, choice);
    return MergeSemantics(
      child: Semantics(
        button: true,
        child: ListTile(
          selected: selected,
          selectedTileColor: context.brand.primaryTint.withValues(alpha: 0.8),
          title: Text(choice.name),
          subtitle: detail == null ? null : Text(detail),
          trailing: selected ? const Icon(Icons.check) : null,
          onTap: () => Navigator.of(context).pop(choice),
        ),
      ),
    );
  }
}
