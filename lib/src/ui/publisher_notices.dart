// The notices of bus companies about their own routes (server#91), where the
// rider looks at such a route, one of its buses or a stop.

import 'package:material_ui/material_ui.dart';

import '../data/publisher_notices.dart';
import 'find/find_widgets.dart' show openWebLink;
import 'widgets.dart';

/// [notices] one below the other; nothing without any.
class PublisherNotices extends StatelessWidget {
  const PublisherNotices({super.key, required this.notices, this.from, this.markSomeBuses = true});

  final List<PublisherNotice> notices;

  /// Names the bus company of a notice, where the screen has more than one.
  final String? Function(PublisherNotice notice)? from;

  /// Says when a notice is about some buses of the route only; not needed on
  /// the page of one of them.
  final bool markSomeBuses;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      for (final n in notices)
        _NoticeCard(
          key: ValueKey('publisher-notice-${n.id}'),
          notice: n,
          from: from?.call(n),
          someBuses: markSomeBuses && n.tripIds != null,
        ),
    ],
  );
}

class _NoticeCard extends StatefulWidget {
  const _NoticeCard({super.key, required this.notice, required this.from, required this.someBuses});

  final PublisherNotice notice;
  final String? from;
  final bool someBuses;

  @override
  State<_NoticeCard> createState() => _NoticeCardState();
}

class _NoticeCardState extends State<_NoticeCard> with AutomaticKeepAliveClientMixin {
  /// A longer text starts folded: the buses stay in sight.
  static const _foldedLines = 4;
  bool _open = false;

  /// An opened text stays open when it is scrolled away and back.
  @override
  bool get wantKeepAlive => _open;

  void _toggle() {
    setState(() => _open = !_open);
    updateKeepAlive();
  }

  /// [body], folded when it does not fit in [_foldedLines].
  Widget _bodyText(BuildContext context, String body) {
    final l = context.l10n;
    final style = Theme.of(context).textTheme.bodyMedium;
    return LayoutBuilder(
      builder: (context, box) {
        final painter = TextPainter(
          text: TextSpan(text: body, style: DefaultTextStyle.of(context).style.merge(style)),
          maxLines: _foldedLines,
          textDirection: Directionality.of(context),
          textScaler: MediaQuery.textScalerOf(context),
          locale: Localizations.maybeLocaleOf(context),
        )..layout(maxWidth: box.maxWidth);
        final long = painter.didExceedMaxLines;
        painter.dispose();
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // Selectable: to be copied into a translator.
            SelectionArea(
              child: Text(
                body,
                style: style,
                maxLines: long && !_open ? _foldedLines : null,
                overflow: long && !_open ? TextOverflow.ellipsis : null,
              ),
            ),
            if (long)
              TextButton(
                key: const ValueKey('publisher-notice-more'),
                onPressed: _toggle,
                child: Text(_open ? l.publisherNoticeLess : l.publisherNoticeMore),
              ),
          ],
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    final l = context.l10n;
    final lang = context.lang;
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final n = widget.notice;
    final title = n.title.resolve(lang), body = n.body.resolve(lang);
    // Many companies start the text with its title.
    final showTitle = title.isNotEmpty && !body.startsWith(title);
    // The company's text mostly comes in its own language only.
    final foreign = showTitle && !n.title.hasLanguage(lang) || body.isNotEmpty && !n.body.hasLanguage(lang);
    final link = n.link(lang);
    return Card(
      margin: const EdgeInsets.fromLTRB(12, 8, 12, 4),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.campaign_outlined, color: theme.colorScheme.primary),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Semantics(
                    header: true,
                    child: Text(
                      foreign && lang != 'ja' ? l.publisherNoticeInJapanese : l.publisherNotice,
                      style: theme.textTheme.titleSmall,
                    ),
                  ),
                  if (widget.from case final from?) Text(from, style: muted),
                  if (widget.someBuses) Text(l.publisherNoticeSomeBuses, style: muted),
                  const SizedBox(height: 6),
                  if (showTitle) SelectionArea(child: Text(title, style: theme.textTheme.bodyLarge)),
                  if (showTitle && body.isNotEmpty) const SizedBox(height: 4),
                  if (body.isNotEmpty) _bodyText(context, body),
                  if (link != null)
                    TextButton.icon(
                      key: const ValueKey('publisher-notice-link'),
                      onPressed: () => openWebLink('$link'),
                      icon: const Icon(Icons.open_in_new, size: 18),
                      label: Text(l.publisherNoticeLink(link.host)),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// On a followed stop's card: there is a notice; a tap shows it.
class PublisherNoticeHint extends StatelessWidget {
  const PublisherNoticeHint({super.key, required this.onOpen});

  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Semantics(
      button: true,
      child: InkWell(
        onTap: onOpen,
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 48),
          child: Row(
            children: [
              Icon(Icons.campaign_outlined, size: 20, color: theme.colorScheme.primary),
              const SizedBox(width: 8),
              Expanded(child: Text(context.l10n.publisherNotice, style: theme.textTheme.bodyMedium)),
              Icon(Icons.chevron_right, color: theme.colorScheme.onSurfaceVariant),
            ],
          ),
        ),
      ),
    );
  }
}
