import 'package:material_ui/material_ui.dart';

import '../data/api.dart';
import '../data/invite_link.dart';
import '../data/public_link.dart';
import '../state/app_state.dart';
import 'page_width.dart';
import 'public_link_screen.dart';
import 'scan_screen.dart';
import 'widgets.dart';

/// Join an operator with an invite code: typed, scanned or from a link.
class JoinScreen extends StatefulWidget {
  const JoinScreen({super.key, this.initialCode});

  /// From an invite link or QR code. Shown for the user to confirm with
  /// Join: a link alone never joins an operator.
  final String? initialCode;

  @override
  State<JoinScreen> createState() => _JoinScreenState();
}

class _JoinScreenState extends State<JoinScreen> {
  late final _controller = TextEditingController(text: widget.initialCode ?? '');
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _redeem() async {
    // A pasted stop or route link: open it (no invite code needed).
    if (publicLinkFrom(_controller.text) case final link?) {
      await Navigator.of(context).pushReplacement(MaterialPageRoute(builder: (_) => PublicLinkScreen(link: link)));
      return;
    }
    final code = inviteCodeFrom(_controller.text);
    final l = context.l10n;
    if (code == null) {
      // Not sent: say it is not a code, not that the server refused it.
      setState(() => _error = l.joinNotACode);
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final state = AppScope.read(context);
    try {
      final result = await state.redeem(code);
      if (!mounted) return;
      final opName = state.catalog
              .operator(result.operatorId ?? '')
              ?.name
              .resolve(context.lang) ??
          '';
      switch (result.status) {
        case RedeemStatus.joined:
        case RedeemStatus.alreadyMember:
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                result.status == RedeemStatus.joined
                    ? l.joinJoined(opName)
                    : l.joinAlreadyMember(opName),
              ),
            ),
          );
          Navigator.of(context).popUntil((r) => r.isFirst);
          return;
        case RedeemStatus.invalid:
          _error = l.joinInvalid;
        case RedeemStatus.revoked:
          _error = l.joinRevoked;
        case RedeemStatus.rateLimited:
          _error = l.joinRateLimited;
        case RedeemStatus.notChecked:
          _error = l.joinNotChecked;
      }
    } on OfflineException {
      _error = l.offlineError;
    } on UpdateRequiredException {
      // The app switches to the update screen and closes this one.
      return;
    } catch (e) {
      // Not checked (server error, refused session): retryable.
      debugPrint('Redeem failed: $e');
      _error = l.joinNotChecked;
    }
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _scan() async {
    final scanned = await Navigator.of(context).push<Scanned>(
      MaterialPageRoute(builder: (_) => const ScanScreen()),
    );
    if (!mounted) return;
    switch (scanned) {
      case ScannedInvite(:final code):
        _controller.text = code;
        await _redeem();
      case ScannedPublic(:final link):
        // A stop's or route's code from a lobby or a stop: no invite needed.
        await Navigator.of(context).pushReplacement(
          MaterialPageRoute(builder: (_) => PublicLinkScreen(link: link)),
        );
      case null:
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return Scaffold(
      appBar: AppBar(title: Text(l.joinTitle)),
      body: PageListView(
        padding: const EdgeInsets.all(24),
        children: [
          Text(l.joinIntro, style: Theme.of(context).textTheme.bodyLarge),
          const SizedBox(height: 24),
          FilledButton.tonalIcon(
            onPressed: _busy ? null : _scan,
            icon: const Icon(Icons.qr_code_scanner),
            label: Text(l.scanQrButton),
          ),
          const SizedBox(height: 24),
          TextField(
            key: const Key('invite-code'),
            controller: _controller,
            enabled: !_busy,
            textCapitalization: TextCapitalization.characters,
            autocorrect: false,
            enableSuggestions: false,
            decoration: InputDecoration(
              labelText: l.inviteCodeLabel,
              hintText: 'XXXXX-XXXXX',
              errorText: _error,
              border: const OutlineInputBorder(),
            ),
            onSubmitted: (_) => _redeem(),
          ),
          const SizedBox(height: 16),
          FilledButton(
            key: const Key('join-button'),
            onPressed: _busy ? null : _redeem,
            child: _busy
                ? const SizedBox.square(
                    dimension: 20,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : Text(l.joinButton),
          ),
        ],
      ),
    );
  }
}
