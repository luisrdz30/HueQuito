import 'package:hue_quito/models/quiz_profiles.dart';

/// Una fila válida del CSV de etiquetas: lo que se va a escribir en la hueca.
class HuecaTagsRow {
  final int line;
  final String id;
  final String name;

  /// Solo trae los campos que venían con valor en el CSV; las celdas vacías no cambian nada.
  final Map<String, dynamic> fields;

  const HuecaTagsRow({required this.line, required this.id, required this.name, required this.fields});
}

class HuecaTagsImport {
  final List<HuecaTagsRow> rows;
  final List<String> errors;

  const HuecaTagsImport({required this.rows, required this.errors});
}

/// Lee `docs/huecas_etiquetas.csv` (o lo que se pegue copiado de Excel) y lo convierte en las
/// etiquetas que usa el recomendador. Dart puro para poder probarlo sin Firebase.
class HuecaTagsCsv {
  HuecaTagsCsv._();

  static const ambientes = {'mercado', 'barrio', 'al_paso', 'cafeteria'};
  static const horarios = ['desayuno', 'almuerzo', 'tarde', 'noche'];

  /// Elige el separador que más aparece en la primera línea: `;` (Excel en español), tab
  /// (copiar y pegar desde Excel) o `,`.
  static String detectDelimiter(String headerLine) {
    final counts = {';': 0, '\t': 0, ',': 0};
    var inQuotes = false;
    for (final ch in headerLine.split('')) {
      if (ch == '"') inQuotes = !inQuotes;
      if (!inQuotes && counts.containsKey(ch)) counts[ch] = counts[ch]! + 1;
    }
    return counts.entries.reduce((a, b) => b.value > a.value ? b : a).key;
  }

  /// Parte el texto en filas y celdas respetando comillas ("a; b" es una sola celda).
  static List<List<String>> splitRows(String text, String delimiter) {
    final rows = <List<String>>[];
    var row = <String>[];
    final cell = StringBuffer();
    var inQuotes = false;
    for (var i = 0; i < text.length; i++) {
      final ch = text[i];
      if (inQuotes) {
        if (ch == '"') {
          if (i + 1 < text.length && text[i + 1] == '"') {
            cell.write('"');
            i++;
          } else {
            inQuotes = false;
          }
        } else {
          cell.write(ch);
        }
      } else if (ch == '"') {
        inQuotes = true;
      } else if (ch == delimiter) {
        row.add(cell.toString());
        cell.clear();
      } else if (ch == '\n' || ch == '\r') {
        if (ch == '\r' && i + 1 < text.length && text[i + 1] == '\n') i++;
        row.add(cell.toString());
        cell.clear();
        rows.add(row);
        row = <String>[];
      } else {
        cell.write(ch);
      }
    }
    if (cell.isNotEmpty || row.isNotEmpty) {
      row.add(cell.toString());
      rows.add(row);
    }
    return rows.where((r) => r.any((c) => c.trim().isNotEmpty)).toList();
  }

  static double? _num(String raw) => double.tryParse(raw.trim().replaceAll(',', '.'));

  static List<String> _list(String raw) =>
      raw.split('|').map((e) => e.trim()).where((e) => e.isNotEmpty).toList();

  static HuecaTagsImport parse(String text) {
    final clean = text.startsWith('﻿') ? text.substring(1) : text;
    final firstLine = clean.split(RegExp(r'\r?\n')).first;
    final rows = splitRows(clean, detectDelimiter(firstLine));
    if (rows.isEmpty) return const HuecaTagsImport(rows: [], errors: ['El texto está vacío.']);

    final header = rows.first.map((h) => h.trim().toLowerCase()).toList();
    int col(String name) => header.indexOf(name.toLowerCase());
    final idCol = col('id');
    if (idCol < 0) {
      return const HuecaTagsImport(rows: [], errors: ['Falta la columna "id" en la primera fila.']);
    }

    final errors = <String>[];
    final out = <HuecaTagsRow>[];
    for (var r = 1; r < rows.length; r++) {
      final line = r + 1;
      final cells = rows[r];
      String cellOf(String name) {
        final c = col(name);
        return (c >= 0 && c < cells.length) ? cells[c].trim() : '';
      }

      final id = idCol < cells.length ? cells[idCol].trim() : '';
      if (id.isEmpty) {
        errors.add('Fila $line: sin id, se salta.');
        continue;
      }
      final name = cellOf('nombre');
      final label = name.isEmpty ? id : name;
      final fields = <String, dynamic>{};

      // Perfil: si viene al menos una columna con número, se escriben los 6 (los vacíos como 0)
      final perfil = <String, double>{};
      var anyPerfil = false;
      for (final p in quizProfileIds) {
        final raw = cellOf(p);
        if (raw.isEmpty) continue;
        final v = _num(raw);
        if (v == null || v < 0 || v > 1) {
          errors.add('Fila $line ($label): "$p" debe ir de 0 a 1 y dice "$raw".');
          continue;
        }
        anyPerfil = true;
        perfil[p] = v;
      }
      if (anyPerfil && perfil.values.any((v) => v > 0)) {
        fields['perfil'] = {for (final p in quizProfileIds) p: perfil[p] ?? 0.0};
      }

      final picante = cellOf('picante');
      if (picante.isNotEmpty) {
        final v = _num(picante);
        if (v == null || v < 0 || v > 3 || v != v.roundToDouble()) {
          errors.add('Fila $line ($label): "picante" va de 0 a 3 y dice "$picante".');
        } else {
          fields['picante'] = v.toInt();
        }
      }

      final ambiente = cellOf('ambiente').toLowerCase();
      if (ambiente.isNotEmpty) {
        if (ambientes.contains(ambiente)) {
          fields['ambiente'] = ambiente;
        } else {
          errors.add('Fila $line ($label): ambiente "$ambiente" no existe (usa ${ambientes.join(', ')}).');
        }
      }

      final horario = _list(cellOf('horario').toLowerCase());
      if (horario.isNotEmpty) {
        final bad = horario.where((h) => !horarios.contains(h)).toList();
        if (bad.isNotEmpty) {
          errors.add('Fila $line ($label): horario "${bad.join(', ')}" no existe (usa ${horarios.join(', ')}).');
        }
        final good = horarios.where(horario.contains).toList();
        if (good.isNotEmpty) fields['horario'] = good;
      }

      final presupuesto = cellOf('presupuesto');
      if (presupuesto.isNotEmpty) {
        final v = _num(presupuesto);
        if (v == null || v < 1 || v > 3 || v != v.roundToDouble()) {
          errors.add('Fila $line ($label): "presupuesto" va de 1 a 3 y dice "$presupuesto".');
        } else {
          fields['presupuesto'] = v.toInt();
        }
      }

      final platos = _list(cellOf('platosestrella'));
      if (platos.isNotEmpty) fields['platosEstrella'] = platos;

      if (fields.isEmpty) {
        errors.add('Fila $line ($label): no trae ninguna etiqueta, se salta.');
        continue;
      }
      out.add(HuecaTagsRow(line: line, id: id, name: label, fields: fields));
    }
    return HuecaTagsImport(rows: out, errors: errors);
  }
}
