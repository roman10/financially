import 'package:flutter/widgets.dart';
import 'package:qr_code_dart_scan/qr_code_dart_scan.dart';

/// A `Scanner` with the camera of the phone. It asks for the permission by itself.
Widget cameraScanner({required ValueChanged<String> onCode, required VoidCallback onRefused}) =>
    QRCodeDartScanView(
      formats: const [BarcodeFormat.qrCode],
      onCapture: (result) => onCode(result.text),
      // Such as `CameraAccessDenied`. Whatever it is, the settings are the place to look.
      onCameraError: (_) => onRefused(),
    );
