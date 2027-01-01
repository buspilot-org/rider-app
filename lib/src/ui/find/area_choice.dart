import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../area/area_service.dart';
import '../../state/app_state.dart';
import '../page_width.dart';
import '../widgets.dart';

/// Opens [screen] (bus search, stops near you), after the timetables of the
/// rider's prefecture are on the phone (rider-app#144).
Future<void> openWithArea(BuildContext context, WidgetBuilder screen) => Navigator.of(context).push(
  MaterialPageRoute(
    builder: AppScope.read(context).areas.needsChoice ? (_) => AreaSetupScreen(next: screen) : screen,
  ),
);

/// "0.3 MB" (at least 0.1).
String areaSize(BuildContext context, int bytes) {
  final mb = (bytes / 1e6 * 10).ceil() / 10;
  return context.l10n.areaSize(mb.toStringAsFixed(1));
}

/// The first time a rider looks for a bus: the app asks for the position
/// and downloads the timetables of the prefecture they are in, then opens
/// [next]. Without a position, or with nothing near it, the rider picks
/// from the list. The position is used on the phone only.
class AreaSetupScreen extends StatefulWidget {
  const AreaSetupScreen({super.key, required this.next});

  final WidgetBuilder next;

  @override
  State<AreaSetupScreen> createState() => _AreaSetupScreenState();
}

class _AreaSetupScreenState extends State<AreaSetupScreen> {
  bool _locating = false;

  /// The rider picks from the list; [_note] says why, if not by choice.
  bool _picking = false;
  String? _note;
  bool _left = false;
  bool _retrying = false;

  @override
  void initState() {
    super.initState();
    final state = AppScope.read(context);
    final known = {for (final a in state.areas.catalogue?.areas ?? const <AreaInfo>[]) a.id};
    // Chosen before, but the download did not finish: that one first.
    if (state.areas.chosen.any(known.contains)) {
      // After this build: the sync tells its listeners at once.
      _retrying = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        unawaited(state.areas.sync(force: true));
        if (mounted) setState(() => _retrying = false);
      });
    } else if (state.position.available) {
      unawaited(_locate());
    } else {
      _picking = true;
    }
  }

  Future<void> _locate() async {
    _locating = true;
    final state = AppScope.read(context);
    final at = await state.position.current();
    // Left, or picked from the list meanwhile.
    if (!mounted || !_locating) return;
    final near = at == null ? const <AreaInfo>[] : await state.areas.chooseNear(at, again: true);
    if (!mounted || !_locating) return;
    setState(() {
      _locating = false;
      if (near.isEmpty) {
        _picking = true;
        _note = at == null ? context.l10n.areaNoPosition : context.l10n.areaNoneNear;
      }
    });
  }

  void _pick() => setState(() {
    _locating = false;
    _picking = true;
  });

  /// Only while this screen is in front: not when the rider went back, nor
  /// over an alert they opened meanwhile (it goes on when they return).
  void _continue() {
    if (_left || !mounted || !(ModalRoute.of(context)?.isCurrent ?? false)) return;
    _left = true;
    // What is here for a followed stop is searched too.
    final areas = AppScope.read(context).areas;
    if (areas.needsChoice) unawaited(areas.choose([for (final a in areas.areas) a.id]));
    unawaited(Navigator.of(context).pushReplacement(MaterialPageRoute(builder: widget.next)));
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final areas = AppScope.of(context).areas;
    final theme = Theme.of(context);
    if (_picking) {
      return Scaffold(
        appBar: AppBar(title: Text(l.areaPickTitle)),
        body: AreaList(note: _note),
        bottomNavigationBar: SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12) +
                EdgeInsets.symmetric(horizontal: pageMargin(MediaQuery.sizeOf(context).width)),
            child: FilledButton(
              key: const ValueKey('area-continue'),
              onPressed: areas.areas.isEmpty ? null : _continue,
              child: Text(l.areaContinue),
            ),
          ),
        ),
      );
    }
    final missing = [
      for (final a in areas.catalogue?.areas ?? const <AreaInfo>[])
        if (areas.chosen.contains(a.id) && !areas.isHere(a.id)) a,
    ];
    final failed = !_locating && !_retrying && !areas.syncing && areas.checkFailed && missing.isNotEmpty;
    // A busy server: the app asks again by itself.
    final busy = !failed && !_locating && !_retrying && !areas.syncing && areas.waiting && missing.isNotEmpty;
    // All here, or at least one and the rest failed: the search works.
    if (!_locating &&
        !areas.needsChoice &&
        (missing.isEmpty || failed || busy) &&
        (ModalRoute.of(context)?.isCurrent ?? false)) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _continue());
    }
    return Scaffold(
      appBar: AppBar(title: Text(l.areaSetupTitle)),
      body: PageListView(
        padding: const EdgeInsets.fromLTRB(16, 24, 16, 24),
        children: [
          if (failed)
            Text(l.areaFailed, key: const ValueKey('area-failed'), style: theme.textTheme.bodyLarge)
          else if (busy)
            Text(l.areaBusy, key: const ValueKey('area-busy'), style: theme.textTheme.bodyLarge)
          else ...[
            const LinearProgressIndicator(),
            const SizedBox(height: 16),
            Text(
              _locating || missing.isEmpty
                  ? l.areaLocating
                  : l.areaLoading(
                      missing.map((a) => a.name.resolve(context.lang)).join(l.listSeparator),
                      areaSize(context, missing.fold(0, (sum, a) => sum + (a.bytes ?? 0))),
                    ),
              style: theme.textTheme.titleMedium,
            ),
          ],
          const SizedBox(height: 12),
          Text(l.areaSetupNote, style: theme.textTheme.bodyMedium),
          const SizedBox(height: 16),
          if (failed)
            FilledButton(
              key: const ValueKey('area-retry'),
              onPressed: () => unawaited(areas.sync(force: true)),
              child: Text(l.retry),
            ),
          TextButton(key: const ValueKey('area-pick'), onPressed: _pick, child: Text(l.areaPickMyself)),
        ],
      ),
    );
  }
}

