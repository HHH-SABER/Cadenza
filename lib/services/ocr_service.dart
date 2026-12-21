import 'dart:io';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';

/// Orders located OCR lines the way a reader sees them.
///
/// Lines are clustered into visual rows (so a two-column bill row keeps its
/// label in front of its amount even when the amount sits a few pixels
/// higher), rows are ordered top to bottom and each row left to right.
List<String> sortLocatedOcrLines(
  List<({double top, double bottom, double left, String text})> located,
) {
  if (located.isEmpty) return const <String>[];

  final byTop = [...located]..sort((a, b) => a.top.compareTo(b.top));

  final rows = <_VisualRow>[];
  for (final item in byTop) {
    final height = (item.bottom - item.top).abs();
    final centerY = (item.top + item.bottom) / 2;
    if (rows.isNotEmpty && rows.last.accepts(item, centerY, height)) {
      rows.last.add(item, centerY, height);
    } else {
      rows.add(_VisualRow(item, centerY, height));
    }
  }

  final ordered = <String>[];
  for (final row in [...rows]..sort((a, b) => a.minTop.compareTo(b.minTop))) {
    final rowItems = [...row.items]..sort((a, b) => a.left.compareTo(b.left));
    for (final item in rowItems) {
      ordered.add(item.text);
    }
  }
  return ordered;
}

class _VisualRow {
  _VisualRow(
    ({double top, double bottom, double left, String text}) item,
    double centerY,
    double height,
  ) : items = [item],
      minTop = item.top,
      _centerYSum = centerY,
      _heightSum = height;

  final List<({double top, double bottom, double left, String text})> items;
  double minTop;
  double _centerYSum;
  double _heightSum;

  double get avgCenterY => _centerYSum / items.length;

  double get avgHeight => _heightSum / items.length;

  bool accepts(
    ({double top, double bottom, double left, String text}) item,
    double centerY,
    double height,
  ) {
    final tolerance = max(avgHeight, height);
    if (tolerance > 0 && (centerY - avgCenterY).abs() <= tolerance * 0.45) {
      return true;
    }
    return (item.top - minTop).abs() <= 4.0;
  }

  void add(
    ({double top, double bottom, double left, String text}) item,
    double centerY,
    double height,
  ) {
    items.add(item);
    _centerYSum += centerY;
    _heightSum += height;
    minTop = min(minTop, item.top);
  }
}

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
        final located =
            <({double top, double bottom, double left, String text})>[];
        for (final block in result.blocks) {
          for (final line in block.lines) {
            final text = line.text.trim();
            if (text.isEmpty) continue;
            final box = line.boundingBox;
            located.add((
              top: box.top,
              bottom: box.bottom,
              left: box.left,
              text: text,
            ));
          }
        }
        return sortLocatedOcrLines(located);
      } finally {
        await recognizer.close();
      }
    }
    return const <String>[];
  }
}
