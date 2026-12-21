import 'package:cadenza/services/ocr_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('sortLocatedOcrLines', () {
    test('keeps the left label before the right amount of one row', () {
      final lines = sortLocatedOcrLines(const [
        (top: 120.0, bottom: 144.0, left: 40.0, text: 'Video Plus'),
        (top: 117.0, bottom: 141.0, left: 520.0, text: '25.00'),
      ]);

      expect(lines, const ['Video Plus', '25.00']);
    });

    test('orders vertically separated lines top to bottom', () {
      final lines = sortLocatedOcrLines(const [
        (top: 300.0, bottom: 320.0, left: 10.0, text: 'Total'),
        (top: 100.0, bottom: 120.0, left: 500.0, text: 'Header'),
        (top: 200.0, bottom: 220.0, left: 300.0, text: 'Middle'),
      ]);

      expect(lines, const ['Header', 'Middle', 'Total']);
    });

    test('returns nothing for no lines', () {
      expect(
        sortLocatedOcrLines(
          const <({double top, double bottom, double left, String text})>[],
        ),
        isEmpty,
      );
    });
  });
}
