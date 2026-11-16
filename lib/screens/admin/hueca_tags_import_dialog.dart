import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hue_quito/models/quiz_profiles.dart';
import 'package:hue_quito/providers/data_provider.dart';
import 'package:hue_quito/services/hueca_tags_csv.dart';

/// Pega el CSV de etiquetas (docs/huecas_etiquetas.csv), revisa qué va a cambiar y lo aplica.
class HuecaTagsImportDialog extends ConsumerStatefulWidget {
  const HuecaTagsImportDialog({super.key});

  static Future<void> show(BuildContext context) =>
      showDialog(context: context, barrierDismissible: false, builder: (_) => const HuecaTagsImportDialog());

  @override
  ConsumerState<HuecaTagsImportDialog> createState() => _HuecaTagsImportDialogState();
}

enum _Step { paste, preview, applying, done }

class _HuecaTagsImportDialogState extends ConsumerState<HuecaTagsImportDialog> {
  final _text = TextEditingController();
  _Step _step = _Step.paste;
  HuecaTagsImport? _import;
  Map<String, String> _known = {};
  final List<String> _log = [];
  int _ok = 0;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  Future<void> _review() async {
    final parsed = HuecaTagsCsv.parse(_text.text);
    final huecas = await ref.read(allHuecasStreamProvider.future);
    setState(() {
      _import = parsed;
      _known = {for (final h in huecas) h.id: h.name};
      _step = _Step.preview;
    });
  }

  List<HuecaTagsRow> get _applicable => (_import?.rows ?? []).where((r) => _known.containsKey(r.id)).toList();

  Future<void> _apply() async {
    setState(() => _step = _Step.applying);
    final repo = ref.read(huecaRepositoryProvider);
    for (final row in _applicable) {
      try {
        await repo.updateQuizTags(row.id, row.fields);
        _ok++;
        _log.add('✓ ${_known[row.id]}');
      } catch (e) {
        _log.add('✗ ${_known[row.id]}: $e');
      }
    }
    for (final line in _log) {
      debugPrint('[etiquetas-huecas] $line');
    }
    ref.invalidate(allHuecasStreamProvider);
    ref.invalidate(huecasProvider);
    if (mounted) setState(() => _step = _Step.done);
  }

  String _summary(Map<String, dynamic> f) {
    final parts = <String>[];
    final perfil = f['perfil'];
    if (perfil is Map) {
      final top = perfil.entries.where((e) => (e.value as num) > 0).toList()
        ..sort((a, b) => (b.value as num).compareTo(a.value as num));
      parts.add(top.map((e) {
        final p = hueQuitoProfiles.firstWhere((x) => x.id == e.key);
        return '${p.emoji}${(e.value as num).toStringAsFixed(2)}';
      }).join(' '));
    }
    if (f['picante'] != null) parts.add('🌶️${f['picante']}');
    if (f['ambiente'] != null) parts.add('${f['ambiente']}');
    if (f['horario'] != null) parts.add((f['horario'] as List).join('/'));
    if (f['presupuesto'] != null) parts.add('💵${f['presupuesto']}');
    if (f['platosEstrella'] != null) parts.add('⭐ ${(f['platosEstrella'] as List).join(', ')}');
    return parts.join(' · ');
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Importar etiquetas de huecas'),
      content: SizedBox(width: 560, height: 440, child: _body()),
      actions: _actions(),
    );
  }

  Widget _body() {
    switch (_step) {
      case _Step.paste:
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'Abre docs/huecas_etiquetas.csv, copia todo (con la fila de títulos) y pégalo aquí. '
              'Sirve copiado desde Excel o el texto del archivo. Las celdas vacías no cambian nada.',
              style: TextStyle(fontSize: 12.5),
            ),
            const SizedBox(height: 10),
            Expanded(
              child: TextField(
                controller: _text,
                maxLines: null,
                expands: true,
                textAlignVertical: TextAlignVertical.top,
                style: const TextStyle(fontSize: 12, fontFamily: 'monospace'),
                decoration: const InputDecoration(
                  border: OutlineInputBorder(),
                  hintText: 'id;nombre;sector;...;sopero;carnivoro;...',
                ),
                onChanged: (_) => setState(() {}),
              ),
            ),
          ],
        );
      case _Step.preview:
        final imp = _import!;
        final unknown = imp.rows.where((r) => !_known.containsKey(r.id)).toList();
        return ListView(
          children: [
            Text(
              'Se van a actualizar ${_applicable.length} huecas.',
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            if (unknown.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  'No existen y se saltan: ${unknown.map((r) => r.name).join(', ')}',
                  style: TextStyle(color: Colors.orange.shade800, fontSize: 12.5),
                ),
              ),
            for (final e in imp.errors)
              Padding(
                padding: const EdgeInsets.only(top: 4),
                child: Text('⚠️ $e', style: TextStyle(color: Colors.red.shade700, fontSize: 12.5)),
              ),
            const Divider(height: 20),
            for (final r in _applicable)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(_known[r.id]!, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13)),
                    Text(_summary(r.fields), style: const TextStyle(fontSize: 12, color: Color(0xFF475569))),
                  ],
                ),
              ),
          ],
        );
      case _Step.applying:
        return const Center(child: CircularProgressIndicator());
      case _Step.done:
        return ListView(
          children: [
            Text('Listo: $_ok de ${_applicable.length} huecas actualizadas.',
                style: const TextStyle(fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            for (final l in _log) Text(l, style: const TextStyle(fontSize: 12.5)),
          ],
        );
    }
  }

  List<Widget> _actions() {
    switch (_step) {
      case _Step.paste:
        return [
          TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
          ElevatedButton(onPressed: _text.text.trim().isEmpty ? null : _review, child: const Text('Revisar')),
        ];
      case _Step.preview:
        return [
          TextButton(onPressed: () => setState(() => _step = _Step.paste), child: const Text('Volver')),
          ElevatedButton(
            onPressed: _applicable.isEmpty ? null : _apply,
            child: Text('Aplicar a ${_applicable.length}'),
          ),
        ];
      case _Step.applying:
        return const [];
      case _Step.done:
        return [ElevatedButton(onPressed: () => Navigator.pop(context), child: const Text('Cerrar'))];
    }
  }
}
