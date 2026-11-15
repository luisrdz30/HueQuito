import 'dart:math';

import 'package:hue_quito/models/gastronomic_profile.dart';
import 'package:hue_quito/services/quiz_scoring_service.dart';

/// Resultado de simular muchos quizzes con respuestas al azar.
class QuizSimulationResult {
  final int runs;

  /// Cuántas veces ganó cada perfil.
  final Map<String, int> wins;

  /// Rango aceptable de victorias por perfil (8 % a 30 %).
  static const double minShare = 0.08;
  static const double maxShare = 0.30;

  const QuizSimulationResult({required this.runs, required this.wins});

  double share(String profile) => runs == 0 ? 0 : (wins[profile] ?? 0) / runs;

  /// Perfiles que quedan fuera del rango 8-30 %.
  List<String> get outOfRange =>
      quizProfileIds.where((p) => share(p) < minShare || share(p) > maxShare).toList();

  bool get isBalanced => outOfRange.isEmpty;
}

/// Simula quizzes completos (sorteo de preguntas, respuestas al azar y ramas condicionales)
/// para ver si todos los perfiles se pueden obtener y si alguno sale demasiado o muy poco.
class QuizSimulator {
  QuizSimulator._();

  static QuizAnswer _randomAnswer(QuizQuestion q, Random rnd) {
    switch (q.type) {
      case QuizQuestionType.slider:
        final min = q.slider?.min ?? 0, max = q.slider?.max ?? 3;
        return QuizAnswer(questionId: q.id, sliderValue: min + rnd.nextInt(max - min + 1));
      case QuizQuestionType.multi:
        final ids = q.options.map((o) => o.id).toList()..shuffle(rnd);
        return QuizAnswer(questionId: q.id, optionIds: ids.take(1 + rnd.nextInt(min(2, ids.length))).toList());
      default:
        return QuizAnswer(questionId: q.id, optionIds: [q.options[rnd.nextInt(q.options.length)].id]);
    }
  }

  /// Corre un quiz completo y devuelve sus respuestas.
  static List<QuizAnswer> runOnce(List<QuizQuestion> questions, Random rnd) {
    final queue = QuizScoringService.selectCoreQuestions(questions, random: rnd)
        .where((q) => q.options.isNotEmpty || q.type == QuizQuestionType.slider)
        .toList();
    final answers = <QuizAnswer>[];
    var branches = 0;
    for (var i = 0; i < queue.length; i++) {
      answers.add(_randomAnswer(queue[i], rnd));
      final add = QuizScoringService.branchesToAdd(
        allQuestions: questions,
        answers: answers,
        alreadyQueued: queue.map((q) => q.id).toSet(),
        alreadyAddedBranches: branches,
      );
      branches += add.length;
      queue.insertAll(i + 1, add);
    }
    return answers;
  }

  static QuizSimulationResult simulate(List<QuizQuestion> questions, {int runs = 10000, int seed = 42}) {
    final rnd = Random(seed);
    final wins = {for (final id in quizProfileIds) id: 0};
    for (var r = 0; r < runs; r++) {
      final answers = runOnce(questions, rnd);
      final winner = QuizScoringService.compute(questions, answers).principal;
      wins[winner] = (wins[winner] ?? 0) + 1;
    }
    return QuizSimulationResult(runs: runs, wins: wins);
  }
}
