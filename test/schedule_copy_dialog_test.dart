import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hue_quito/widgets/schedule_copy_dialog.dart';

Future<List<String>?> _open(WidgetTester tester, String day, Future<void> Function() actions) async {
  List<String>? result;
  await tester.pumpWidget(MaterialApp(
    home: Builder(
      builder: (context) => ElevatedButton(
        onPressed: () async => result = await showScheduleCopyDialog(context, fromDay: day, value: '08:00 - 18:00'),
        child: const Text('abrir'),
      ),
    ),
  ));
  await tester.tap(find.text('abrir'));
  await tester.pumpAndSettle();
  await actions();
  await tester.pumpAndSettle();
  return result;
}

void main() {
  testWidgets('desde el lunes propone martes a viernes', (tester) async {
    final r = await _open(tester, 'Lunes', () async {
      expect(find.text('Copiar el horario del Lunes'), findsOneWidget);
      await tester.tap(find.text('Copiar a 4 días'));
    });
    expect(r, ['Martes', 'Miércoles', 'Jueves', 'Viernes']);
  });

  testWidgets('desde el sábado propone el domingo y "Todos" incluye el resto', (tester) async {
    final r = await _open(tester, 'Sábado', () async {
      expect(find.text('Copiar a 1 día'), findsOneWidget);
      await tester.tap(find.text('Todos'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Copiar a 6 días'));
    });
    expect(r, ['Lunes', 'Martes', 'Miércoles', 'Jueves', 'Viernes', 'Domingo']);
  });

  testWidgets('cancelar no copia nada', (tester) async {
    final r = await _open(tester, 'Martes', () async => tester.tap(find.text('Cancelar')));
    expect(r, isNull);
  });
}
