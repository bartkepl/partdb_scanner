import 'dart:math';
import 'package:flutter_test/flutter_test.dart';
import 'package:partdb_scanner/models/amount.dart';
import 'package:partdb_scanner/models/part.dart';
import 'package:partdb_scanner/services/api_service.dart';
import 'package:partdb_scanner/services/ipn_generator.dart';

/// Shape of a part as returned by Part-DB 2.x `/api/parts` (JSON-LD).
Map<String, dynamic> samplePart({
  dynamic minamount = 10,
  List<Map<String, dynamic>>? lots,
  List<Map<String, dynamic>>? parameters,
}) =>
    {
      '@id': '/api/parts/1',
      '@type': 'Part',
      'id': 1,
      'name': 'FM24CL16B',
      'ipn': '1234567',
      'minamount': minamount,
      'needs_review': false,
      'lastModified': '2026-09-01T10:00:00+00:00',
      'category': {'@id': '/api/categories/3', 'id': 3, 'name': 'Memory'},
      'manufacturer': {'@id': '/api/manufacturers/2', 'id': 2, 'name': 'INFINEON'},
      'partLots': lots ??
          [
            {
              '@id': '/api/part_lots/1',
              'id': 1,
              'description': 'Reel',
              'comment': '',
              'storage_location': {'@id': '/api/storage_locations/1', 'id': 1, 'name': 'PinkIcBox'},
              'instock_unknown': false,
              'amount': 4,
            },
          ],
      'parameters': parameters ?? [
        {'@id': '/api/parameters/25', '@type': 'Parameter', 'name': 'Interface', 'id': 25},
      ],
    };

void main() {
  group('Part.fromJson', () {
    test('reads minamount (Part-DB field name) and detects low stock', () {
      final p = Part.fromJson(samplePart());
      expect(p.minAmount, 10);
      expect(p.totalStock, 4);
      expect(p.isLowStock, isTrue);
      expect(p.partNumber, '1234567');
      expect(p.category, 'Memory');
      expect(p.manufacturer, 'INFINEON');
      expect(p.partLots.single.locationName, 'PinkIcBox');
      expect(p.partLots.single.locationIri, '/api/storage_locations/1');
    });

    test('keeps fractional amounts', () {
      final p = Part.fromJson(samplePart(lots: [
        {'id': 1, 'amount': 2.5, 'storage_location': null},
        {'id': 2, 'amount': '1.25', 'storage_location': null},
      ]));
      expect(p.totalStock, 3.75);
    });

    test('lot with unknown stock disables the low stock warning', () {
      final p = Part.fromJson(samplePart(lots: [
        {'id': 1, 'amount': 0, 'instock_unknown': true, 'storage_location': null},
      ]));
      expect(p.hasUnknownStock, isTrue);
      expect(p.isLowStock, isFalse);
    });
  });

  group('PartParameter', () {
    test('text parameter is editable via value_text', () {
      final p = PartParameter.fromJson({'id': 1, 'name': 'Package', 'value_text': 'SOT-223'});
      expect(p.value, 'SOT-223');
      expect(p.editableField, 'value_text');
      expect(p.editableValue, 'SOT-223');
    });

    test('typical-only numeric parameter is editable via value_typical', () {
      final p = PartParameter.fromJson(
          {'id': 2, 'name': 'Capacitance', 'value_typical': 100.0, 'unit': 'nF', 'formatted': '100 nF'});
      expect(p.value, '100 nF');
      expect(p.editableField, 'value_typical');
      expect(p.editableValue, '100');
    });

    test('range parameter is read-only', () {
      final p = PartParameter.fromJson({'id': 3, 'name': 'Voltage', 'value_min': 1.8, 'value_max': 5.5});
      expect(p.value, '1.8 ... 5.5');
      expect(p.editableField, isNull);
    });

    test('empty parameter can be filled in as text', () {
      final p = PartParameter.fromJson({'id': 4, 'name': 'Interface'});
      expect(p.editableField, 'value_text');
    });
  });

  group('amount helpers', () {
    test('formatAmount', () {
      expect(formatAmount(12), '12');
      expect(formatAmount(2.5), '2.5');
      expect(formatAmount(0.1 + 0.2), '0.3');
    });

    test('parseAmount accepts comma and rejects negatives', () {
      expect(parseAmount('2,5'), 2.5);
      expect(parseAmount(' 7 '), 7);
      expect(parseAmount('-1'), isNull);
      expect(parseAmount('abc'), isNull);
    });
  });

  test('appendLotNote prepends a dated entry and keeps existing text', () {
    final now = DateTime(2026, 9, 27);
    expect(ApiService.appendLotNote('', 'TME delivery', now: now), '[2026-09-27] TME delivery');
    expect(
      ApiService.appendLotNote('Old note', 'Used in project', now: now),
      '[2026-09-27] Used in project\nOld note',
    );
  });

  group('IpnGenerator', () {
    test('generates unique 7-digit IPNs avoiding existing ones', () {
      final result = IpnGenerator.generate(List.generate(50, (i) => i), {'1000000'}, random: Random(1));
      expect(result.length, 50);
      expect(result.values.toSet().length, 50);
      for (final ipn in result.values) {
        expect(RegExp(r'^\d{7}$').hasMatch(ipn), isTrue);
        expect(ipn, isNot('1000000'));
      }
    });
  });
}
