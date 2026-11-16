import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:hue_quito/services/hueca_tags_csv.dart';

void main() {
  test('lee el CSV del repo: 18 huecas sin errores', () {
    final text = File('docs/huecas_etiquetas.csv').readAsStringSync();
    final imp = HuecaTagsCsv.parse(text);
    expect(imp.errors, isEmpty);
    expect(imp.rows.length, 18);
    final pretil = imp.rows.firstWhere((r) => r.id == 'hueca_centro_el_pretil');
    expect(pretil.fields['perfil'], containsPair('dulcero', 1.0));
    expect(pretil.fields['perfil'], containsPair('picador', 0.75));
    expect(pretil.fields['perfil'], containsPair('sopero', 0.0));
    expect(pretil.fields['ambiente'], 'cafeteria');
    expect(pretil.fields['horario'], ['desayuno', 'tarde']);
    expect(pretil.fields['picante'], 0);
    expect(pretil.fields['platosEstrella'], ['Café de esencia con humita', 'Mistelas']);
  });

  test('acepta lo copiado desde Excel (tabulaciones) y decimales con punto', () {
    const text = 'id\tnombre\tsopero\tcarnivoro\tpicante\n'
        'h1\tUno\t1\t0.5\t2\n';
    final imp = HuecaTagsCsv.parse(text);
    expect(imp.errors, isEmpty);
    expect(imp.rows.single.fields['perfil'], containsPair('carnivoro', 0.5));
    expect(imp.rows.single.fields['picante'], 2);
  });

  test('marca valores fuera de rango y no los escribe', () {
    const text = 'id;nombre;sopero;picante;ambiente;horario;presupuesto\n'
        'h1;Uno;2;5;playa;noche|madrugada;0\n';
    final imp = HuecaTagsCsv.parse(text);
    expect(imp.errors.length, 5);
    final f = imp.rows.single.fields;
    expect(f.containsKey('perfil'), isFalse);
    expect(f.containsKey('picante'), isFalse);
    expect(f.containsKey('ambiente'), isFalse);
    expect(f['horario'], ['noche']);
  });

  test('las celdas vacías no cambian nada y sin id se salta la fila', () {
    const text = 'id;nombre;sopero;picante\n'
        ';Sin id;1;1\n'
        'h2;Vacía;;\n';
    final imp = HuecaTagsCsv.parse(text);
    expect(imp.rows, isEmpty);
    expect(imp.errors.length, 2);
  });

  test('respeta comillas con separadores dentro', () {
    const text = 'id;nombre;platosEstrella\n'
        'h1;"Uno; dos";"Seco de chivo|Guatita"\n';
    final imp = HuecaTagsCsv.parse(text);
    expect(imp.rows.single.name, 'Uno; dos');
    expect(imp.rows.single.fields['platosEstrella'], ['Seco de chivo', 'Guatita']);
  });
}
