import 'dart:async';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import 'package:bio_cyber_os/l10n/context_l10n.dart';

import '../../../core/services/barcode_scanner_session_coordinator.dart';
import '../../../core/services/open_food_facts_service.dart';
import '../../../core/services/product_code.dart';
import '../../../core/theme/app_colors.dart';

class BarcodeScannerScreen extends StatefulWidget {
  const BarcodeScannerScreen({super.key, this.pickCodeOnly = false});

  /// When true, first valid scan pops with `{'barcode': code}` only (no Open Food Facts flow).
  final bool pickCodeOnly;

  /// Stops any previous session, then pushes a fresh scanner (new [State] + surface key).
  static Future<Map<String, dynamic>?> pushForResult(
    BuildContext context, {
    bool pickCodeOnly = false,
  }) async {
    await BarcodeScannerSessionCoordinator.instance.shutdownActiveSession();
    if (!context.mounted) return null;
    return Navigator.of(context).push<Map<String, dynamic>?>(
      MaterialPageRoute(
        builder: (_) => BarcodeScannerScreen(
          key: ValueKey(
            Object.hash(pickCodeOnly, DateTime.now().microsecondsSinceEpoch),
          ),
          pickCodeOnly: pickCodeOnly,
        ),
      ),
    );
  }

  @override
  State<BarcodeScannerScreen> createState() => _BarcodeScannerScreenState();
}

