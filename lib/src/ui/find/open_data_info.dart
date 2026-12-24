// Where an imported timetable comes from (rider-app#134): a small, quiet ⓘ
// wherever the app shows open data, and one sheet with everything the
// licences and the sources ask for. The main screens stay free of it.

import 'package:material_ui/material_ui.dart';

import '../../area/area_data.dart';
import '../settings_screen.dart' show feedbackEmail;
import '../widgets.dart';
import 'find_widgets.dart' show areaDate, openWebLink, plainDate;

/// One operator whose timetable a screen shows, with its area's credit
/// (the source of files from before server#213, and "processed by").
typedef OpenDataEntry = ({AreaOperator op, AreaCredit credit});

/// The entries for [operators] of [area] (the sheet shows each operator once).
/// Not those that work with Buspilot (server#113): their timetable is their
/// own, not open data.
List<OpenDataEntry> openDataEntries(AreaData area, Iterable<AreaOperator> operators) => [
  for (final op in operators)
    if (!op.isOffice) (op: op, credit: area.credit),
];

/// The small ⓘ: opens [showOpenDataSheet] for [entries].
class OpenDataInfoButton extends StatelessWidget {
  const OpenDataInfoButton({super.key, required this.entries});

  final List<OpenDataEntry> entries;

  @override
  Widget build(BuildContext context) => IconButton(
    key: const ValueKey('open-data-info'),
    tooltip: context.l10n.openDataTitle,
    visualDensity: VisualDensity.compact,
    iconSize: 18,
    color: Theme.of(context).colorScheme.onSurfaceVariant,
    icon: const Icon(Icons.info_outline),
    onPressed: entries.isEmpty ? null : () => showOpenDataSheet(context, entries),
  );
}

/// [OpenDataInfoButton] at the end of a list, where the attribution text
/// used to be.
class OpenDataInfo extends StatelessWidget {
  const OpenDataInfo({super.key, required this.entries});

  OpenDataInfo.forArea({Key? key, required AreaData area, required Iterable<AreaOperator> operators})
    : this(key: key, entries: openDataEntries(area, operators));

  final List<OpenDataEntry> entries;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.fromLTRB(8, 4, 8, 8),
    child: entries.isEmpty
        ? null
        : Align(
            alignment: AlignmentDirectional.centerEnd,
            child: OpenDataInfoButton(entries: entries),
          ),
  );
}

/// An email to Buspilot (never to the operators) about the data.
Uri openDataContactUri(String subject) =>
    Uri(scheme: 'mailto', path: feedbackEmail, query: 'subject=${Uri.encodeComponent(subject)}');

/// The sheet: one entry per operator, then the note and Buspilot's contact.
Future<void> showOpenDataSheet(BuildContext context, List<OpenDataEntry> entries) {
  final seen = <String>{};
  final unique = [
    for (final e in entries)
      if (seen.add(e.op.id)) e,
  ];
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (context) => DraggableScrollableSheet(
      expand: false,
      initialChildSize: 0.6,
      maxChildSize: 0.9,
      builder: (sheetContext, controller) => _OpenDataSheet(entries: unique, controller: controller, screen: context),
    ),
  );
}

class _OpenDataSheet extends StatelessWidget {
  const _OpenDataSheet({required this.entries, required this.controller, required this.screen});

  final List<OpenDataEntry> entries;
  final ScrollController controller;

  /// The screen below: a note that there is no mail app shows there, after
  /// the sheet has closed (behind the sheet nobody would see it).
  final BuildContext screen;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final theme = Theme.of(context);
    return SafeArea(
      child: ListView(
        key: const ValueKey('open-data-sheet'),
        controller: controller,
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
        children: [
          Text(l.openDataTitle, style: theme.textTheme.titleLarge),
          const SizedBox(height: 8),
          for (final e in entries) _Entry(entry: e),
          const SizedBox(height: 8),
          Text(l.openDataNote, key: const ValueKey('open-data-note'), style: theme.textTheme.bodyMedium),
          const SizedBox(height: 12),
          _Link(
            key: const ValueKey('open-data-contact'),
            text: l.openDataContact(feedbackEmail),
            onTap: () {
              Navigator.of(context).pop();
              if (!screen.mounted) return;
              openExternalUri(
                screen,
                openDataContactUri(l.openDataTitle),
                failMessage: l.feedbackNoMailApp(feedbackEmail),
              );
            },
          ),
        ],
      ),
    );
  }
}

class _Entry extends StatelessWidget {
  const _Entry({required this.entry});

  final OpenDataEntry entry;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final lang = context.lang;
    final theme = Theme.of(context);
    final op = entry.op;
    final a = op.attribution;
    // The operator's own source (server#213), else the area's (older files).
    final source =
        a.provider ??
        DataSource(
          name: entry.credit.providerName,
          url: entry.credit.providerUrl,
          licenceId: entry.credit.providerLicence,
        );
    final sourceName = source.name.resolve(lang);
    final processedBy = entry.credit.processedBy.resolve(lang);
    String date(DateTime t) => areaDate(t, op, lang);
    return Padding(
      key: ValueKey('open-data-entry-${op.id}'),
      padding: const EdgeInsets.symmetric(vertical: 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(op.name.resolve(lang), style: theme.textTheme.titleMedium),
          if (a.publisherName.isNotEmpty) _Link(text: l.openDataPublisher(a.publisherName), url: a.publisherUrl),
          if (a.feedName != null) _Link(text: l.openDataFeed(a.feedName!), url: a.feedPageUrl),
          if (a.licenceId.isNotEmpty) _Link(text: l.dataLicence(a.licenceId), url: a.licenceUrl),
          if (a.startsOn != null && a.endsOn != null)
            _Line(l.dataValid(plainDate(a.startsOn!, lang), plainDate(a.endsOn!, lang))),
          if (a.asOf != null) _Line(l.openDataAsOf(date(a.asOf!))),
          if (a.obtainedAt != null)
            _Line(l.openDataObtained(date(a.obtainedAt!)), key: const ValueKey('open-data-obtained')),
          if (sourceName.isNotEmpty) _Link(text: l.openDataSource(sourceName), url: source.url),
          if (processedBy.isNotEmpty) _Line(processedBy),
          // The ODPT developer guideline: the center, no guarantee, and
          // questions to us, not to the operator (with the contact below).
          if (source.isOdpt) _Line(l.openDataOdpt, key: const ValueKey('open-data-odpt')),
        ],
      ),
    );
  }
}

class _Line extends StatelessWidget {
  const _Line(this.text, {super.key});

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Text(
      text,
      style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
    ),
  );
}

/// A line that opens [url] (http(s) only) or runs [onTap]; plain text
/// without either.
class _Link extends StatelessWidget {
  const _Link({super.key, required this.text, this.url, this.onTap});

  final String text;
  final String? url;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final tap = onTap ?? (url == null ? null : () => openWebLink(url!));
    if (tap == null) return _Line(text);
    final theme = Theme.of(context);
    return Semantics(
      link: true,
      child: InkWell(
        onTap: tap,
        // Taller than the text: links follow each other closely.
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10),
          child: Text(
            text,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.primary,
              decoration: TextDecoration.underline,
            ),
          ),
        ),
      ),
    );
  }
}
