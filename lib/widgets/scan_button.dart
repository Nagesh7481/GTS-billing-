import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:permission_handler/permission_handler.dart';

/// Full-screen camera scanner. Returns the first decoded barcode's text via
/// Navigator.pop, or null if the person backs out without scanning anything.
/// The camera permission is asked for by the scanner itself; if it was refused the screen explains
/// how to switch it on in the phone's settings.
class BarcodeScanScreen extends StatefulWidget {
  const BarcodeScanScreen({super.key});

  @override
  State<BarcodeScanScreen> createState() => _BarcodeScanScreenState();
}

class _BarcodeScanScreenState extends State<BarcodeScanScreen> {
  final MobileScannerController _controller = MobileScannerController(
    detectionSpeed: DetectionSpeed.noDuplicates,
    useNewCameraSelector: true,
  );
  bool _handled = false;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _onDetect(BarcodeCapture capture) {
    if (_handled) return;
    final codes = capture.barcodes;
    if (codes.isEmpty) return;
    final value = codes.first.rawValue;
    if (value == null || value.isEmpty) return;
    _handled = true;
    Navigator.of(context).pop(value);
  }

  Future<void> _photo() async {
    try {
      final x = await ImagePicker().pickImage(source: ImageSource.camera);
      if (x == null) return;
      final cap = await _controller.analyzeImage(x.path);
      final v = (cap == null || cap.barcodes.isEmpty) ? null : cap.barcodes.first.rawValue;
      if (!mounted) return;
      if (v == null || v.isEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('No barcode found in that photo. Try again, closer and steady.')));
      } else {
        Navigator.of(context).pop(v);
      }
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Could not read the photo: $e')));
    }
  }

  Future<void> _typeCode() async {
    final c = TextEditingController();
    final v = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Type the barcode number'),
        content: TextField(controller: c, autofocus: true, keyboardType: TextInputType.text),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(ctx, c.text.trim()), child: const Text('OK')),
        ],
      ),
    );
    if (v != null && v.isNotEmpty && mounted) Navigator.of(context).pop(v);
  }

  Widget _error(BuildContext context, MobileScannerException error) {
    final denied = error.errorCode == MobileScannerErrorCode.permissionDenied;
    final detail = '${error.errorDetails?.message ?? ''}'.trim();
    return Container(
      color: Colors.black,
      padding: const EdgeInsets.all(24),
      alignment: Alignment.center,
      child: SingleChildScrollView(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Icon(Icons.no_photography_outlined, color: Colors.white, size: 56),
          const SizedBox(height: 16),
          Text(
            denied
                ? 'Camera permission is off for GTS Billing.\nTurn it on in Settings > Permissions > Camera, then come back.'
                : 'The live camera could not start (${error.errorCode.name}).${detail.isEmpty ? '' : '\n$detail'}',
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white),
          ),
          const SizedBox(height: 16),
          FilledButton.icon(onPressed: _photo, icon: const Icon(Icons.photo_camera), label: const Text('Take a photo of the barcode')),
          const SizedBox(height: 8),
          OutlinedButton(
            onPressed: _typeCode,
            style: OutlinedButton.styleFrom(foregroundColor: Colors.white),
            child: const Text('Type the number instead'),
          ),
          const SizedBox(height: 8),
          TextButton(onPressed: () => _controller.start(), child: const Text('Try the live camera again')),
          if (denied) TextButton(onPressed: () => openAppSettings(), child: const Text('Open app settings')),
        ]),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: const Text('Scan barcode'),
        actions: [
          IconButton(
            icon: const Icon(Icons.flash_on),
            onPressed: () => _controller.toggleTorch(),
          ),
        ],
      ),
      body: Stack(
        children: [
          MobileScanner(
            controller: _controller,
            onDetect: _onDetect,
            errorBuilder: (context, error, child) => _error(context, error),
          ),
          Center(
            child: Container(
              width: 260,
              height: 160,
              decoration: BoxDecoration(
                border: Border.all(color: Colors.white, width: 2),
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
          Positioned(
            bottom: 32,
            left: 0,
            right: 0,
            child: Text(
              'Point the camera at the item\'s barcode',
              textAlign: TextAlign.center,
              style: Theme.of(context).textTheme.bodyMedium?.copyWith(color: Colors.white),
            ),
          ),
        ],
      ),
    );
  }
}

/// Button used on the bill form: opens the scanner and returns the scanned code to [onScanned].
class ScanBarcodeButton extends StatelessWidget {
  final void Function(String code) onScanned;
  const ScanBarcodeButton({super.key, required this.onScanned});

  Future<void> _scan(BuildContext context) async {
    final result = await Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => const BarcodeScanScreen()),
    );
    if (result != null && result.isNotEmpty) {
      onScanned(result);
    }
  }

  @override
  Widget build(BuildContext context) {
    return OutlinedButton.icon(
      onPressed: () => _scan(context),
      icon: const Icon(Icons.qr_code_scanner),
      label: const Text('Scan'),
    );
  }
}
