import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hue_quito/models/quiz_profiles.dart';
import 'package:hue_quito/providers/data_provider.dart';
import 'package:hue_quito/repositories/hueca_repository.dart';
import 'package:hue_quito/services/hueca_recommender.dart';

/// Resultado de la IA para una hueca (lo que devuelve la función probarEtiquetasIa).
class AiTagsResult {
  final String id;
  final String nombre;
  final Map<String, double> perfil;
  final int? picante;
  final String? ambiente;
  final List<String> horario;
  final int? presupuesto;
  final List<String> platosEstrella;
  final String nota;
  final String? error;

  AiTagsResult({
    required this.id,
    required this.nombre,
    this.perfil = const {},
    this.picante,
    this.ambiente,
    this.horario = const [],
    this.presupuesto,
    this.platosEstrella = const [],
    this.nota = '',
    this.error,
  });

  factory AiTagsResult.fromMap(Map<dynamic, dynamic> m) {
    final c = m['campos'] is Map ? m['campos'] as Map : const {};
    final p = c['perfil'] is Map ? c['perfil'] as Map : const {};
    return AiTagsResult(
      id: '${m['id'] ?? ''}',
      nombre: '${m['nombre'] ?? ''}',
      perfil: {for (final e in p.entries) '${e.key}': (e.value as num?)?.toDouble() ?? 0},
      picante: (c['picante'] as num?)?.toInt(),
      ambiente: c['ambiente']?.toString(),
      horario: [for (final h in (c['horario'] as List? ?? const [])) '$h'],
      presupuesto: (c['presupuesto'] as num?)?.toInt(),
      platosEstrella: [for (final h in (c['platosEstrella'] as List? ?? const [])) '$h'],
      nota: '${m['nota'] ?? ''}',
      error: m['error']?.toString(),
    );
  }
}

/// Perfil con el valor más alto, o null si está vacío.
String? principalOf(Map<String, double> perfil) {
  String? best;
  var max = 0.0;
  for (final e in perfil.entries) {
    if (e.value > max) {
      max = e.value;
      best = e.key;
    }
  }
  return best;
}

/// Prueba la IA con las huecas sin guardar nada y la compara con las etiquetas actuales.
class AiTagsTestDialog extends ConsumerStatefulWidget {
  const AiTagsTestDialog({super.key});

  static Future<void> show(BuildContext context) =>
      showDialog(context: context, builder: (_) => const AiTagsTestDialog());

  @override
  ConsumerState<AiTagsTestDialog> createState() => _AiTagsTestDialogState();
}

class _AiTagsTestDialogState extends ConsumerState<AiTagsTestDialog> {
  bool _loading = false;
  String? _error;
  List<AiTagsResult>? _results;

