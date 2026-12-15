
import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:permission_handler/permission_handler.dart';

import 'ocr_debug_screen.dart';

class CameraScreen extends StatefulWidget {
  const CameraScreen({super.key});

  @override
  State<CameraScreen> createState() => _CameraScreenState();
}

class _CameraScreenState extends State<CameraScreen> {
  CameraController? _controller;
  List<CameraDescription> _cameras = [];

  bool _initializing = true;
  bool _permissionDenied = false;
  bool _capturing = false;

  Offset? _focusIndicator;
  int _focusRequestId = 0;

  @override
  void initState() {
    super.initState();
    _bootstrap();
  }

  Future<void> _bootstrap() async {
    final status = await Permission.camera.request();

    if (!mounted) return;

    if (!status.isGranted) {
      setState(() {
        _permissionDenied = true;
        _initializing = false;
      });
      return;
    }

    try {
      _cameras = await availableCameras();

      if (_cameras.isEmpty) {
        if (!mounted) return;

        setState(() {
          _permissionDenied = true;
          _initializing = false;
        });
        return;
      }

      final back = _cameras.firstWhere(
            (camera) =>
        camera.lensDirection == CameraLensDirection.back,
        orElse: () => _cameras.first,
      );

      final controller = CameraController(
        back,
        ResolutionPreset.high,
        enableAudio: false,
        imageFormatGroup: ImageFormatGroup.jpeg,
      );

      await controller.initialize();

      if (!mounted) {
        await controller.dispose();
        return;
      }

      // Enable automatic focus and exposure where supported.
      try {
        await controller.setFocusMode(FocusMode.auto);
      } catch (e) {
        debugPrint('Automatic focus mode unavailable: $e');
      }

      try {
        await controller.setExposureMode(ExposureMode.auto);
      } catch (e) {
        debugPrint('Automatic exposure mode unavailable: $e');
      }

      if (!mounted) {
        await controller.dispose();
        return;
      }

      setState(() {
        _controller = controller;
        _initializing = false;
      });
    } catch (e) {
      debugPrint('Camera initialization failed: $e');

      if (!mounted) return;

      setState(() {
        _permissionDenied = true;
        _initializing = false;
      });
    }
  }

