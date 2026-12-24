import 'package:material_ui/material_ui.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../data/invite_link.dart';
import '../data/public_link.dart';
import 'widgets.dart';

/// What a scanned QR code holds.
sealed class Scanned {
  const Scanned();
}

/// An invite link or code (a school's or club's private routes).
class ScannedInvite extends Scanned {
  const ScannedInvite(this.code);
  final String code;
}

/// A public stop or route link, printed in a lobby or at a stop.
class ScannedPublic extends Scanned {
  const ScannedPublic(this.link);
  final AnyPublicLink link;
}

/// [raw] as a Buspilot code, or null.
Scanned? scannedFrom(String raw) {
  if (publicLinkFrom(raw) case final link?) return ScannedPublic(link);
  if (inviteCodeFrom(raw) case final code?) return ScannedInvite(code);
  return null;
}

/// Scans a QR code (an invite or a public stop or route link) and returns
/// what it holds. The camera is used only while this screen is open;
/// nothing is recorded.
class ScanScreen extends StatefulWidget {
  const ScanScreen({super.key});

  @override
  State<ScanScreen> createState() => _ScanScreenState();
}

class _ScanScreenState extends State<ScanScreen> {
  final _controller = MobileScannerController(
    formats: const [BarcodeFormat.qrCode],
    detectionSpeed: DetectionSpeed.noDuplicates,
  );
  bool _done = false;
  String? _message;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _onDetect(BarcodeCapture capture) {
    if (_done) return;
    for (final b in capture.barcodes) {
      final raw = b.rawValue;
      if (raw == null) continue;
      final scanned = scannedFrom(raw);
      if (scanned != null) {
        _done = true;
        Navigator.of(context).pop(scanned);
        return;
      }
      setState(() => _message = context.l10n.scanNotInvite);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    return Scaffold(
      appBar: AppBar(title: Text(l.scanQrButton)),
      body: Stack(
        fit: StackFit.expand,
        children: [
          MobileScanner(
            controller: _controller,
            onDetect: _onDetect,
            errorBuilder: (context, error) => Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(l.cameraUnavailable, textAlign: TextAlign.center),
              ),
            ),
          ),
          Align(
            alignment: Alignment.bottomCenter,
            child: Container(
              width: double.infinity,
              color: Colors.black54,
              padding: const EdgeInsets.all(16),
              child: Text(
                _message ?? l.scanHint,
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
