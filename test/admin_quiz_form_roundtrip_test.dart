import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hue_quito/models/gastronomic_profile.dart';
import 'package:hue_quito/models/quiz_seed_bank.dart';
import 'package:hue_quito/screens/admin/admin_quiz_screen.dart';

void main() {
  // Abrir una pregunta en el editor y guardarla sin tocar nada no debe cambiar ningún dato.
  for (final original in quizSeedBankV2) {
    testWidgets('guardar sin cambios conserva ${original.id} (${quizTypeToString(original.type)})', (tester) async {
      tester.view.physicalSize = const Size(1000, 3200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);

      QuizQuestion? saved;
      await tester.pumpWidget(MaterialApp(
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: ElevatedButton(
                onPressed: () => showModalBottomSheet(
                  context: context,
                  isScrollControlled: true,
                  builder: (_) => QuizQuestionForm(
                    question: original,
                    nextOrder: 99,
                    allQuestions: quizSeedBankV2,
                    onSave: (q) async => saved = q,
                  ),
                ),
                child: const Text('abrir'),
              ),
            ),
          ),
        ),
      ));
      await tester.tap(find.text('abrir'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Guardar'));
      await tester.pumpAndSettle();

      expect(saved, isNotNull);
      expect(saved!.toMap(), original.toMap());
    });
  }
}