  Future<void> _focusAt(
      Offset position,
      Size viewportSize,
      Size previewSize,
      ) async {
    final controller = _controller;

    if (controller == null ||
        !controller.value.isInitialized ||
        _capturing) {
      return;
    }

    // Calculate the displayed preview dimensions.
    // The preview is rotated to portrait in the existing FittedBox.
    final previewWidth = previewSize.height;
    final previewHeight = previewSize.width;

    final scale = [
      viewportSize.width / previewWidth,
      viewportSize.height / previewHeight,
    ].reduce((a, b) => a > b ? a : b);

    final displayedWidth = previewWidth * scale;
    final displayedHeight = previewHeight * scale;

    // Account for the cropped area created by BoxFit.cover.
    final offsetX = (viewportSize.width - displayedWidth) / 2;
    final offsetY = (viewportSize.height - displayedHeight) / 2;

    final x = ((position.dx - offsetX) / displayedWidth)
        .clamp(0.0, 1.0);

    final y = ((position.dy - offsetY) / displayedHeight)
        .clamp(0.0, 1.0);

    final focusPoint = Offset(x, y);

    final requestId = ++_focusRequestId;

    setState(() {
      _focusIndicator = position;
    });

    bool focusApplied = false;
    bool exposureApplied = false;

    try {
      await controller.setFocusPoint(focusPoint);
      focusApplied = true;
    } catch (e) {
      debugPrint('Tap-to-focus unavailable: $e');
    }

    try {
      await controller.setExposurePoint(focusPoint);
      exposureApplied = true;
    } catch (e) {
      debugPrint('Tap-to-exposure unavailable: $e');
    }

    if (!mounted) return;

    if (!focusApplied && !exposureApplied) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text(
            'Manual focus is not supported by this camera.',
          ),
          duration: Duration(seconds: 2),
        ),
      );
    }

    // Hide the focus indicator after a short delay.
    Future.delayed(const Duration(milliseconds: 900), () {
      if (!mounted || requestId != _focusRequestId) return;

      setState(() {
        _focusIndicator = null;
      });
    });
  }

  Future<void> _capture() async {
    if (_controller == null || _capturing) return;

    setState(() => _capturing = true);

    try {
      final file = await _controller!.takePicture();

      if (!mounted) return;

      await Navigator.of(context).push(
        MaterialPageRoute(
          builder: (_) => OcrDebugScreen(imagePath: file.path),
        ),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Capture failed: $e')),
        );
      }
    } finally {
      if (mounted) {
        setState(() => _capturing = false);
      }
    }
  }

  @override
  void dispose() {
    _focusRequestId++;
    _controller?.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_initializing) {
      return const Scaffold(
        backgroundColor: Colors.black,
        body: Center(
          child: CircularProgressIndicator(
            color: Colors.white,
          ),
        ),
      );
    }

    if (_permissionDenied || _controller == null) {
      return Scaffold(
        backgroundColor: Colors.black,
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                const Icon(
                  Icons.camera_alt_outlined,
                  size: 64,
                  color: Colors.white54,
                ),
                const SizedBox(height: 16),
                const Text(
                  'Camera permission or access required',
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 18,
                    fontWeight: FontWeight.bold,
                  ),
                ),
                const SizedBox(height: 16),
                FilledButton(
                  onPressed: () async {
                    await openAppSettings();
                  },
                  child: const Text('Open Settings'),
                ),
              ],
            ),
          ),
        ),
      );
    }

    final controller = _controller!;

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          // Camera preview with tap-to-focus.
          Positioned.fill(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final viewportSize = Size(
                  constraints.maxWidth,
                  constraints.maxHeight,
                );

                final previewSize = controller.value.previewSize!;

                return GestureDetector(
                  behavior: HitTestBehavior.opaque,
                  onTapDown: (details) {
                    _focusAt(
                      details.localPosition,
                      viewportSize,
                      previewSize,
                    );
                  },
                  child: FittedBox(
                    fit: BoxFit.cover,
                    child: SizedBox(
                      width: previewSize.height,
                      height: previewSize.width,
                      child: CameraPreview(controller),
                    ),
                  ),
                );
              },
            ),
          ),

          // Dark overlay. IgnorePointer allows taps to reach the preview.
          Positioned.fill(
            child: IgnorePointer(
              child: ColorFiltered(
                colorFilter: ColorFilter.mode(
                  Colors.black.withValues(alpha: 0.6),
                  BlendMode.srcOut,
                ),
                child: Stack(
                  children: [
                    Container(
                      decoration: const BoxDecoration(
                        color: Colors.black,
                        backgroundBlendMode: BlendMode.dstOut,
                      ),
                    ),
                    Center(
                      child: Container(
                        width: 320,
                        height: 200,
                        decoration: BoxDecoration(
                          color: Colors.white,
                          borderRadius: BorderRadius.circular(24),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),

          // Viewfinder border.
          IgnorePointer(
            child: Center(
              child: Container(
                width: 320,
                height: 200,
                decoration: BoxDecoration(
                  border: Border.all(
                    color: Colors.white,
                    width: 2,
                  ),
                  borderRadius: BorderRadius.circular(24),
                ),
              ),
            ),
          ),

          // Focus indicator.
          if (_focusIndicator != null)
            Positioned(
              left: _focusIndicator!.dx - 25,
              top: _focusIndicator!.dy - 25,
              child: IgnorePointer(
                child: Container(
                  width: 50,
                  height: 50,
                  decoration: BoxDecoration(
                    border: Border.all(
                      color: Colors.amber,
                      width: 2,
                    ),
                    borderRadius: BorderRadius.circular(8),
                  ),
                ),
              ),
            ),

          // Hint text.
          const Positioned(
            top: 100,
            left: 0,
            right: 0,
            child: IgnorePointer(
              child: Text(
                'Point at the date',
                textAlign: TextAlign.center,
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 18,
                  fontWeight: FontWeight.w600,
                  shadows: [
                    Shadow(
                      color: Colors.black54,
                      blurRadius: 8,
                    ),
                  ],
                ),
              ),
            ),
          ),

          // Back button.
          Positioned(
            top: 50,
            left: 20,
            child: Container(
              decoration: BoxDecoration(
                color: Colors.black.withValues(alpha: 0.4),
                shape: BoxShape.circle,
              ),
              child: IconButton(
                icon: const Icon(
                  Icons.arrow_back,
                  color: Colors.white,
                ),
                onPressed: () => Navigator.of(context).pop(),
              ),
            ),
          ),

          // Shutter button.
          Positioned(
            bottom: 60,
            left: 0,
            right: 0,
            child: Center(
              child: GestureDetector(
                onTap: _capture,
                child: Container(
                  width: 80,
                  height: 80,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: Colors.white,
                      width: 4,
                    ),
                  ),
                  child: _capturing
                      ? const Padding(
                    padding: EdgeInsets.all(20),
                    child: CircularProgressIndicator(
                      strokeWidth: 3,
                      color: Colors.white,
                    ),
                  )
                      : const Icon(
                    Icons.circle,
                    color: Colors.white,
                    size: 48,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
