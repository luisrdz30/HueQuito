import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hue_quito/models/quito_zones.dart';

void main() {
  final seed = jsonDecode(File('assets/seed/huecas_reales.json').readAsStringSync()) as List;

  test('las huecas reales no tienen dueño ni premios y sí menú de 5 a 10 platos', () {
    expect(seed.length, greaterThanOrEqualTo(10));
    for (final h in seed.cast<Map>()) {
      expect(h['ownerId'], '', reason: h['name']);
      expect((h['loyaltyCard'] as Map).isEmpty, isTrue, reason: h['name']);
      final menu = h['menuItems'] as List;
      expect(menu.length, inInclusiveRange(5, 10), reason: h['name']);
      expect(normalizeQuitoZone(h['sector']), isNotNull, reason: h['name']);
      for (final d in menu.cast<Map>()) {
        expect((d['price'] as num) > 0, isTrue, reason: '${h['name']} ${d['name']}');
        expect((d['name'] as Map)['en'], isNotEmpty);
      }
    }
  });

  test('cada foto del archivo existe en web/seed', () {
    final faltan = <String>[];
    for (final h in seed.cast<Map>()) {
      final urls = [...(h['images'] as List), for (final d in h['menuItems'] as List) (d as Map)['imageUrl']];
      for (final u in urls.whereType<String>().where((u) => u.isNotEmpty)) {
        final path = 'web/${u.split('.web.app/').last}';
        if (!File(path).existsSync()) faltan.add(path);
      }
    }
    expect(faltan, isEmpty);
  });
}
