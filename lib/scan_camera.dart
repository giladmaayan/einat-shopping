import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:camera/camera.dart';
import 'package:flutter/widgets.dart';
import 'package:google_mlkit_barcode_scanning/google_mlkit_barcode_scanning.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

import 'barcode.dart';
import 'expiry_parser.dart';

/// A photo of a package and the expiry date found in it.
class ExpiryPhoto {
  ExpiryPhoto({required this.image, required this.size, this.date, this.box, this.path});
  final ImageProvider image;
  final Size size;
  final DateTime? date;

  /// Where the date is, in photo pixels.
  final Rect? box;
  final String? path;

  void delete() {
    final p = path;
    if (p != null) File(p).delete().ignore();
  }
}

enum CameraState { starting, ready, denied, failed }

/// One camera that reads barcodes continuously and takes single photos.
/// Tests replace it with a fake.
abstract class ScanCamera extends ChangeNotifier {
  CameraState state = CameraState.starting;
  bool torch = false;
  void Function(String barcode)? onBarcode;

  Future<void> start();

  /// Releases the camera, for when the app goes to the background.
  Future<void> stop();
  Future<void> toggleTorch();
  Future<ExpiryPhoto> takePhoto();

  /// Goes back to reading barcodes after [takePhoto].
  Future<void> resumeScanning();
  Widget preview();
}

class DeviceCamera extends ScanCamera {
  CameraController? _c;
  bool _busy = false;
  bool _wanted = false;
  bool _disposed = false;
  Future<void> _queue = Future.value();
  final _barcodes = BarcodeScanner(
      formats: [BarcodeFormat.ean13, BarcodeFormat.ean8, BarcodeFormat.upca, BarcodeFormat.upce]);
  final _text = TextRecognizer();

  /// Starting and stopping must not overlap: the app can be paused while the
  /// camera is still opening.
  Future<void> _inOrder(Future<void> Function() job) => _queue = _queue.then((_) => job());

  void _set(CameraState s) {
    state = s;
    if (!_disposed) notifyListeners();
  }

  @override
  Future<void> start() {
    _wanted = true;
    return _inOrder(_open);
  }

  Future<void> _open() async {
    if (!_wanted || _c != null) return;
    _set(CameraState.starting);
    CameraController? c;
    try {
      final all = await availableCameras();
      final back = all.firstWhere((d) => d.lensDirection == CameraLensDirection.back, orElse: () => all.first);
      c = CameraController(
        back,
        ResolutionPreset.veryHigh,
        enableAudio: false,
        imageFormatGroup: Platform.isIOS ? ImageFormatGroup.bgra8888 : ImageFormatGroup.nv21,
      );
      await c.initialize();
      _c = c;
      torch = false;
      await c.startImageStream(_onFrame);
      _set(CameraState.ready);
    } catch (e) {
      _c = null;
      c?.dispose().ignore();
      _set(e is CameraException && e.code.startsWith('CameraAccess') ? CameraState.denied : CameraState.failed);
    }
  }

  @override
  Future<void> stop() {
    _wanted = false;
    return _inOrder(() async {
      final c = _c;
      if (c == null) return;
      _c = null;
      _set(CameraState.starting);
      try {
        await c.dispose();
      } catch (_) {}
    });
  }

  Future<void> _onFrame(CameraImage f) async {
    final c = _c;
    if (_busy || c == null || f.planes.length != 1) return;
    _busy = true;
    try {
      final found = await _barcodes.processImage(InputImage.fromBytes(
        bytes: f.planes.first.bytes,
        metadata: InputImageMetadata(
          size: Size(f.width.toDouble(), f.height.toDouble()),
          // The app is locked to portrait, so the sensor angle is the rotation.
          rotation: InputImageRotationValue.fromRawValue(c.description.sensorOrientation) ??
              InputImageRotation.rotation90deg,
          format: Platform.isIOS ? InputImageFormat.bgra8888 : InputImageFormat.nv21,
          bytesPerRow: f.planes.first.bytesPerRow,
        ),
      ));
      if (_c != c || !c.value.isStreamingImages) return;
      for (final b in found) {
        final code = normalizeBarcode(b.rawValue ?? '', upcE: b.format == BarcodeFormat.upce);
        if (code != null) {
          onBarcode?.call(code);
          break;
        }
      }
    } catch (e) {
      debugPrint('barcode frame failed: $e');
    } finally {
      _busy = false;
    }
  }

  @override
  Future<void> toggleTorch() async {
    final c = _c;
    if (c == null) return;
    try {
      await c.setFlashMode(torch ? FlashMode.off : FlashMode.torch);
      torch = !torch;
      if (!_disposed) notifyListeners();
    } on CameraException catch (_) {
      // No flash on this phone.
    }
  }

  @override
  Future<ExpiryPhoto> takePhoto() async {
    final c = _c!;
    if (c.value.isStreamingImages) await c.stopImageStream();
    // Otherwise the phone may fire the flash on its own and wash out the print.
    await c.setFlashMode(torch ? FlashMode.torch : FlashMode.off);
    final String path;
    try {
      path = (await c.takePicture().timeout(const Duration(seconds: 15))).path;
    } on TimeoutException {
      // The camera never answered. Only opening it again frees it.
      await stop();
      start().ignore();
      rethrow;
    }
    final today = DateTime.now();
    final read = await _text.processImage(InputImage.fromFilePath(path));
    final date = findExpiry(read.text, today);
    Rect? box;
    if (date != null) {
      for (final line in read.blocks.expand((b) => b.lines)) {
        if (findExpiry(line.text, today) == date) box = line.boundingBox;
      }
    }
    final decoded = await ui.instantiateImageCodec(await File(path).readAsBytes());
    final image = (await decoded.getNextFrame()).image;
    final size = Size(image.width.toDouble(), image.height.toDouble());
    image.dispose();
    decoded.dispose();
    return ExpiryPhoto(image: FileImage(File(path)), size: size, date: date, box: box, path: path);
  }

  @override
  Future<void> resumeScanning() => _inOrder(() async {
        final c = _c;
        if (c == null || c.value.isStreamingImages) return;
        try {
          await c.startImageStream(_onFrame);
        } on CameraException catch (_) {
          _set(CameraState.failed);
        }
      });

  @override
  Widget preview() {
    final c = _c;
    final size = c?.value.previewSize;
    if (c == null || size == null) return const SizedBox.expand();
    return ClipRect(
      child: SizedBox.expand(
        child: FittedBox(
          fit: BoxFit.cover,
          child: SizedBox(width: size.shortestSide, height: size.longestSide, child: CameraPreview(c)),
        ),
      ),
    );
  }

  @override
  void dispose() {
    _disposed = true;
    stop().whenComplete(() {
      _barcodes.close().ignore();
      _text.close().ignore();
    }).ignore();
    super.dispose();
  }
}
