import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:timezone/timezone.dart' as tz;

import '../../area/area_data.dart';
import '../../area/area_service.dart';
import '../../state/app_state.dart';
import '../page_width.dart';
import '../widgets.dart';
import 'area_choice.dart';
import 'find_widgets.dart';

/// The areas on the phone (which ones: [AreaPickScreen]) with their operators: publisher, feed, licence
/// (linked), "as of" date and the dates the timetables cover. Built from
/// the catalogue alone.
class AreaDataScreen extends StatelessWidget {
  const AreaDataScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final lang = context.lang;
    final areas = AppScope.of(context).areas;
    final catalogue = areas.catalogue;
    final theme = Theme.of(context);
    final small = theme.textTheme.bodySmall;
    final checked = areas.checkedAt;
    // Every source of what is on the phone (an operator's own, server#213).
    final processedBy = catalogue?.credit.processedBy.resolve(lang) ?? '';
    final sources = <String, DataSource>{};
    for (final a in catalogue?.areas ?? const <AreaInfo>[]) {
      for (final (:op, :credit) in areas.operatorsOnPhone(a.id)) {
        if (op.isOffice) continue;
        final source =
            op.attribution.provider ?? DataSource(name: credit.providerName, url: credit.providerUrl);
        sources[source.name.resolve(lang)] ??= source;
      }
    }
    return Scaffold(
      appBar: AppBar(title: Text(l.dataTitle)),
      body: PageListView(
        children: [
          Padding(padding: const EdgeInsets.fromLTRB(16, 16, 16, 8), child: Text(l.dataIntro)),
          ListTile(
            key: const ValueKey('data-areas'),
            leading: const Icon(Icons.map_outlined),
            title: Text(l.areaPickTitle),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const AreaPickScreen())),
          ),
          if (catalogue == null || !catalogue.areas.any((a) => areas.area(a.id) != null))
            Padding(padding: const EdgeInsets.all(16), child: Text(l.dataNone))
          else
            for (final a in catalogue.areas.where((a) => areas.area(a.id) != null)) ...[
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                child: Text(
                  a.name.resolve(lang),
                  style: theme.textTheme.titleMedium?.copyWith(color: theme.colorScheme.primary),
                ),
              ),
              if (a.validFrom != null && a.validTo != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 2, 16, 4),
                  child: Text(l.dataValid(plainDate(a.validFrom!, lang), plainDate(a.validTo!, lang)), style: small),
                ),
              for (final (:op, credit: _) in areas.operatorsOnPhone(a.id))
                if (op.isOffice)
                  // Its own timetable: no source or licence to name.
                  ListTile(
                    key: ValueKey('data-op-${op.id}'),
                    title: Text(op.name.resolve(lang)),
                    subtitle: Text(l.dataOffice),
                  )
                else
                  _OperatorTile(
                    key: ValueKey('data-op-${op.id}'),
                    name: op.name.resolve(lang),
                    attribution: op.attribution,
                    // The time zone is in the area file; Japan until it is loaded.
                    location:
                        [
                          for (final o in areas.area(a.id)?.operators ?? const <AreaOperator>[])
                            if (o.rowId == op.id || o.id == op.feedKey) o.location,
                        ].firstOrNull ??
                        tz.getLocation('Asia/Tokyo'),
                  ),
            ],
          for (final source in sources.values)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
              child: InkWell(
                onTap: source.url == null ? null : () => openWebLink(source.url!),
                child: Text(l.attributionSource(source.name.resolve(lang), processedBy), style: small),
              ),
            ),
          if (checked != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
              child: Text(l.dataChecked(formatLocalTime(checked)), style: small),
            ),
        ],
      ),
    );
  }
}

class _OperatorTile extends StatelessWidget {
  const _OperatorTile({super.key, required this.name, required this.attribution, required this.location});

  final String name;
  final Attribution attribution;
  final tz.Location location;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final lang = context.lang;
    final a = attribution;
    final asOf = a.asOf;
    final asOfText = asOf == null
        ? null
        : l.dataAsOf(DateFormat.yMMMd(lang).format(tz.TZDateTime.from(asOf, location)));
    return ListTile(
      title: Text(name),
      subtitle: Text(
        [
          if (a.feedName != null) a.feedName!,
          if (a.publisherName.isNotEmpty && a.publisherName != name) a.publisherName,
          l.dataLicence(a.licenceId),
          ?asOfText,
          if (a.startsOn != null && a.endsOn != null)
            l.dataValid(plainDate(a.startsOn!, lang), plainDate(a.endsOn!, lang)),
          l.dataTimetableOnly,
        ].join('\n'),
      ),
      isThreeLine: true,
      trailing: a.licenceUrl == null && a.feedPageUrl == null ? null : const Icon(Icons.open_in_new),
      onTap: switch (a.licenceUrl ?? a.feedPageUrl) {
        final url? => () => openWebLink(url),
        null => null,
      },
    );
  }
}
