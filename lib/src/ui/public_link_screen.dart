import 'package:material_ui/material_ui.dart';

import '../data/api.dart';
import '../data/public_link.dart';
import '../state/app_state.dart';
import 'join_screen.dart';
import 'page_width.dart';
import 'route_screen.dart';
import 'scan_screen.dart';
import 'widgets.dart';

/// Opens a public stop or route link (a printed QR code): adds the route
/// without an invite code and replaces itself with the route at that stop.
/// When the link does not work (any more), says so calmly, with the
/// operator's contact where the server names the operator.
class PublicLinkScreen extends StatefulWidget {
  const PublicLinkScreen({super.key, required this.link});

  final AnyPublicLink link;

  @override
  State<PublicLinkScreen> createState() => _PublicLinkScreenState();
}

class _PublicLinkScreenState extends State<PublicLinkScreen> {
  /// Null while opening.
  PublicOpenResult? _result;

  /// Opening failed (offline or no useful answer): offer to try again.
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _open());
  }

  Future<void> _open() async {
    if (!mounted) return;
    final state = AppScope.read(context);
    final l = context.l10n;
    setState(() {
      _result = null;
      _error = null;
    });
    try {
      final result = await state.links.open(widget.link);
      if (!mounted) return;
      if (result.status == PublicOpenStatus.opened) {
        await Navigator.of(context).pushReplacement(
          MaterialPageRoute(
            builder: (_) => RouteScreen(
              routeId: result.routeId!,
              patternId: result.patternId,
              highlightSequence: result.stopSequence,
              showStopFirst: result.stopSequence != null,
            ),
          ),
        );
        return;
      }
      setState(() => _result = result);
    } on OfflineException {
      if (mounted) setState(() => _error = l.offlineError);
    } on UpdateRequiredException {
      // The app switches to the update screen and closes this one.
      return;
    } catch (e) {
      debugPrint('Public link not opened: $e');
      if (mounted) setState(() => _error = l.publicNotChecked);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final result = _result;
    final error = _error;
    final Widget body;
    if (error != null) {
      body = _Message(
        icon: Icons.cloud_off,
        text: error,
        actions: [FilledButton(key: const Key('public-retry'), onPressed: _open, child: Text(l.retry))],
      );
    } else if (result == null) {
      body = Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [const CircularProgressIndicator(), const SizedBox(height: 16), Text(l.publicOpening)],
        ),
      );
    } else {
      body = switch (result.status) {
        PublicOpenStatus.limitReached => _Message(icon: Icons.playlist_add_check, text: l.publicLimitReached),
        PublicOpenStatus.rateLimited => _Message(icon: Icons.hourglass_empty, text: l.publicRateLimited),
        _ => _Ended(result: result),
      };
    }
    return Scaffold(appBar: AppBar(), body: body);
  }
}

class _Message extends StatelessWidget {
  const _Message({required this.icon, required this.text, this.actions = const []});

  final IconData icon;
  final String text;
  final List<Widget> actions;

  @override
  Widget build(BuildContext context) => Center(
    child: SingleChildScrollView(
      padding: const EdgeInsets.all(32) +
          EdgeInsets.symmetric(horizontal: pageMargin(MediaQuery.sizeOf(context).width)),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 56, color: Theme.of(context).colorScheme.onSurfaceVariant),
          const SizedBox(height: 16),
          Text(text, textAlign: TextAlign.center, style: Theme.of(context).textTheme.bodyLarge),
          const SizedBox(height: 24),
          ...actions,
        ],
      ),
    ),
  );
}

/// "This bus is not shown here any more", and whom to ask.
class _Ended extends StatelessWidget {
  const _Ended({required this.result});

  final PublicOpenResult result;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final theme = Theme.of(context);
    final op = result.contact;
    final name = op?.name.resolve(context.lang) ?? '';
    return PageListView(
      key: const Key('public-ended'),
      padding: const EdgeInsets.all(24),
      children: [
        Icon(Icons.info_outline, size: 56, color: theme.colorScheme.onSurfaceVariant),
        const SizedBox(height: 16),
        Text(l.publicEndedTitle, style: theme.textTheme.titleLarge, textAlign: TextAlign.center),
        const SizedBox(height: 8),
        Text(l.publicEndedBody, style: theme.textTheme.bodyLarge, textAlign: TextAlign.center),
        if (op != null && op.links.isNotEmpty) ...[
          const SizedBox(height: 24),
          if (name.isNotEmpty)
            ListTile(
              leading: OperatorAvatar(operator: op),
              title: Text(l.publicEndedContact(name)),
            ),
          for (final link in op.links)
            ListTile(
              contentPadding: const EdgeInsets.only(left: 72, right: 16),
              leading: Icon(operatorLinkIcon(link.url)),
              title: Text(link.label.resolve(context.lang)),
              onTap: () => openOperatorLink(context, link),
            ),
        ],
        const SizedBox(height: 24),
        FilledButton.tonal(
          onPressed: () => Navigator.of(context).popUntil((r) => r.isFirst),
          child: Text(l.backToHome),
        ),
      ],
    );
  }
}

/// Opens the scanner and then what was scanned: a stop or route link right
/// away, an invite on the join screen (to confirm with Join).
Future<void> scanAndOpen(BuildContext context) async {
  final scanned = await Navigator.of(context).push<Scanned>(MaterialPageRoute(builder: (_) => const ScanScreen()));
  if (!context.mounted) return;
  final Widget? next = switch (scanned) {
    ScannedPublic(:final link) => PublicLinkScreen(link: link),
    ScannedInvite(:final code) => JoinScreen(initialCode: code),
    null => null,
  };
  if (next != null) await Navigator.of(context).push(MaterialPageRoute(builder: (_) => next));
}
