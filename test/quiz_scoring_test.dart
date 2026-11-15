import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:hue_quito/models/gastronomic_profile.dart';
import 'package:hue_quito/services/quiz_scoring_service.dart';

QuizOption _opt(String id, Map<String, num> weights, {Map<String, dynamic>? tags}) =>
    QuizOption(id: id, textEs: id, textEn: id, emoji: '🍽️', weights: weights, tags: tags);

QuizQuestion _q(
  String id,
  List<QuizOption> options, {
  int order = 1,
  QuizQuestionType type = QuizQuestionType.single,
  QuizShowIf? showIf,
  String pool = 'core',
  QuizSliderConfig? slider,
}) =>
    QuizQuestion(
      id: id,
      order: order,
      titleEs: id,
      titleEn: id,
      imageUrl: '',
      options: options,
      type: type,
      showIf: showIf,
      pool: pool,
      slider: slider,
    );

QuizAnswer _a(String q, String option) => QuizAnswer(questionId: q, optionIds: [option]);

void main() {
  group('Normalización', () {
    test('los porcentajes suman 1', () {
      final qs = [
        _q('q1', [_opt('a', {'sopero': 2, 'aventurero': 1})]),
        _q('q2', [_opt('a', {'sopero': 1})]),
      ];
      final r = QuizScoringService.compute(qs, [_a('q1', 'a'), _a('q2', 'a')]);
      expect(r.shares.values.reduce((a, b) => a + b), closeTo(1, 1e-9));
      expect(r.shares['sopero'], closeTo(0.75, 1e-9));
      expect(r.shares['aventurero'], closeTo(0.25, 1e-9));
      expect(r.principal, 'sopero');
    });

    test('sin puntos sale callejero', () {
      final r = QuizScoringService.compute([], []);
      expect(r.principal, 'callejero');
      expect(r.shares['callejero'], 1);
      expect(r.secundario, isNull);
    });
  });

  group('Desempate', () {
    test('gana el que sumó en la última pregunta respondida', () {
      final qs = [
        _q('q1', [_opt('a', {'sopero': 1})]),
        _q('q2', [_opt('a', {'carnivoro': 1})]),
      ];
      expect(QuizScoringService.compute(qs, [_a('q1', 'a'), _a('q2', 'a')]).principal, 'carnivoro');
      expect(QuizScoringService.compute(qs, [_a('q2', 'a'), _a('q1', 'a')]).principal, 'sopero');
    });

    test('si la última también empata, gana el primero de la lista', () {
      final qs = [
        _q('q1', [_opt('a', {'aventurero': 1, 'sopero': 1})]),
      ];
      // En la lista oficial sopero va antes que aventurero
      expect(QuizScoringService.compute(qs, [_a('q1', 'a')]).principal, 'sopero');
    });
  });

  group('Secundario', () {
    final qs = [
      _q('q1', [
        _opt('a', {'sopero': 3, 'aventurero': 2}),
        _opt('b', {'sopero': 3, 'aventurero': 1}),
      ]),
    ];

    test('cuenta si tiene al menos 60% del principal', () {
      final r = QuizScoringService.compute(qs, [_a('q1', 'a')]);
      expect(r.principal, 'sopero');
      expect(r.secundario, 'aventurero');
    });

    test('no cuenta si queda por debajo del 60%', () {
      final r = QuizScoringService.compute(qs, [_a('q1', 'b')]);
      expect(r.principal, 'sopero');
      expect(r.secundario, isNull);
    });
  });

  group('Tipos de pregunta y atributos', () {
    test('en multi cada opción suma la mitad', () {
      final q = _q('m', [_opt('a', {'aventurero': 2}), _opt('b', {'sopero': 2})], type: QuizQuestionType.multi);
      final raw = QuizScoringService.rawScores([q], [const QuizAnswer(questionId: 'm', optionIds: ['a', 'b'])]);
      expect(raw['aventurero'], 1);
      expect(raw['sopero'], 1);
    });

    test('el slider guarda el picante y usa la opción de ese valor', () {
      final q = _q(
        'aji',
        [_opt('0', {}), _opt('1', {}), _opt('2', {}), _opt('3', {'aventurero': 1})],
        type: QuizQuestionType.slider,
        slider: const QuizSliderConfig(min: 0, max: 3, attribute: 'picante'),
      );
      final r3 = QuizScoringService.compute([q], [const QuizAnswer(questionId: 'aji', sliderValue: 3)]);
      expect(r3.picante, 3);
      expect(r3.principal, 'aventurero');
      final r1 = QuizScoringService.compute([q], [const QuizAnswer(questionId: 'aji', sliderValue: 1)]);
      expect(r1.picante, 1);
      expect(r1.raw['aventurero'], 0);
    });

    test('ambiente y horario salen por moda; con empate, el más reciente', () {
      final qs = [
        _q('q1', [_opt('a', {'sopero': 1}, tags: {'ambiente': 'mercado', 'horario': 'desayuno'})]),
        _q('q2', [_opt('a', {'sopero': 1}, tags: {'ambiente': 'barrio'})]),
        _q('q3', [_opt('a', {'sopero': 1}, tags: {'ambiente': 'mercado', 'horario': 'noche', 'presupuesto': 1})]),
      ];
      final r = QuizScoringService.compute(qs, [_a('q1', 'a'), _a('q2', 'a'), _a('q3', 'a')]);
      expect(r.ambiente, 'mercado');
      expect(r.horario, 'noche');
      expect(r.presupuesto, 1);
    });
  });

  group('Preguntas condicionales (showIf)', () {
    final base = [
      _q('q1', [_opt('a', {'aventurero': 2}), _opt('b', {'sopero': 3})], order: 1),
      _q('q2', [_opt('a', {'sopero': 1})], order: 2),
      _q('q3', [_opt('a', {'aventurero': 1})], order: 3),
    ];
    final rama = _q(
      'rama',
      [_opt('a', {'aventurero': 1})],
      order: 12,
      showIf: const QuizShowIf(profile: 'aventurero', minShare: 0.3),
    );

    test('aparece cuando el perfil llega al porcentaje', () {
      final all = [...base, rama];
      final add = QuizScoringService.branchesToAdd(
        allQuestions: all,
        answers: [_a('q1', 'a'), _a('q2', 'a'), _a('q3', 'a')], // aventurero 3/4
        alreadyQueued: {'q1', 'q2', 'q3'},
      );
      expect(add.map((q) => q.id), ['rama']);
    });

    test('espera a la tercera respuesta: con menos, cualquier perfil pasa el porcentaje', () {
      final add = QuizScoringService.branchesToAdd(
        allQuestions: [...base, rama],
        answers: [_a('q1', 'a'), _a('q2', 'a')],
        alreadyQueued: {'q1', 'q2', 'q3'},
      );
      expect(add, isEmpty);
    });

    test('no aparece si el perfil no llega', () {
      final all = [...base, rama];
      final add = QuizScoringService.branchesToAdd(
        allQuestions: all,
        answers: [_a('q1', 'b'), _a('q2', 'a'), _a('q3', 'a')], // aventurero 1/5
        alreadyQueued: {'q1', 'q2', 'q3'},
      );
      expect(add, isEmpty);
    });

    test('no se agregan más de 2 ramas ni se repiten', () {
      final ramas = [
        for (var i = 0; i < 4; i++)
          _q('r$i', [_opt('a', {'sopero': 1})],
              order: 20 + i, showIf: const QuizShowIf(profile: 'sopero', minShare: 0.1)),
      ];
      final all = [...base, ...ramas];
      final answers = [_a('q1', 'b'), _a('q2', 'a'), _a('q3', 'a')];
      final first = QuizScoringService.branchesToAdd(allQuestions: all, answers: answers, alreadyQueued: {'q1', 'q2', 'q3'});
      expect(first.length, 2);
      final again = QuizScoringService.branchesToAdd(
        allQuestions: all,
        answers: answers,
        alreadyQueued: {'q1', 'q2', 'q3', ...first.map((q) => q.id)},
        alreadyAddedBranches: 2,
      );
      expect(again, isEmpty);
    });

    test('sin respuestas todavía no se muestra ninguna rama', () {
      expect(QuizScoringService.shouldShow(rama, const {}), isFalse);
    });
  });

  group('Compatibilidad con preguntas viejas', () {
    test('una opción con profileId se lee como weights {perfil: 1}', () {
      final q = QuizQuestion.fromMap({
        'order': 2,
        'titleEs': 'Pregunta vieja',
        'titleEn': 'Old question',
        'imageUrl': 'https://example.com/a.jpg',
        'options': [
          {'id': 'o1', 'textEs': 'Hornado', 'textEn': 'Roast pork', 'profileId': 'carnivoro', 'emoji': '🍖'},
        ],
      }, 'doc1');
      expect(q.titleEs, 'Pregunta vieja');
      expect(q.type, QuizQuestionType.single);
      expect(q.pool, 'core');
      expect(q.active, isTrue);
      expect(q.options.first.weights, {'carnivoro': 1.0});
      expect(q.options.first.textEs, 'Hornado');
      expect(q.options.first.profileId, 'carnivoro');
    });

    test('el formato nuevo ida y vuelta conserva tipo, pesos, tags y condición', () {
      final original = _q(
        'q',
        [_opt('a', {'sopero': 2, 'aventurero': 1}, tags: {'horario': 'desayuno'})],
        type: QuizQuestionType.imageChoice,
        showIf: const QuizShowIf(profile: 'dulcero', minShare: 0.3),
        pool: 'extra',
      );
      final back = QuizQuestion.fromMap(original.toMap(), 'q');
      expect(back.type, QuizQuestionType.imageChoice);
      expect(back.pool, 'extra');
      expect(back.showIf!.profile, 'dulcero');
      expect(back.showIf!.minShare, 0.3);
      expect(back.options.first.weights, {'sopero': 2.0, 'aventurero': 1.0});
      expect(back.options.first.tags['horario'], 'desayuno');
      expect(back.options.first.profileId, 'sopero');
    });

    test('las preguntas por defecto se leen sin perder su perfil', () {
      for (final q in defaultQuizQuestions) {
        final back = QuizQuestion.fromMap(q.toMap(), q.id);
        for (var i = 0; i < q.options.length; i++) {
          expect(back.options[i].profileId, q.options[i].profileId);
        }
      }
    });
  });

  group('Sorteo de preguntas', () {
    test('con más de 8 core siempre hay una de ají, una de ambiente y una de horario', () {
      final qs = <QuizQuestion>[
        _q('aji', [_opt('a', {'sopero': 1})], type: QuizQuestionType.slider, order: 1),
        _q('amb', [_opt('a', {'sopero': 1}, tags: {'ambiente': 'mercado'})], order: 2),
        _q('hor', [_opt('a', {'sopero': 1}, tags: {'horario': 'noche'})], order: 3),
        for (var i = 0; i < 9; i++) _q('n$i', [_opt('a', {'sopero': 1})], order: 10 + i),
        _q('extra', [_opt('a', {'sopero': 1})], pool: 'extra', order: 30),
      ];
      for (var seed = 0; seed < 50; seed++) {
        final chosen = QuizScoringService.selectCoreQuestions(qs, random: Random(seed));
        final ids = chosen.map((q) => q.id).toSet();
        expect(chosen.length, 8);
        expect(ids.containsAll(['aji', 'amb', 'hor']), isTrue, reason: 'semilla $seed');
        expect(ids.contains('extra'), isFalse);
        // Respetan su orden configurado
        expect(chosen.map((q) => q.order).toList(), [...chosen.map((q) => q.order)]..sort());
      }
    });

    test('con menos de 8 core se completa con extras y nunca con condicionales', () {
      final qs = [
        for (var i = 0; i < 5; i++) _q('c$i', [_opt('a', {'sopero': 1})], order: i),
        for (var i = 0; i < 2; i++) _q('e$i', [_opt('a', {'sopero': 1})], pool: 'extra', order: 10 + i),
        _q('rama', [_opt('a', {'sopero': 1})], showIf: const QuizShowIf(profile: 'sopero', minShare: 0.3)),
      ];
      final chosen = QuizScoringService.selectCoreQuestions(qs, random: Random(1));
      expect(chosen.length, 7);
      expect(chosen.any((q) => q.id == 'rama'), isFalse);
    });
  });
}