/// The list on its own, from search and from "timetable data".
class AreaPickScreen extends StatelessWidget {
  const AreaPickScreen({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(context.l10n.areaPickTitle)),
    body: const AreaList(),
  );
}

/// Every prefecture with timetables: ticked ones are kept on the phone. The
/// size stands next to each, for riders on mobile data.
class AreaList extends StatelessWidget {
  const AreaList({super.key, this.note});

  final String? note;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final areas = AppScope.of(context).areas;
    final theme = Theme.of(context);
    return PageListView(
      children: [
        Padding(padding: const EdgeInsets.fromLTRB(16, 12, 16, 8), child: Text(note ?? l.areaPickIntro)),
        for (final a in areas.catalogue?.areas ?? const <AreaInfo>[])
          _tile(context, areas, a, followed: areas.isFollowed(a)),
        if (areas.checkFailed && !areas.syncing)
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(l.areaFailed, style: TextStyle(color: theme.colorScheme.error)),
                TextButton(
                  key: const ValueKey('area-list-retry'),
                  onPressed: () => unawaited(areas.sync(force: true)),
                  child: Text(l.retry),
                ),
              ],
            ),
          )
        // Ticked, not here, and the server is busy: it comes by itself.
        else if (areas.waiting && !areas.syncing && areas.chosen.any((id) => !areas.isHere(id)))
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text(l.areaBusy, key: const ValueKey('area-list-busy')),
          ),
      ],
    );
  }

  Widget _tile(BuildContext context, Areas areas, AreaInfo a, {required bool followed}) {
    final l = context.l10n;
    final chosen = areas.chosen.contains(a.id);
    final here = areas.isHere(a.id);
    return CheckboxListTile(
      key: ValueKey('area-${a.id}'),
      value: chosen || followed,
      title: Text(a.name.resolve(context.lang)),
      subtitle: Text(
        [
          if (a.bytes case final bytes?) areaSize(context, bytes),
          // Kept for its alerts whatever is ticked.
          if (followed) l.areaFollowed else if (here) l.areaOnPhone,
        ].join(' · '),
      ),
      secondary: (chosen || followed) && !here && areas.syncing
          ? const SizedBox.square(dimension: 20, child: CircularProgressIndicator(strokeWidth: 2))
          : null,
      onChanged: followed && !chosen
          ? null
          : (on) => unawaited(on ?? false ? areas.choose([a.id]) : areas.unchoose(a.id)),
    );
  }
}
