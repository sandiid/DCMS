import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:dcms/features/chargers/domain/qr_label_document.dart';

QrChargerLabel sample(int index) => QrChargerLabel(
      id: '00000000-0000-4000-8000-${index.toRadixString(16).padLeft(12, '0')}',
      assetCode: 'CHG-${(index + 1).toString().padLeft(4, '0')}',
    );

void main() {
  test('One to eighteen labels stay on a single A4 sheet', () {
    for (final count in [1, 5, 18]) {
      final sheets = QrLabelDocument.pagesFor(
        [for (var i = 0; i < count; i++) sample(i)],
      );
      expect(sheets.length, 1);
      expect(sheets.first.length, count);
    }
  });

  test('Nineteen labels paginate as 18 + 1', () {
    final labels = [for (var i = 0; i < 19; i++) sample(i)];
    final sheets = QrLabelDocument.pagesFor(labels);
    expect(sheets.length, 2);
    expect(sheets[0].length, 18);
    expect(sheets[1].length, 1);
    expect(sheets.expand((page) => page).toList(), orderedEquals(labels));
  });

  test('Thirty-seven labels paginate as 18 + 18 + 1', () {
    final sheets = QrLabelDocument.pagesFor(
      [for (var i = 0; i < 37; i++) sample(i)],
    );
    expect(sheets.map((e) => e.length).toList(), [18, 18, 1]);
  });

  test('Printed QR payload matches DCMS scanner payload', () {
    expect(sample(0).qrData, 'dcms:charger:00000000-0000-4000-8000-000000000000');
  });

  test('Empty and duplicate selection is rejected', () {
    expect(() => QrLabelDocument.pagesFor([]), throwsArgumentError);
    expect(
      () => QrLabelDocument.pagesFor([sample(0), sample(0)]),
      throwsArgumentError,
    );
  });

  test('A4 grid geometry fits within paper dimensions', () {
    const usedWidth = 2 * QrLabelDocument.marginHorizontalMm +
        QrLabelDocument.columns * QrLabelDocument.labelWidthMm +
        (QrLabelDocument.columns - 1) * QrLabelDocument.horizontalGapMm;
    const usedHeight = 2 * QrLabelDocument.marginVerticalMm +
        QrLabelDocument.rows * QrLabelDocument.labelHeightMm +
        (QrLabelDocument.rows - 1) * QrLabelDocument.verticalGapMm;
    expect(usedWidth, lessThanOrEqualTo(210));
    expect(usedHeight, lessThanOrEqualTo(297));
    expect(QrLabelDocument.labelsPerPage, 18);
  });

  test('A generated sheet has a PDF header', () async {
    final bytes = await QrLabelDocument.generate([sample(0), sample(1)]);
    expect(utf8.decode(bytes.take(5).toList()), '%PDF-');
    expect(bytes.length, greaterThan(500));
  });
}
