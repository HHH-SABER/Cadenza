import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

/// Reads the text of an image on the device.
abstract class OcrService {
  /// Whether this platform can read text out of images at all.
  bool get isSupported;

  /// The text lines of the image at [imagePath], in reading order.
  Future<List<String>> recognizeLines(String imagePath);
}

/// Uses the OCR engine the platform ships with: the built-in Windows engine
/// through a method channel, and ML Kit's bundled Chinese model on Android.
///
/// Nothing leaves the device, so bill screenshots never get uploaded.
class PlatformOcrService implements OcrService {
  const PlatformOcrService();

  static const MethodChannel _windowsChannel = MethodChannel('app.cadenza/ocr');

  @override
  bool get isSupported =>
      !kIsWeb && (Platform.isWindows || Platform.isAndroid);

  @override
  Future<List<String>> recognizeLines(String imagePath) async {
    if (kIsWeb) return const <String>[];
    if (Platform.isWindows) {
      final lines = await _windowsChannel.invokeListMethod<String>(
        'recognizeText',
        <String, Object?>{'path': imagePath},
      );
      return lines ?? const <String>[];
    }
    if (Platform.isAndroid) {
      final recognizer = TextRecognizer(script: TextRecognitionScript.chinese);
      try {
        final result = await recognizer.processImage(
          InputImage.fromFilePath(imagePath),
        );
        // `result.text` keeps ML Kit's block order, which on a long bill list
        // can put a year header between a row's label and its amount. Sort the
        // individual lines by their position so the parser always reads the
        // screenshot top to bottom.
        final located = <({double top, double left, String text})>[];
        for (final block in result.blocks) {
          for (final line in block.lines) {
            final text = line.text.trim();
            if (text.isEmpty) continue;
            final box = line.boundingBox;
            located.add((
              top: box.top,
              left: box.left,
              text: text,
            ));
          }
        }
        located.sort((a, b) {
          final byTop = a.top.compareTo(b.top);
          if (byTop != 0) return byTop;
          return a.left.compareTo(b.left);
        });
        final lines = [for (final line in located) line.text];
        debugPrint('OCR_RAW_COUNT ${lines.length}');
        for (var i = 0; i < lines.length; i++) {
          debugPrint('OCR_RAW[$i] ${lines[i]}');
        }
        return lines;
      } finally {
        await recognizer.close();
      }
    }
    return const <String>[];
  }
}
