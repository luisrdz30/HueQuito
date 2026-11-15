import 'package:flutter_test/flutter_test.dart';
import 'package:hue_quito/models/gastronomic_profile.dart';
import 'package:hue_quito/models/quiz_seed_bank.dart';
import 'package:hue_quito/services/quiz_simulator.dart';

void main() {
  test('con 10 000 quizzes al azar, cada perfil gana entre 8 % y 30 % de las veces', () {
    final result = QuizSimulator.simulate(quizSeedBankV2, runs: 10000);
    for (final id in quizProfileIds) {
      // ignore: avoid_print
      print('${id.padRight(11)} ${(result.share(id) * 100).toStringAsFixed(1)} %');
    }
    expect(result.outOfRange, isEmpty);
  });

  test('el banco inicial tiene 15 preguntas válidas', () {
    expect(quizSeedBankV2.length, 15);
    final ids = quizProfileIds.toSet();
    for (final q in quizSeedBankV2) {
      expect(q.options, isNotEmpty, reason: q.titleEs);
      expect(q.titleEn, isNotEmpty);
      for (final o in q.options) {
        expect(o.textEn, isNotEmpty, reason: o.textEs);
        expect(ids.containsAll(o.weights.keys), isTrue, reason: o.textEs);
        expect(o.weights.values.every((w) => w >= 0 && w <= 3), isTrue);
      }
    }
    expect(quizSeedBankV2.where((q) => q.isConditional).length, 4);
    expect(quizSeedBankV2.where((q) => q.pool == 'extra').length, 2);
  });
}