  Future<void> _run() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final res = await FirebaseFunctions.instanceFor(region: 'southamerica-east1')
          .httpsCallable('probarEtiquetasIa', options: HttpsCallableOptions(timeout: const Duration(minutes: 5)))
          .call(<String, dynamic>{});
      final list = (res.data is Map ? (res.data as Map)['resultados'] : null) as List? ?? const [];
      setState(() => _results = [for (final r in list) if (r is Map) AiTagsResult.fromMap(r)]);
    } on FirebaseFunctionsException catch (e) {
      setState(() => _error = e.message ?? e.code);
    } catch (e) {
      setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final huecas = ref.watch(allHuecasStreamProvider).value ?? const <Hueca>[];
    final byId = {for (final h in huecas) h.id: h};
    return AlertDialog(
      title: const Text('Probar etiquetas con IA'),
      content: SizedBox(
        width: 640,
        child: _results == null ? _intro() : _list(byId),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cerrar')),
        if (_results == null)
          ElevatedButton.icon(
            onPressed: _loading ? null : _run,
            icon: _loading
                ? const SizedBox(width: 14, height: 14, child: CircularProgressIndicator(strokeWidth: 2))
                : const Icon(Icons.auto_awesome, size: 16),
            label: Text(_loading ? 'La IA está leyendo los menús…' : 'Probar'),
          ),
      ],
    );
  }

  Widget _intro() => Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'La IA lee el nombre, el menú y el horario de cada hueca y propone sus etiquetas, igual que '
            'hace sola cuando una hueca sube su menú. Aquí no se guarda nada: solo ves lo que pondría '
            'al lado de lo que tiene ahora. Tarda uno o dos minutos.',
            style: TextStyle(fontSize: 13, height: 1.4),
          ),
          if (_error != null) ...[
            const SizedBox(height: 12),
            Text(_error!, style: const TextStyle(color: Colors.red, fontSize: 12.5)),
          ],
        ],
      );

  Widget _list(Map<String, Hueca> byId) {
    final results = _results!;
    final compared = results.where((r) => r.error == null && (byId[r.id]?.perfil.values.any((v) => v > 0) ?? false));
    final sameMain = compared.where((r) => principalOf(r.perfil) == principalOf(byId[r.id]!.perfil)).length;
    final avg = compared.isEmpty
        ? 0.0
        : compared.map((r) => HuecaRecommender.cosine(r.perfil, byId[r.id]!.perfil)).reduce((a, b) => a + b) /
            compared.length;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (compared.isNotEmpty)
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(10),
            margin: const EdgeInsets.only(bottom: 8),
            decoration: BoxDecoration(color: const Color(0xFFF5F3FF), borderRadius: BorderRadius.circular(10)),
            child: Text(
              'En $sameMain de ${compared.length} huecas la IA eligió el mismo perfil principal. '
              'Parecido promedio del perfil: ${(avg * 100).round()} %.',
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Color(0xFF4C1D95)),
            ),
          ),
        Flexible(
          child: ListView.separated(
            shrinkWrap: true,
            itemCount: results.length,
            separatorBuilder: (_, _) => const Divider(height: 18),
            itemBuilder: (_, i) => _row(results[i], byId[results[i].id]),
          ),
        ),
      ],
    );
  }

  String _perfilText(Map<String, double> perfil) {
    final list = perfil.entries.where((e) => e.value > 0).toList()..sort((a, b) => b.value.compareTo(a.value));
    if (list.isEmpty) return 'sin perfil';
    return list
        .map((e) => '${profileById(e.key)?.emoji ?? ''} ${profileById(e.key)?.shortEs ?? e.key} ${e.value.toStringAsFixed(2).replaceAll('.', ',')}')
        .join(' · ');
  }

  String _otherText({int? picante, String? ambiente, List<String> horario = const [], int? presupuesto}) => [
        '🌶️ ${picante ?? '-'}',
        ambiente ?? '-',
        horario.isEmpty ? '-' : horario.join(', '),
        presupuesto == null ? '-' : '\$' * presupuesto,
      ].join(' · ');

  Widget _row(AiTagsResult r, Hueca? h) {
    const small = TextStyle(fontSize: 12, height: 1.35);
    if (r.error != null) {
      return Text('${r.nombre}: ${r.error}', style: small.copyWith(color: Colors.blueGrey));
    }
    final hasCurrent = h != null && h.perfil.values.any((v) => v > 0);
    final same = hasCurrent && principalOf(r.perfil) == principalOf(h.perfil);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            Expanded(child: Text(r.nombre, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5))),
            if (hasCurrent)
              Text(same ? '✓ mismo principal' : '≠ otro principal',
                  style: TextStyle(fontSize: 11.5, fontWeight: FontWeight.w600, color: same ? Colors.green : Colors.orange)),
          ],
        ),
        const SizedBox(height: 4),
        Text('IA: ${_perfilText(r.perfil)}', style: small.copyWith(color: const Color(0xFF4C1D95))),
        Text('     ${_otherText(picante: r.picante, ambiente: r.ambiente, horario: r.horario, presupuesto: r.presupuesto)}',
            style: small.copyWith(color: const Color(0xFF4C1D95))),
        if (hasCurrent) ...[
          Text('Ahora: ${_perfilText(h.perfil)}', style: small),
          Text('     ${_otherText(picante: h.picante, ambiente: h.ambiente, horario: h.horario, presupuesto: h.presupuesto)}',
              style: small),
        ],
        if (r.platosEstrella.isNotEmpty) Text('⭐ ${r.platosEstrella.join(' · ')}', style: small),
        if (r.nota.isNotEmpty) Text('“${r.nota}”', style: small.copyWith(fontStyle: FontStyle.italic, color: Colors.blueGrey)),
      ],
    );
  }
}
