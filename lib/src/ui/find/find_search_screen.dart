import 'package:material_ui/material_ui.dart';

import '../../area/area_places.dart';
import '../../area/area_search.dart';
import '../../state/app_state.dart';
import '../page_width.dart';
import '../widgets.dart';
import 'area_choice.dart';
import 'find_widgets.dart';
import 'open_data_info.dart';
import 'ride_results_screen.dart';
import 'stop_departures_screen.dart';

/// Stop search on the phone. Three uses:
/// - neither [from] nor [to]: choose where to go, then where to get on;
/// - [to] set: choose where to get on;
/// - [from] set (from a stop's timetable): choose where to go.
class FindSearchScreen extends StatefulWidget {
  const FindSearchScreen({super.key, this.from, this.to});

  final StopGroup? from;
  final StopGroup? to;

  @override
  State<FindSearchScreen> createState() => _FindSearchScreenState();
}

class _FindSearchScreenState extends State<FindSearchScreen> {
  final _controller = TextEditingController();

  /// The stop chosen before, as it is in the timetables on the phone now: they
  /// may have changed since (an update, or the signed-in file came, #199).
  StopGroup? get _fixed {
    final chosen = widget.from ?? widget.to;
    if (chosen == null) return null;
    final areas = AppScope.read(context).areas.areas;
    if (areas.any((a) => identical(a, chosen.area))) return chosen;
    return placeOfStopId([for (final a in areas) if (a.id == chosen.area.id) a], chosen.first.id) ?? chosen;
  }

  // The last search: the screen also redraws when areas sync in the
  // background, and the same query on the same index gives the same list.
  StopIndex? _searchedIndex;
  String? _searchedQuery;
  List<StopGroup> _found = const [];

  List<StopGroup> _search(StopIndex index, String query) {
    if (!identical(index, _searchedIndex) || query != _searchedQuery) {
      _searchedIndex = index;
      _searchedQuery = query;
      _found = index.search(query);
    }
    return _found;
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _pick(StopGroup g) {
    final nav = Navigator.of(context);
    final fixed = _fixed;
    if (widget.from != null) {
      nav.pushReplacement(
        MaterialPageRoute(
          builder: (_) => RideResultsScreen(from: fixed!, to: g),
        ),
      );
    } else if (widget.to != null) {
      nav.pushReplacement(
        MaterialPageRoute(
          builder: (_) => RideResultsScreen(from: g, to: fixed!),
        ),
      );
    } else {
      nav.push(MaterialPageRoute(builder: (_) => FindSearchScreen(to: g)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final lang = context.lang;
    final areas = AppScope.of(context).areas;
    final query = _controller.text;
    final fixed = _fixed;
    final results = [
      for (final g in _search(areas.index, query))
        // Planning stays within one area file; never the fixed stop itself.
        if (fixed == null || (g.area.id == fixed.area.id && g.area.version == fixed.area.version && g.key != fixed.key))
          g,
    ];
    final theme = Theme.of(context);
    final small = theme.textTheme.bodySmall;
    final intro = switch ((widget.from, widget.to)) {
      (final f?, _) => l.findFromIntro(f.name.resolve(lang)),
      (_, final t?) => l.findStartIntro(t.name.resolve(lang)),
      _ => null,
    };
    return Scaffold(
      appBar: AppBar(title: Text(widget.to != null ? l.findStartTitle : l.findDestinationTitle)),
      body: PageListView(
        children: [
          if (intro != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: Text(intro, style: theme.textTheme.bodyLarge),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: TextField(
              key: const ValueKey('find-query'),
              controller: _controller,
              autofocus: true,
              textInputAction: TextInputAction.search,
              decoration: InputDecoration(
                prefixIcon: const Icon(Icons.search),
                hintText: l.findHint,
                border: const OutlineInputBorder(),
                suffixIcon: query.isEmpty
                    ? null
                    : IconButton(
                        tooltip: MaterialLocalizations.of(context).deleteButtonTooltip,
                        icon: const Icon(Icons.clear),
                        onPressed: () => setState(_controller.clear),
                      ),
              ),
              onChanged: (_) => setState(() {}),
            ),
          ),
          if (query.trim().isEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
              child: Text(l.findPrivacy, style: small),
            )
          else if (results.isEmpty)
            Padding(padding: const EdgeInsets.all(16), child: Text(l.findNoMatch(query.trim())))
          else
            for (final g in results)
              ListTile(
                key: ValueKey('stop-${g.key}'),
                leading: const Icon(Icons.signpost_outlined),
                title: StopNameText(g.name, style: theme.textTheme.titleMedium),
                subtitle: Text(
                  [
                    for (final op in g.operators) op.name.resolve(lang),
                    g.area.name.resolve(lang),
                    if (g.poles > 1) l.findPoles(g.poles),
                  ].join(' · '),
                ),
                trailing: IconButton(
                  tooltip: l.findTimetableButton,
                  icon: const Icon(Icons.schedule),
                  onPressed: () =>
                      Navigator.of(context).push(MaterialPageRoute(builder: (_) => StopDeparturesScreen(stop: g))),
                ),
                onTap: () => _pick(g),
              ),
          // Where the stops listed come from (rider-app#134).
          if (results.isNotEmpty)
            OpenDataInfo(entries: [for (final g in results) ...openDataEntries(g.area, g.operators)]),
          // From one stop to another stays within one area file: no other
          // prefecture would add anything there.
          if (fixed == null)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4),
                child: TextButton.icon(
                  key: const ValueKey('find-more-areas'),
                  icon: const Icon(Icons.map_outlined),
                  label: Text(l.areaMore),
                  onPressed: () =>
                      Navigator.of(context).push(MaterialPageRoute(builder: (_) => const AreaPickScreen())),
                ),
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
            child: Text(l.findInvitedNote, style: small),
          ),
        ],
      ),
    );
  }
}
