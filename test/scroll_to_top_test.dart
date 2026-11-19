import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hue_quito/widgets/scroll_to_top.dart';

void main() {
  testWidgets('el botón aparece al bajar y lleva de vuelta arriba', (tester) async {
    final controller = ScrollController();
    await tester.pumpWidget(ProviderScope(
      child: MaterialApp(
        home: Scaffold(
          body: ScrollToTopWrapper(
            threshold: 500,
            child: ListView.builder(
              controller: controller,
              itemCount: 200,
              itemBuilder: (_, i) => SizedBox(height: 60, child: Text('Fila $i')),
            ),
          ),
        ),
      ),
    ));

    AnimatedScale scale() => tester.widget<AnimatedScale>(find.ancestor(
          of: find.byKey(const ValueKey('scroll_to_top_button')),
          matching: find.byType(AnimatedScale),
        ));

    expect(scale().scale, 0);

    await tester.drag(find.byType(ListView), const Offset(0, -2000));
    await tester.pumpAndSettle();
    expect(controller.offset, greaterThan(500));
    expect(scale().scale, 1);

    await tester.tap(find.byKey(const ValueKey('scroll_to_top_button')));
    await tester.pumpAndSettle();
    expect(controller.offset, 0);
    expect(scale().scale, 0);
  });

  testWidgets('las listas horizontales no lo activan', (tester) async {
    await tester.pumpWidget(ProviderScope(
      child: MaterialApp(
        home: Scaffold(
          body: ScrollToTopWrapper(
            threshold: 300,
            child: ListView(
              scrollDirection: Axis.horizontal,
              children: [for (var i = 0; i < 50; i++) SizedBox(width: 100, child: Text('C$i'))],
            ),
          ),
        ),
      ),
    ));
    await tester.drag(find.byType(ListView), const Offset(-2000, 0));
    await tester.pumpAndSettle();
    final s = tester.widget<AnimatedScale>(find.ancestor(
      of: find.byKey(const ValueKey('scroll_to_top_button')),
      matching: find.byType(AnimatedScale),
    ));
    expect(s.scale, 0);
  });
}