class _BarcodeScannerScreenState extends State<BarcodeScannerScreen>
    with SingleTickerProviderStateMixin {
  late final MobileScannerController _scannerController;
  late final int _surfaceGeneration;

  bool _busy = false;
  String? _status;
  bool _statusIsError = false;

  late final AnimationController _scanLineCtrl;

  bool _isBufferQueueIssue(Object e) {
    final s = e.toString().toLowerCase();
    return s.contains('bufferqueue') || s.contains('abandon');
  }

  Future<void> _recoverFromBufferIssue() async {
    debugPrint(
      'DEBUG: [SCANNER] Attempting camera reset due to BufferQueue abandonment.',
    );
    if (!mounted) return;
    try {
      await _scannerController.stop();
    } catch (_) {}
    await Future<void>.delayed(const Duration(milliseconds: 160));
    if (!mounted) return;
    try {
      await _scannerController.start();
    } catch (e) {
      debugPrint(
        'DEBUG: [SCANNER] Camera restart after BufferQueue failed: $e',
      );
    }
    if (mounted) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    _surfaceGeneration = DateTime.now().microsecondsSinceEpoch;
    _scannerController = MobileScannerController(
      facing: CameraFacing.back,
      detectionSpeed: DetectionSpeed.normal,
    );
    BarcodeScannerSessionCoordinator.instance.registerActive(
      _scannerController,
    );

    _scanLineCtrl = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _scanLineCtrl.dispose();
    BarcodeScannerSessionCoordinator.instance.disposeIfActive(
      _scannerController,
    );
    super.dispose();
  }

  /// Handles whatever codes the camera or a photo contained. [ifNone] is shown
  /// when there was no code at all.
  Future<void> _handleRawCodes(
    BarcodeCapture? capture, {
    String? ifNone,
  }) async {
    final raws = capture?.barcodes.map((b) => b.rawValue).toList() ?? const [];
    final code = firstProductCode(raws);
    if (code != null) return _handleCode(code);
    final message = raws.isEmpty ? ifNone : context.l10n.scanNoProductNumber;
    if (message == null || message == _status) return;
    setState(() {
      _status = message;
      _statusIsError = true;
    });
  }

  Future<void> _readFromPhoto() async {
    if (_busy) return;
    final l10n = context.l10n;
    setState(() {
      _busy = true;
      _status = null;
    });
    BarcodeCapture? capture;
    try {
      final file = await ImagePicker().pickImage(
        source: ImageSource.gallery,
        requestFullMetadata: false,
      );
      if (file == null) return;
      capture = await _scannerController.analyzeImage(file.path);
    } catch (e) {
      debugPrint('Reading a code from a photo failed: $e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
    if (!mounted) return;
    await _handleRawCodes(capture, ifNone: l10n.scanNoCodeInPhoto);
  }

  Future<void> _handleCode(String code) async {
    if (_busy) return;
    final l10n = context.l10n;

    if (widget.pickCodeOnly) {
      setState(() => _busy = true);
      try {
        await _scannerController.stop();
      } catch (e) {
        if (_isBufferQueueIssue(e)) {
          await _recoverFromBufferIssue();
        }
      }
      if (!mounted) return;
      Navigator.of(context).pop(<String, dynamic>{'barcode': code});
      return;
    }

    setState(() {
      _busy = true;
      _status = l10n.scanFetching;
      _statusIsError = false;
    });

    try {
      await _scannerController.stop();
    } catch (e) {
      if (_isBufferQueueIssue(e)) {
        await _recoverFromBufferIssue();
      }
      if (!mounted) return;
      setState(() {
        _busy = false;
        _status = l10n.scanCameraError;
        _statusIsError = true;
      });
      return;
    }

    try {
      final data = await OpenFoodFactsService.fetchByBarcode(code);
      if (!mounted) return;
      if (data == null) {
        setState(() {
          _busy = false;
          _status = l10n.scanProductNotFound;
          _statusIsError = true;
        });
        try {
          await _scannerController.start();
        } catch (e) {
          if (_isBufferQueueIssue(e)) {
            await _recoverFromBufferIssue();
          }
        }
        return;
      }

      final name = (data['name'] ?? '').toString().trim();
      if (!mounted) return;
      final add = await showDialog<bool>(
        context: context,
        barrierDismissible: false,
        builder: (ctx) {
          const bg = Color(0xFF070B12);
          const gold = AppColors.cyberGold;
          return AlertDialog(
            backgroundColor: bg,
            shape: const RoundedRectangleBorder(
              borderRadius: BorderRadius.zero,
            ),
            title: Text(
              'ADD TO LIBRARY?',
              style: TextStyle(color: gold, fontFamily: 'monospace'),
            ),
            content: Text(
              name.isEmpty
                  ? 'A product was found for this barcode. Add it to your library?'
                  : 'Found: $name\n\nAdd to your library?',
              style: const TextStyle(
                color: Color(0xFFE6EDF3),

                fontSize: 13,
                height: 1.35,
              ),
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(false),
                child: const Text(
                  'CANCEL',
                  style: TextStyle(color: Color(0xFF88CCFF)),
                ),
              ),
              TextButton(
                onPressed: () => Navigator.of(ctx).pop(true),
                child: const Text(
                  'ADD',
                  style: TextStyle(color: gold, fontWeight: FontWeight.w800),
                ),
              ),
            ],
          );
        },
      );
      if (add != true) {
        setState(() {
          _busy = false;
          _status = null;
        });
        try {
          await _scannerController.start();
        } catch (e) {
          if (_isBufferQueueIssue(e)) {
            await _recoverFromBufferIssue();
          }
        }
        return;
      }

      if (!mounted) return;
      Navigator.of(context).pop(<String, dynamic>{'barcode': code, ...data});
    } catch (e) {
      if (_isBufferQueueIssue(e)) {
        debugPrint(
          'DEBUG: [SCANNER] Attempting camera reset due to BufferQueue abandonment.',
        );
        if (mounted) {
          setState(() {
            _busy = false;
            _status = null;
          });
        }
        await _recoverFromBufferIssue();
        return;
      }
      if (!mounted) return;
      setState(() {
        _busy = false;
        _status = l10n.scanLookupFailed;
        _statusIsError = true;
      });
      try {
        await _scannerController.start();
      } catch (e2) {
        if (_isBufferQueueIssue(e2)) {
          await _recoverFromBufferIssue();
        }
      }
    }
  }

  Future<void> _onDetectSafe(BarcodeCapture capture) async {
    if (_busy) return;
    try {
      await _handleRawCodes(capture);
    } catch (e, _) {
      if (_isBufferQueueIssue(e)) {
        await _recoverFromBufferIssue();
      }
    }
  }

  void _onDetectError(Object error, StackTrace stackTrace) {
    if (_isBufferQueueIssue(error)) {
      unawaited(_recoverFromBufferIssue());
    }
  }

  @override
  Widget build(BuildContext context) {
    const bg = Color(0xFF070B12);
    const cyan = Color(0xFF00E5E8);
    const gold = AppColors.cyberGold;
    const ruby = Color(0xFFE91E63);

    return Scaffold(
      backgroundColor: bg,
      appBar: AppBar(
        title: Text(
          context.l10n.scanTitle,
          style: const TextStyle(letterSpacing: 1.1),
        ),
        actions: [
          IconButton(
            tooltip: context.l10n.scanFromPhoto,
            onPressed: _busy ? null : _readFromPhoto,
            icon: const Icon(Icons.photo_library),
            color: cyan,
          ),
          IconButton(
            tooltip: context.l10n.scanTorch,
            onPressed: _busy ? null : () => _scannerController.toggleTorch(),
            icon: const Icon(Icons.flash_on),
            color: gold,
          ),
          IconButton(
            tooltip: context.l10n.scanFlipCamera,
            onPressed: _busy ? null : () => _scannerController.switchCamera(),
            icon: const Icon(Icons.cameraswitch),
            color: cyan,
          ),
        ],
      ),
      body: Stack(
        children: [
          MobileScanner(
            key: ValueKey(_surfaceGeneration),
            controller: _scannerController,
            onDetect: (capture) => unawaited(_onDetectSafe(capture)),
            onDetectError: _onDetectError,
          ),
          // Frame + scanning line
          Center(
            child: AspectRatio(
              aspectRatio: 1,
              child: Container(
                margin: const EdgeInsets.all(22),
                decoration: BoxDecoration(
                  border: Border.all(color: cyan, width: 2),
                  boxShadow: const [
                    BoxShadow(
                      color: Color(0xFF314453),
                      blurRadius: 18,
                      spreadRadius: 2,
                    ),
                  ],
                ),
                child: AnimatedBuilder(
                  animation: _scanLineCtrl,
                  builder: (context, _) {
                    final t = _scanLineCtrl.value;
                    return Stack(
                      children: [
                        Positioned(
                          left: 0,
                          right: 0,
                          top:
                              (t * 0.92) *
                              (MediaQuery.of(context).size.width * 0.7),
                          child: Container(
                            height: 2,
                            decoration: const BoxDecoration(
                              gradient: LinearGradient(
                                colors: [
                                  Color(0x0000F3FF),
                                  Color(0xFF00E5E8),
                                  Color(0x00FFD700),
                                ],
                              ),
                              boxShadow: [
                                BoxShadow(
                                  color: Color(0x5500F3FF),
                                  blurRadius: 10,
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ),
            ),
          ),
          // Bottom status
          Align(
            alignment: Alignment.bottomCenter,
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.all(14),
              decoration: const BoxDecoration(
                color: Color(0xAA050510),
                border: Border(
                  top: BorderSide(color: Color(0xFF314453), width: 1),
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    _busy ? Icons.downloading : Icons.qr_code_2,
                    color: _busy ? gold : cyan,
                    size: 18,
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      _status ?? context.l10n.scanHint,
                      style: TextStyle(
                        color: _status != null && _statusIsError ? ruby : cyan,

                        fontSize: 12,
                        height: 1.35,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (_busy)
            const Positioned.fill(
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(color: Color(0x66050510)),
                  child: Center(child: CircularProgressIndicator()),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
