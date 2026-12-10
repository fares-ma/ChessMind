import 'dart:ui' as ui;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';

import '../platform/platform_compat.dart';

enum ShareCardOutcome { sharedNative, copiedFallback, failed }

/// Captures a widget wrapped in a [RepaintBoundary] to crisp PNG bytes and
/// shares it natively on Android via FileProvider (`ACTION_SEND`), falling back
/// cleanly to clipboard copy on desktop/web/tests.
class ShareCardService {
  const ShareCardService._();

  static const MethodChannel _channel =
      MethodChannel('com.chessmind.chessmind/share');

  static Future<Uint8List?> capturePngBytes(
    GlobalKey boundaryKey, {
    double pixelRatio = 2.5,
  }) async {
    try {
      final boundary = boundaryKey.currentContext?.findRenderObject()
          as RenderRepaintBoundary?;
      if (boundary == null) return null;
      final image = await boundary.toImage(pixelRatio: pixelRatio);
      try {
        final byteData = await image.toByteData(format: ui.ImageByteFormat.png);
        return byteData?.buffer.asUint8List();
      } finally {
        image.dispose();
      }
    } catch (_) {
      return null;
    }
  }

  static Future<ShareCardOutcome> shareWidgetAsPng({
    required GlobalKey boundaryKey,
    required String fileName,
    required String fallbackText,
    double pixelRatio = 2.5,
  }) async {
    final pngBytes = await capturePngBytes(boundaryKey, pixelRatio: pixelRatio);
    if (pngBytes == null || pngBytes.isEmpty) {
      if (fallbackText.trim().isNotEmpty) {
        await Clipboard.setData(ClipboardData(text: fallbackText));
        return ShareCardOutcome.copiedFallback;
      }
      return ShareCardOutcome.failed;
    }

    if (!kIsWeb && (isAndroidPlatform || isIosPlatform) && !isFlutterTestEnv) {
      try {
        final ok = await _channel.invokeMethod<bool>('sharePng', {
          'bytes': pngBytes,
          'fileName': fileName,
          'text': fallbackText,
        });
        if (ok == true) {
          return ShareCardOutcome.sharedNative;
        }
      } catch (_) {}
    }

    await Clipboard.setData(ClipboardData(text: fallbackText));
    return ShareCardOutcome.copiedFallback;
  }
}
