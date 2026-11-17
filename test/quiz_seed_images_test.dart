import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hue_quito/models/quiz_seed_bank.dart';

void main() {
  test('cada pregunta y opción del banco semilla tiene su foto existe en assets', () {
    final faltan = <String>[];
    for (final q in quizSeedBankV2) {
      expect(q.imageUrl, isNotEmpty, reason: '${q.id} sin foto arriba');
      if (!File(q.imageUrl).existsSync()) faltan.add(q.imageUrl);
      for (final o in q.options) {
        final url = o.imageUrl;
        if (url != null && url.startsWith('assets/') && !File(url).existsSync()) faltan.add(url);
      }
    }
    expect(faltan, isEmpty);
  });
}
