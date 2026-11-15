import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hue_quito/models/gastronomic_profile.dart';
import 'package:hue_quito/models/quiz_seed_bank.dart';
import 'package:hue_quito/providers/data_provider.dart';
import 'package:hue_quito/repositories/hueca_repository.dart';
import 'package:hue_quito/screens/preferences_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Opción con más peso de aventurero, para que entre la pregunta condicional de "¿Te animas a...?".
QuizOption _adventurous(QuizQuestion q) {
  final sorted = [...q.options]..sort((a, b) => (b.weights['aventurero'] ?? 0).compareTo(a.weights['aventurero'] ?? 0));
  return sorted.first;
}

Future<QuizQuestion?> _visibleQuestion(WidgetTester tester) async {
  for (final q in quizSeedBankV2) {
    if (find.text(q.titleEs).hitTestable().evaluate().isNotEmpty) return q;
  }
  return null;
}

Hueca _hueca(String id, String name, List<String> tags) => Hueca(
      id: id,
      name: name,
      description: const {'es': ''},
      address: '',
      sector: 'Centro',
      location: const GeoPoint(-0.22, -78.51),
      phone: '',
      schedule: const {},
      mainDish: const {'name': {'es': 'Plato de prueba', 'en': 'Test dish'}},
      loyaltyCard: const {},
      secretSticker: const {},
      menuItems: const [],
      tags: tags,
      priceLevel: '\$',
      rating: 4.5,
      reviewCount: 0,
      images: const [],
      ownerId: '',
      isActive: true,
      metrics: const {},
    );

final _huecas = [
  _hueca('h1', 'La Tripa Mishqui de Doña Rosa', ['Tripa mishqui', 'Mercado']),
  _hueca('h2', 'Heladería San Agustín', ['Helados']),
  _hueca('h3', 'Caldos La Ronda', ['Caldo de 31', 'Sopas']),
];

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('El quiz nuevo se completa con todos sus tipos de pregunta y una rama', (tester) async {
    tester.view.physicalSize = const Size(800 * 3, 1400 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.resetPhysicalSize);

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          quizQuestionsStreamProvider.overrideWith((ref) => Stream.value(quizSeedBankV2)),
          huecasProvider.overrideWith((ref) async => _huecas),
        ],
        child: const MaterialApp(home: PreferencesScreen()),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Paso 1 de 9 • Tu sector'), findsOneWidget);
    await tester.tap(find.text('Continuar al quiz gastronómico'));
    await tester.pumpAndSettle();

    final seen = <QuizQuestionType>{};
    final asked = <String>[];
    for (var step = 0; step < 12; step++) {
      final q = await _visibleQuestion(tester);
      if (q == null) break;
      asked.add(q.id);
      seen.add(q.type);
      switch (q.type) {
        case QuizQuestionType.slider:
          await tester.drag(find.byType(Slider), const Offset(400, 0));
          await tester.pumpAndSettle();
          expect(find.text('¡Con todo, con pepa!').hitTestable(), findsWidgets);
          await tester.tap(find.text('Siguiente'));
        case QuizQuestionType.multi:
          await tester.tap(find.text(q.options[0].textEs));
          await tester.pump();
          await tester.tap(find.text(q.options[1].textEs));
          await tester.pump();
          await tester.tap(find.text('Siguiente'));
        default:
          await tester.tap(find.text(_adventurous(q).textEs).hitTestable());
      }
      await tester.pump();
      await tester.pump(const Duration(seconds: 1));
    }

    // 8 normales + la rama de aventurero
    expect(asked.length, greaterThanOrEqualTo(9));
    expect(asked, contains('seed_q12'));
    expect(seen, containsAll([
      QuizQuestionType.single,
      QuizQuestionType.slider,
      QuizQuestionType.multi,
    ]));
    expect(find.text('Tu perfil gastronómico'), findsOneWidget);
    expect(find.text('El Aventurero'), findsOneWidget);
    expect(find.text('Tu mezcla'), findsOneWidget);
    // Las huecas de aventurero salen primero en el top, con su motivo
    expect(find.text('La Tripa Mishqui de Doña Rosa'), findsOneWidget);
    expect(find.textContaining('Porque eres Aventurero'), findsWidgets);
    expect(find.text('Ver en el mapa'), findsOneWidget);
    expect(find.text('Compartir perfil'), findsOneWidget);

    // Queda guardado en el teléfono para el invitado
    final prefs = await SharedPreferences.getInstance();
    expect(prefs.getString('guest_food_profile'), contains('"principal":"aventurero"'));
    expect(prefs.getString('guest_persona'), 'aventurero');
  });

  testWidgets('Regresar una pregunta no cuenta dos veces la respuesta', (tester) async {
    tester.view.physicalSize = const Size(800 * 3, 1400 * 3);
    tester.view.devicePixelRatio = 3;
    addTearDown(tester.view.resetPhysicalSize);

    // Dos preguntas: la primera da carnívoro o sopero, la segunda siempre sopero
    final qs = [
      QuizQuestion(id: 'a', order: 1, titleEs: 'Primera', titleEn: 'First', imageUrl: '', options: [
        QuizOption(id: 'c', textEs: 'Carne', textEn: 'Meat', emoji: '🍖', weights: {'carnivoro': 3}),
        QuizOption(id: 's', textEs: 'Sopa', textEn: 'Soup', emoji: '🍲', weights: {'sopero': 1}),
      ]),
      QuizQuestion(id: 'b', order: 2, titleEs: 'Segunda', titleEn: 'Second', imageUrl: '', options: [
        QuizOption(id: 's2', textEs: 'Caldo', textEn: 'Broth', emoji: '🍲', weights: {'sopero': 1}),
      ]),
    ];

    await tester.pumpWidget(ProviderScope(
      overrides: [
        quizQuestionsStreamProvider.overrideWith((ref) => Stream.value(qs)),
        huecasProvider.overrideWith((ref) async => _huecas),
      ],
      child: const MaterialApp(home: PreferencesScreen()),
    ));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Continuar al quiz gastronómico'));
    await tester.pumpAndSettle();

    await tester.tap(find.text('Carne'));
    await tester.pumpAndSettle();
    // Regresa y cambia de idea
    await tester.tap(find.byIcon(Icons.arrow_back));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Sopa'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Caldo'));
    // El confeti del resultado sigue animándose: se avanza un rato en vez de esperar a que termine
    await tester.pump(const Duration(seconds: 1));

    // Antes, "Carne" seguía sumando 3 y ganaba carnívoro
    expect(find.text('El Sopero'), findsOneWidget);
  });
}
