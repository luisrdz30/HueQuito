import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:firebase_storage/firebase_storage.dart';
import 'package:hue_quito/models/gastronomic_profile.dart';
import 'package:hue_quito/providers/data_provider.dart';
import 'package:hue_quito/repositories/quiz_repository.dart';
import 'package:hue_quito/screens/admin/hueca_tags_import_dialog.dart';
import 'package:hue_quito/screens/admin/ai_tags_test_dialog.dart';
import 'package:hue_quito/services/quiz_simulator.dart';
import 'package:hue_quito/theme/theme.dart';
import 'package:hue_quito/utils/image_picker_helper.dart';
import 'package:hue_quito/widgets/quiz/quiz_answer_views.dart' show quizOptionVisual;

const _ink = Color(0xFF0F172A);
const _line = Color(0xFFE2E8F0);
const _muted = Color(0xFF64748B);

/// Valores posibles de las etiquetas que no son perfil (los mismos que usa el recomendador).
const Map<String, String> quizAmbienteLabels = {
  'mercado': 'Mercado',
  'barrio': 'Hueca de barrio',
  'al_paso': 'Al paso',
  'cafeteria': 'Cafetería',
};
const Map<String, String> quizHorarioLabels = {
  'desayuno': 'Desayuno',
  'almuerzo': 'Almuerzo',
  'tarde': 'Media tarde',
  'noche': 'Noche',
};
const Map<int, String> quizPresupuestoLabels = {1: 'Económico', 2: 'Normal', 3: 'Darse un gusto'};

String quizTypeLabel(QuizQuestionType type) {
  switch (type) {
    case QuizQuestionType.single:
      return 'Opción única';
    case QuizQuestionType.imageChoice:
      return 'Cuadrícula con fotos';
    case QuizQuestionType.slider:
      return 'Barra';
    case QuizQuestionType.thisOrThat:
      return 'Esto o aquello';
    case QuizQuestionType.multi:
      return 'Varias respuestas';
  }
}

GastronomicProfile _profile(String id) => hueQuitoProfiles.firstWhere((p) => p.id == id, orElse: () => hueQuitoProfiles.first);

String _fmt(double v) => v == v.roundToDouble() ? v.toInt().toString() : v.toStringAsFixed(1);

/// Corre la simulación de 3000 quizzes al azar y muestra cuántas veces gana cada perfil.
Future<void> showQuizSimulation(BuildContext context, List<QuizQuestion> questions, {String? note}) async {
  showDialog(
    context: context,
    barrierDismissible: false,
    builder: (_) => const Center(child: CircularProgressIndicator(color: AppTheme.primary)),
  );
  // Deja que se pinte el indicador antes del cálculo, que bloquea un momento
  await Future.delayed(const Duration(milliseconds: 60));
  QuizSimulationResult? result;
  Object? error;
  try {
    result = QuizSimulator.simulate(questions, runs: 3000);
  } catch (e) {
    error = e;
  }
  if (!context.mounted) return;
  Navigator.of(context, rootNavigator: true).pop();
  showDialog(
    context: context,
    builder: (ctx) => AlertDialog(
      title: const Text('Simulación de 3000 quizzes'),
      content: SizedBox(
        width: 420,
        child: error != null || result == null
            ? Text('No se pudo simular: $error')
            : _SimulationBody(result: result, note: note),
      ),
      actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cerrar'))],
    ),
  );
}

class _SimulationBody extends StatelessWidget {
  final QuizSimulationResult result;
  final String? note;

  const _SimulationBody({required this.result, this.note});

  @override
  Widget build(BuildContext context) {
    final out = result.outOfRange;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (note != null) ...[
          Text(note!, style: const TextStyle(fontSize: 12, color: _muted)),
          const SizedBox(height: 10),
        ],
        const Text(
          'Respuestas al azar. Lo sano es que cada perfil gane entre 8 % y 30 % de las veces.',
          style: TextStyle(fontSize: 12.5, color: _muted),
        ),
        const SizedBox(height: 14),
        for (final p in hueQuitoProfiles) ...[
          Builder(builder: (_) {
            final share = result.share(p.id);
            final bad = share < QuizSimulationResult.minShare || share > QuizSimulationResult.maxShare;
            return Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  SizedBox(width: 112, child: Text('${p.emoji} ${p.shortEs}', style: const TextStyle(fontSize: 13))),
                  Expanded(
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(6),
                      child: LinearProgressIndicator(
                        value: share.clamp(0, 1),
                        minHeight: 12,
                        backgroundColor: const Color(0xFFF1F5F9),
                        color: bad ? Colors.redAccent : p.color,
                      ),
                    ),
                  ),
                  SizedBox(
                    width: 52,
                    child: Text(
                      '${(share * 100).toStringAsFixed(1)}%',
                      textAlign: TextAlign.right,
                      style: TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.bold,
                        color: bad ? Colors.redAccent : _ink,
                      ),
                    ),
                  ),
                ],
              ),
            );
          }),
        ],
        const SizedBox(height: 8),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: out.isEmpty ? Colors.green.shade50 : Colors.red.shade50,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Text(
            out.isEmpty
                ? '✅ Está equilibrado: todos los perfiles salen entre 8 % y 30 %.'
                : '⚠️ Fuera de rango: ${out.map((id) => _profile(id).shortEs).join(', ')}. '
                    'Sube los pesos de los que salen poco o baja los de los que salen mucho.',
            style: TextStyle(
              fontSize: 12.5,
              color: out.isEmpty ? Colors.green.shade900 : Colors.red.shade900,
              fontWeight: FontWeight.w600,
            ),
          ),
        ),
      ],
    );
  }
}

class AdminQuizScreen extends ConsumerStatefulWidget {
  const AdminQuizScreen({super.key});

  @override
  ConsumerState<AdminQuizScreen> createState() => _AdminQuizScreenState();
}

class _AdminQuizScreenState extends ConsumerState<AdminQuizScreen> {
  bool _isSaving = false;

  /// Orden puesto a mano mientras Firestore confirma el arrastre.
  List<QuizQuestion>? _pendingOrder;

  QuizRepository get _repo => ref.read(quizRepositoryProvider);

  void _snack(String text, {Color? color}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text), backgroundColor: color));
  }

  Future<void> _run(Future<void> Function() action, {String? ok}) async {
    setState(() => _isSaving = true);
    try {
      await action();
      if (ok != null) _snack(ok, color: Colors.green.shade700);
    } catch (e) {
      _snack('No se pudo: $e', color: Colors.redAccent);
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  void _showLog(String title, QuizMigrationReport report) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: SizedBox(
          width: 460,
          height: 320,
          child: ListView(
            children: [
              for (final line in report.log)
                Padding(
                  padding: const EdgeInsets.only(bottom: 4),
                  child: Text(line, style: const TextStyle(fontSize: 12, fontFamily: 'monospace')),
                ),
            ],
          ),
        ),
        actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Listo'))],
      ),
    );
  }

  Future<void> _importSeed() async {
    QuizMigrationReport? report;
    await _run(() async => report = await _repo.importSeedBank());
    if (report != null && mounted) _showLog('Banco de preguntas', report!);
  }

  Future<void> _migrateLegacy() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Traer preguntas viejas'),
        content: const Text(
          'Copia las preguntas del quiz anterior a la lista nueva. Entran desactivadas y como "extra", '
          'así que no cambian el quiz hasta que tú las actives. Las originales no se tocan '
          '(las sigue usando la app de Android que tienen los testers). Si ya se copiaron antes, se saltan.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Copiar')),
        ],
      ),
    );
    if (ok != true) return;
    QuizMigrationReport? report;
    await _run(() async => report = await _repo.migrateLegacyToV2());
    if (report != null && mounted) _showLog('Preguntas viejas', report!);
  }

  void _showQuestionForm(List<QuizQuestion> all, {QuizQuestion? question}) {
    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) => QuizQuestionForm(
        question: question,
        nextOrder: all.isEmpty ? 1 : all.map((q) => q.order).reduce((a, b) => a > b ? a : b) + 1,
        allQuestions: all,
        onSave: (saved) => _run(
          () => _repo.saveQuestion(saved),
          ok: question == null ? 'Pregunta creada' : 'Pregunta actualizada',
        ),
      ),
    );
  }

  void _confirmDelete(QuizQuestion question) {
    showDialog(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('¿Eliminar pregunta?'),
        content: Text(
          'Se borra "${question.titleEs}" y no se puede recuperar. '
          'Si solo quieres sacarla del quiz, mejor desactívala con el interruptor.',
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
          ElevatedButton(
            style: ElevatedButton.styleFrom(backgroundColor: Colors.redAccent),
            onPressed: () {
              Navigator.pop(ctx);
              _run(() => _repo.deleteQuestion(question.id), ok: 'Pregunta eliminada');
            },
            child: const Text('Eliminar', style: TextStyle(color: Colors.white)),
          ),
        ],
      ),
    );
  }

  Future<void> _reorder(List<QuizQuestion> list, int oldIndex, int newIndex) async {
    if (newIndex > oldIndex) newIndex -= 1;
    final ordered = List<QuizQuestion>.from(list);
    final moved = ordered.removeAt(oldIndex);
    ordered.insert(newIndex, moved);
    setState(() => _pendingOrder = [
          for (var i = 0; i < ordered.length; i++) ordered[i].copyWith(order: i + 1),
        ]);
    try {
      await _repo.saveOrder(ordered);
    } catch (e) {
      _snack('No se pudo guardar el orden: $e', color: Colors.redAccent);
    } finally {
      if (mounted) setState(() => _pendingOrder = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final questionsAsync = ref.watch(quizQuestionsStreamProvider);
    final storedCount = ref.watch(quizStoredCountProvider).value;
    // Mientras no se sepa, se asume que hay preguntas guardadas (no bloquea la edición)
    final usingCodeBank = storedCount == 0;

    return Scaffold(
      backgroundColor: const Color(0xFFF8FAFC),
      appBar: AppBar(
        backgroundColor: _ink,
        foregroundColor: Colors.white,
        elevation: 0,
        leading: IconButton(
          icon: const Icon(Icons.arrow_back, color: Colors.white),
          tooltip: 'Volver',
          onPressed: () {
            if (Navigator.of(context).canPop()) {
              Navigator.of(context).pop();
            } else {
              context.go('/admin/dashboard');
            }
          },
        ),
        title: const Text(
          'Quiz Gastronómico',
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18, color: Colors.white),
        ),
      ),
      body: Stack(
        children: [
          questionsAsync.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (err, _) => Center(
              child: Text('Error cargando preguntas: $err', style: const TextStyle(color: Colors.redAccent)),
            ),
            data: (questions) {
              final list = _pendingOrder ?? ([...questions]..sort((a, b) => a.order.compareTo(b.order)));
              return ListView(
                padding: const EdgeInsets.all(16),
                children: [
                  _buildHeader(),
                  const SizedBox(height: 16),
                  _buildGuide(),
                  const SizedBox(height: 16),
                  if (usingCodeBank) ...[_buildCodeBankWarning(), const SizedBox(height: 16)],
                  _buildTools(list),
                  const SizedBox(height: 20),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Preguntas del Quiz (${list.length})',
                          style: const TextStyle(color: _ink, fontSize: 17, fontWeight: FontWeight.bold),
                        ),
                      ),
                      ElevatedButton.icon(
                        onPressed: usingCodeBank ? null : () => _showQuestionForm(list),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: _ink,
                          foregroundColor: Colors.amber,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                        ),
                        icon: const Icon(Icons.add, size: 18, color: Colors.amber),
                        label: const Text(
                          'Nueva Pregunta',
                          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 13, color: Colors.white),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    usingCodeBank
                        ? 'Carga el banco a la base para poder editar, ordenar y activar preguntas.'
                        : 'Arrastra con ☰ para cambiar el orden. El interruptor saca o mete la pregunta del quiz.',
                    style: const TextStyle(fontSize: 12, color: _muted),
                  ),
                  const SizedBox(height: 12),
                  ReorderableListView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    buildDefaultDragHandles: false,
                    itemCount: list.length,
                    onReorder: usingCodeBank ? (_, _) {} : (a, b) => _reorder(list, a, b),
                    itemBuilder: (context, i) => _buildQuestionCard(
                      list[i],
                      index: i,
                      all: list,
                      editable: !usingCodeBank,
                      key: ValueKey(list[i].id),
                    ),
                  ),
                  const SizedBox(height: 40),
                ],
              );
            },
          ),
          if (_isSaving)
            Container(
              color: Colors.white.withValues(alpha: 0.6),
              alignment: Alignment.center,
              child: const CircularProgressIndicator(color: AppTheme.primary),
            ),
        ],
      ),
    );
  }

  Widget _buildHeader() {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [_ink, Color(0xFF1E293B)],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        children: [
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: Colors.orange.withValues(alpha: 0.2),
              shape: BoxShape.circle,
              border: Border.all(color: Colors.orange.shade400, width: 2),
            ),
            child: const Icon(Icons.quiz, color: Colors.orange, size: 34),
          ),
          const SizedBox(width: 16),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Configuración del Quiz',
                  style: TextStyle(color: Colors.white, fontSize: 19, fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 4),
                Text(
                  'Preguntas, pesos por perfil, etiquetas y fotos de cada opción.',
                  style: TextStyle(color: Colors.blueGrey.shade200, fontSize: 12.5),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildGuide() {
    const points = [
      'Cada opción reparte de 0 a 3 puntos entre los seis perfiles. Una opción puede sumar a varios a la vez (por ejemplo, guatita: Aventurero 2 y Sopero 1).',
      'Al terminar se suman los puntos y se pasan a porcentajes. El que más tiene es el perfil principal; el segundo aparece como "con alma de…" si llega al 60 % del primero.',
      'Las etiquetas (picante, ambiente, horario, presupuesto) no suman a ningún perfil. Sirven para recomendar huecas que encajen.',
      'De las preguntas "principales" se sortean 8 por persona, siempre con una de picante, una de ambiente y una de horario. Las "extra" solo rellenan si faltan.',
      'Una pregunta con condición solo sale si ese perfil ya va ganando con el porcentaje que pongas (máximo 2 de estas por quiz).',
      'Antes de publicar cambios grandes, usa "Simular distribución": si un perfil sale menos del 8 % o más del 30 % de las veces, hay que ajustar pesos.',
    ];
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.amber.shade50,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.amber.shade200),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.lightbulb, color: Colors.amber.shade800, size: 24),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '¿Cómo funciona la asignación automática?',
                  style: TextStyle(fontWeight: FontWeight.bold, color: Colors.amber.shade900, fontSize: 13.5),
                ),
                const SizedBox(height: 6),
                for (final p in points)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 4),
                    child: Text(
                      '• $p',
                      style: TextStyle(
                        color: Colors.amber.shade900.withValues(alpha: 0.85),
                        fontSize: 12,
                        height: 1.4,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCodeBankWarning() {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: const Color(0xFFEFF6FF),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFBFDBFE)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'El quiz está usando las preguntas que vienen dentro de la app',
            style: TextStyle(fontWeight: FontWeight.bold, color: Color(0xFF1E3A8A), fontSize: 13.5),
          ),
          const SizedBox(height: 4),
          const Text(
            'Todavía no hay preguntas guardadas en la base. Cárgalas para poder editarlas desde aquí. '
            'No cambia nada para quien hace el quiz: son las mismas.',
            style: TextStyle(color: Color(0xFF1E40AF), fontSize: 12, height: 1.4),
          ),
          const SizedBox(height: 10),
          ElevatedButton.icon(
            onPressed: _isSaving ? null : _importSeed,
            style: ElevatedButton.styleFrom(backgroundColor: const Color(0xFF2563EB), foregroundColor: Colors.white),
            icon: const Icon(Icons.cloud_upload_outlined, size: 18),
            label: const Text('Cargar preguntas a la base'),
          ),
        ],
      ),
    );
  }

  Widget _buildTools(List<QuizQuestion> list) {
    Widget tool(IconData icon, String label, VoidCallback? onTap) => OutlinedButton.icon(
          onPressed: onTap,
          style: OutlinedButton.styleFrom(
            foregroundColor: _ink,
            side: const BorderSide(color: _line),
            backgroundColor: Colors.white,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          ),
          icon: Icon(icon, size: 18),
          label: Text(label, style: const TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600)),
        );
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        tool(Icons.bar_chart, 'Simular distribución', list.isEmpty ? null : () => showQuizSimulation(context, list)),
        tool(Icons.playlist_add, 'Cargar banco inicial', _isSaving ? null : _importSeed),
        tool(Icons.history, 'Traer preguntas viejas', _isSaving ? null : _migrateLegacy),
        tool(Icons.sell_outlined, 'Importar etiquetas de huecas', () => HuecaTagsImportDialog.show(context)),
        tool(Icons.auto_awesome, 'Probar etiquetas con IA', () => AiTagsTestDialog.show(context)),
      ],
    );
  }

  Widget _chip(String text, {Color color = _muted, Color? background}) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
        decoration: BoxDecoration(
          color: background ?? color.withValues(alpha: 0.1),
          borderRadius: BorderRadius.circular(10),
        ),
        child: Text(text, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w700, color: color)),
      );

  List<String> _tagLabels(QuizOption o) {
    final t = o.tags;
    return [
      if (t['picante'] != null) '🌶️ ${t['picante']}',
      if (t['ambiente'] != null) quizAmbienteLabels[t['ambiente']] ?? '${t['ambiente']}',
      if (t['horario'] != null) quizHorarioLabels[t['horario']] ?? '${t['horario']}',
      if (t['presupuesto'] != null)
        '💵 ${quizPresupuestoLabels[int.tryParse('${t['presupuesto']}')] ?? t['presupuesto']}',
    ];
  }

  Widget _buildQuestionCard(
    QuizQuestion q, {
    required int index,
    required List<QuizQuestion> all,
    required bool editable,
    required Key key,
  }) {
    return Container(
      key: key,
      margin: const EdgeInsets.only(bottom: 14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: _line),
      ),
      child: Opacity(
        opacity: q.active ? 1 : 0.55,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.fromLTRB(8, 6, 8, 6),
              decoration: const BoxDecoration(
                color: Color(0xFFF1F5F9),
                borderRadius: BorderRadius.only(topLeft: Radius.circular(18), topRight: Radius.circular(18)),
              ),
              child: Row(
                children: [
                  if (editable)
                    ReorderableDragStartListener(
                      index: index,
                      child: const Padding(
                        padding: EdgeInsets.all(6),
                        child: Icon(Icons.drag_handle, color: _muted),
                      ),
                    ),
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                    decoration: BoxDecoration(color: _ink, borderRadius: BorderRadius.circular(10)),
                    child: Text(
                      'Pregunta #${index + 1}',
                      style: const TextStyle(color: Colors.amber, fontWeight: FontWeight.bold, fontSize: 12),
                    ),
                  ),
                  const Spacer(),
                  Tooltip(
                    message: q.active ? 'Activa: sale en el quiz' : 'Desactivada: no sale en el quiz',
                    child: Switch(
                      value: q.active,
                      onChanged: editable
                          ? (v) => _run(() => _repo.setActive(q.id, v),
                              ok: v ? 'Pregunta activada' : 'Pregunta desactivada')
                          : null,
                    ),
                  ),
                  IconButton(
                    icon: const Icon(Icons.edit, size: 20, color: Color(0xFF0284C7)),
                    tooltip: 'Editar pregunta',
                    onPressed: editable ? () => _showQuestionForm(all, question: q) : null,
                  ),
                  IconButton(
                    icon: const Icon(Icons.delete_outline, size: 20, color: Colors.redAccent),
                    tooltip: 'Eliminar pregunta',
                    onPressed: editable ? () => _confirmDelete(q) : null,
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      _chip(quizTypeLabel(q.type), color: const Color(0xFF0284C7)),
                      _chip(q.pool == 'extra' ? 'Extra' : 'Principal',
                          color: q.pool == 'extra' ? Colors.orange.shade800 : Colors.green.shade700),
                      if (q.showIf != null)
                        _chip(
                          'Si va para ${_profile(q.showIf!.profile).shortEs} ≥ ${(q.showIf!.minShare * 100).round()} %',
                          color: Colors.purple.shade700,
                        ),
                      if (q.type == QuizQuestionType.slider && q.slider != null)
                        _chip('${q.slider!.attribute} ${q.slider!.min}–${q.slider!.max}', color: Colors.red.shade700),
                      if (!q.active) _chip('Desactivada', color: Colors.grey.shade700),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text(q.titleEs, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: _ink)),
                  if (q.titleEn.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        q.titleEn,
                        style: TextStyle(fontSize: 13, color: Colors.blueGrey.shade600, fontStyle: FontStyle.italic),
                      ),
                    ),
                  const SizedBox(height: 12),
                  for (final opt in q.options) _buildOptionRow(opt),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildOptionRow(QuizOption opt) {
    final weights = quizProfileIds.where((id) => (opt.weights[id] ?? 0) > 0).toList();
    final tags = _tagLabels(opt);
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: _line),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          quizOptionVisual(opt, size: 40, radius: 10),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(opt.textEs,
                    style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: Color(0xFF1E293B))),
                if (opt.textEn.isNotEmpty)
                  Text(opt.textEn, style: TextStyle(fontSize: 11.5, color: Colors.blueGrey.shade500)),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    if (weights.isEmpty) _chip('No suma puntos'),
                    for (final id in weights)
                      _chip(
                        '${_profile(id).emoji} ${_profile(id).shortEs} ${_fmt(opt.weights[id]!)}',
                        color: AppTheme.primary,
                      ),
                    for (final t in tags) _chip(t, color: Colors.teal.shade700),
                  ],
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Formulario de pregunta
// ---------------------------------------------------------------------------

class _OptionDraft {
  final String id;
  final TextEditingController textEs;
  final TextEditingController textEn;
  final TextEditingController emoji;
  final TextEditingController imageUrl;
  XFile? localImage;
  final Map<String, double> weights;

  /// Etiquetas que el formulario no conoce se conservan tal cual.
  final Map<String, dynamic> otherTags;
  int? picante;
  String? ambiente;
  String? horario;
  int? presupuesto;

  _OptionDraft({
    required this.id,
    String textEs = '',
    String textEn = '',
    String emoji = '🍽️',
    String imageUrl = '',
    Map<String, double>? weights,
    Map<String, dynamic>? tags,
  })  : textEs = TextEditingController(text: textEs),
        textEn = TextEditingController(text: textEn),
        emoji = TextEditingController(text: emoji),
        imageUrl = TextEditingController(text: imageUrl),
        weights = {for (final id in quizProfileIds) id: (weights?[id] ?? 0).clamp(0, 3).toDouble()},
        otherTags = Map.of(tags ?? {})..removeWhere((k, _) => const {'picante', 'ambiente', 'horario', 'presupuesto'}.contains(k)) {
    final t = tags ?? const {};
    int? asInt(dynamic v) => v is num ? v.toInt() : int.tryParse(v?.toString() ?? '');
    picante = asInt(t['picante']);
    ambiente = quizAmbienteLabels.containsKey(t['ambiente']) ? t['ambiente'] as String : null;
    horario = quizHorarioLabels.containsKey(t['horario']) ? t['horario'] as String : null;
    presupuesto = asInt(t['presupuesto']);
    if (presupuesto != null && !quizPresupuestoLabels.containsKey(presupuesto)) presupuesto = null;
    if (picante != null && (picante! < 0 || picante! > 3)) picante = null;
  }

  factory _OptionDraft.from(QuizOption o) => _OptionDraft(
        id: o.id,
        textEs: o.textEs,
        textEn: o.textEn,
        emoji: o.emoji,
        imageUrl: o.imageUrl ?? '',
        weights: o.weights,
        tags: o.tags,
      );

  QuizOption toOption(String finalImageUrl) => QuizOption(
        id: id,
        textEs: textEs.text.trim(),
        textEn: textEn.text.trim().isEmpty ? textEs.text.trim() : textEn.text.trim(),
        emoji: emoji.text.trim().isEmpty ? '🍽️' : emoji.text.trim(),
        imageUrl: finalImageUrl.isEmpty ? null : finalImageUrl,
        weights: {
          for (final e in weights.entries)
            if (e.value > 0) e.key: e.value,
        },
        tags: {
          ...otherTags,
          'picante': ?picante,
          'ambiente': ?ambiente,
          'horario': ?horario,
          'presupuesto': ?presupuesto,
        },
      );

  void dispose() {
    textEs.dispose();
    textEn.dispose();
    emoji.dispose();
    imageUrl.dispose();
  }
}

class QuizQuestionForm extends StatefulWidget {
  final QuizQuestion? question;
  final int nextOrder;
  final List<QuizQuestion> allQuestions;
  final Future<void> Function(QuizQuestion) onSave;

  const QuizQuestionForm({
    super.key,
    this.question,
    required this.nextOrder,
    required this.allQuestions,
    required this.onSave,
  });

  @override
  State<QuizQuestionForm> createState() => _QuizQuestionFormState();
}

class _QuizQuestionFormState extends State<QuizQuestionForm> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _titleEs;
  late final TextEditingController _titleEn;
  late final TextEditingController _imageUrl;
  XFile? _localImage;
  late QuizQuestionType _type;
  late String _pool;
  late bool _active;
  String? _showIfProfile;
  double _showIfShare = 0.3;
  int _sliderMin = 0;
  int _sliderMax = 3;
  String _sliderAttribute = 'picante';
  late List<_OptionDraft> _options;
  int _expanded = 0;
  bool _uploading = false;

  @override
  void initState() {
    super.initState();
    final q = widget.question;
    _titleEs = TextEditingController(text: q?.titleEs ?? '');
    _titleEn = TextEditingController(text: q?.titleEn ?? '');
    _imageUrl = TextEditingController(text: q?.imageUrl ?? '');
    _type = q?.type ?? QuizQuestionType.single;
    _pool = q?.pool ?? 'core';
    _active = q?.active ?? true;
    _showIfProfile = q?.showIf?.profile;
    _showIfShare = q?.showIf?.minShare ?? 0.3;
    if (q?.slider != null) {
      _sliderMin = q!.slider!.min;
      _sliderMax = q.slider!.max;
      _sliderAttribute = q.slider!.attribute;
    }
    _options = q != null && q.options.isNotEmpty
        ? q.options.map(_OptionDraft.from).toList()
        : [for (final id in ['a', 'b', 'c', 'd']) _OptionDraft(id: id)];
  }

  @override
  void dispose() {
    _titleEs.dispose();
    _titleEn.dispose();
    _imageUrl.dispose();
    for (final o in _options) {
      o.dispose();
    }
    super.dispose();
  }

  String _nextOptionId() {
    final used = _options.map((o) => o.id).toSet();
    for (final c in 'abcdefghij'.split('')) {
      if (!used.contains(c)) return c;
    }
    return 'o${DateTime.now().millisecondsSinceEpoch}';
  }

  int get _sliderSteps => _sliderMax - _sliderMin + 1;

  void _addOption() {
    if (_options.length >= 6) return;
    setState(() {
      _options.add(_OptionDraft(id: _nextOptionId()));
      _expanded = _options.length - 1;
    });
  }

  void _removeOption(int i) {
    if (_options.length <= 2) {
      ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Cada pregunta necesita al menos 2 opciones')));
      return;
    }
    setState(() => _options.removeAt(i).dispose());
  }

  /// Ajusta la cantidad de opciones al tipo: 2 para "esto o aquello", una por valor en la barra.
  void _fitOptionsToType() {
    final target = _type == QuizQuestionType.thisOrThat
        ? 2
        : _type == QuizQuestionType.slider
            ? _sliderSteps
            : null;
    if (target == null) return;
    while (_options.length < target) {
      _options.add(_OptionDraft(id: _nextOptionId()));
    }
    while (_options.length > target) {
      _options.removeLast().dispose();
    }
  }

  Future<XFile?> _pick(String title, {required bool hasImage, required VoidCallback onRemove}) {
    return ImagePickerHelper.showImageSourceDialog(
      context: context,
      title: title,
      subtitle: 'Toma una foto o elige una de tu equipo',
      includeRemove: hasImage,
      onRemove: onRemove,
      imageQuality: 80,
      maxWidth: 1000,
    );
  }

  Future<String> _upload(XFile file, String name) async {
    final ref = FirebaseStorage.instance
        .ref()
        .child('quiz_images/${name}_${DateTime.now().millisecondsSinceEpoch}.jpg');
    final task = await ImagePickerHelper.uploadXFile(ref, file);
    return task.ref.getDownloadURL();
  }

  QuizQuestion _build({Map<String, String> imageUrls = const {}, String? questionImage}) {
    final q = widget.question;
    return QuizQuestion(
      id: q?.id ?? '',
      order: q?.order ?? widget.nextOrder,
      titleEs: _titleEs.text.trim(),
      titleEn: _titleEn.text.trim().isEmpty ? _titleEs.text.trim() : _titleEn.text.trim(),
      imageUrl: questionImage ?? _imageUrl.text.trim(),
      options: [for (final o in _options) o.toOption(imageUrls[o.id] ?? o.imageUrl.text.trim())],
      type: _type,
      active: _active,
      pool: _pool,
      showIf: _showIfProfile == null ? null : QuizShowIf(profile: _showIfProfile!, minShare: _showIfShare),
      slider: _type == QuizQuestionType.slider
          ? QuizSliderConfig(min: _sliderMin, max: _sliderMax, attribute: _sliderAttribute)
          : null,
    );
  }

  String? _validateShape() {
    if (_type == QuizQuestionType.thisOrThat && _options.length != 2) {
      return '"Esto o aquello" lleva exactamente 2 opciones.';
    }
    if (_type == QuizQuestionType.slider && _options.length != _sliderSteps) {
      return 'La barra va de $_sliderMin a $_sliderMax: necesita $_sliderSteps opciones, una por valor.';
    }
    if (_type != QuizQuestionType.slider &&
        _options.every((o) => o.weights.values.every((v) => v == 0)) &&
        _options.every((o) => o.picante == null && o.ambiente == null && o.horario == null && o.presupuesto == null)) {
      return 'Ninguna opción suma puntos ni tiene etiquetas: la pregunta no serviría para nada.';
    }
    return null;
  }

  void _simulate() {
    final draft = _build();
    final others = widget.allQuestions.where((q) => q.id != draft.id || draft.id.isEmpty).toList();
    showQuizSimulation(
      context,
      [...others, draft],
      note: 'Incluye los cambios de esta pregunta aunque todavía no los guardes.',
    );
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    final shapeError = _validateShape();
    if (shapeError != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(shapeError), backgroundColor: Colors.redAccent));
      return;
    }
    setState(() => _uploading = true);
    final urls = <String, String>{};
    String? questionImage;
    try {
      if (_localImage != null) questionImage = await _upload(_localImage!, 'quiz_question');
      for (final o in _options) {
        if (o.localImage != null) urls[o.id] = await _upload(o.localImage!, 'quiz_option_${o.id}');
      }
    } catch (e) {
      if (mounted) {
        setState(() => _uploading = false);
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('No se pudo subir la foto: $e'), backgroundColor: Colors.redAccent),
        );
      }
      return;
    }
    final question = _build(imageUrls: urls, questionImage: questionImage);
    if (!mounted) return;
    Navigator.pop(context);
    await widget.onSave(question);
  }

  InputDecoration _dec(String label, {String? hint}) => InputDecoration(
        labelText: label,
        hintText: hint,
        isDense: true,
        filled: true,
        fillColor: Colors.white,
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: _line)),
        enabledBorder:
            OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: _line)),
      );

  Widget _label(String text) => Padding(
        padding: const EdgeInsets.only(top: 18, bottom: 8),
        child: Text(text, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14, color: _ink)),
      );

  Widget _dropdown<T>({
    required String label,
    required T? value,
    required Map<T, String> items,
    required ValueChanged<T?> onChanged,
  }) {
    return DropdownButtonFormField<T?>(
      initialValue: value,
      isExpanded: true,
      decoration: _dec(label),
      items: [
        const DropdownMenuItem(value: null, child: Text('—')),
        for (final e in items.entries) DropdownMenuItem(value: e.key, child: Text(e.value)),
      ],
      onChanged: onChanged,
    );
  }

  @override
  Widget build(BuildContext context) {
    return Container(
      height: MediaQuery.of(context).size.height * 0.92,
      decoration: const BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.only(topLeft: Radius.circular(24), topRight: Radius.circular(24)),
      ),
      child: Column(
        children: [
          Container(
            padding: const EdgeInsets.fromLTRB(20, 10, 8, 10),
            decoration: const BoxDecoration(border: Border(bottom: BorderSide(color: _line))),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    widget.question == null ? 'Nueva Pregunta' : 'Editar Pregunta',
                    style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: _ink),
                  ),
                ),
                IconButton(icon: const Icon(Icons.close), onPressed: () => Navigator.pop(context)),
              ],
            ),
          ),
          Expanded(
            child: Form(
              key: _formKey,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
                children: [
                  _label('Pregunta'),
                  TextFormField(
                    controller: _titleEs,
                    decoration: _dec('Texto en español'),
                    validator: (v) => (v == null || v.trim().isEmpty) ? 'Escribe la pregunta' : null,
                  ),
                  const SizedBox(height: 10),
                  TextFormField(controller: _titleEn, decoration: _dec('Texto en inglés', hint: 'Si lo dejas vacío se usa el español')),
                  _buildQuestionImage(),
                  _label('Tipo de pregunta'),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final t in QuizQuestionType.values)
                        ChoiceChip(
                          label: Text(quizTypeLabel(t)),
                          selected: _type == t,
                          onSelected: (_) => setState(() {
                            _type = t;
                            _fitOptionsToType();
                          }),
                        ),
                    ],
                  ),
                  Padding(
                    padding: const EdgeInsets.only(top: 6),
                    child: Text(_typeHelp(), style: const TextStyle(fontSize: 12, color: _muted)),
                  ),
                  if (_type == QuizQuestionType.slider) _buildSliderConfig(),
                  _label('Dónde entra'),
                  Wrap(
                    spacing: 6,
                    children: [
                      ChoiceChip(
                        label: const Text('Principal'),
                        selected: _pool == 'core',
                        onSelected: (_) => setState(() => _pool = 'core'),
                      ),
                      ChoiceChip(
                        label: const Text('Extra'),
                        selected: _pool == 'extra',
                        onSelected: (_) => setState(() => _pool = 'extra'),
                      ),
                    ],
                  ),
                  const Padding(
                    padding: EdgeInsets.only(top: 6),
                    child: Text(
                      'Principal: entra en el sorteo de 8 preguntas. Extra: solo rellena si no alcanzan las principales.',
                      style: TextStyle(fontSize: 12, color: _muted),
                    ),
                  ),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('Activa', style: TextStyle(fontWeight: FontWeight.w600)),
                    subtitle: const Text('Si la apagas, no sale en el quiz pero queda guardada'),
                    value: _active,
                    onChanged: (v) => setState(() => _active = v),
                  ),
                  _buildShowIf(),
                  _label('Opciones (${_options.length})'),
                  for (var i = 0; i < _options.length; i++) _buildOptionEditor(i),
                  if (_type != QuizQuestionType.slider && _type != QuizQuestionType.thisOrThat && _options.length < 6)
                    TextButton.icon(onPressed: _addOption, icon: const Icon(Icons.add), label: const Text('Agregar opción')),
                ],
              ),
            ),
          ),
          Container(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 16),
            decoration: const BoxDecoration(border: Border(top: BorderSide(color: _line))),
            child: Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _uploading ? null : _simulate,
                    icon: const Icon(Icons.bar_chart, size: 18),
                    label: const Text('Simular'),
                    style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 14)),
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  flex: 2,
                  child: ElevatedButton.icon(
                    onPressed: _uploading ? null : _submit,
                    style: ElevatedButton.styleFrom(
                      backgroundColor: _ink,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                    ),
                    icon: _uploading
                        ? const SizedBox(
                            width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                        : const Icon(Icons.save, size: 18),
                    label: Text(_uploading ? 'Subiendo fotos…' : 'Guardar'),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  String _typeHelp() {
    switch (_type) {
      case QuizQuestionType.single:
        return 'Lista de opciones con emoji o foto. Se elige una.';
      case QuizQuestionType.imageChoice:
        return 'Cuadrícula de 2 columnas con foto grande. Ideal para platos: sube una foto por opción.';
      case QuizQuestionType.slider:
        return 'Una barra de valores. Cada valor usa la opción del mismo puesto (el primero, la opción 1).';
      case QuizQuestionType.thisOrThat:
        return 'Dos opciones lado a lado. Se responde con un toque.';
      case QuizQuestionType.multi:
        return 'Se pueden marcar hasta 2. Los puntos de las elegidas se reparten entre ellas.';
    }
  }

  Widget _buildQuestionImage() {
    final hasImage = _localImage != null || _imageUrl.text.trim().isNotEmpty;
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Row(
        children: [
          Expanded(
            child: TextFormField(
              controller: _imageUrl,
              decoration: _dec('Foto de la pregunta (opcional)', hint: 'URL o sube una'),
              onChanged: (_) => setState(() {}),
            ),
          ),
          const SizedBox(width: 8),
          if (_localImage != null)
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: SizedBox(width: 44, height: 44, child: ImagePickerHelper.preview(_localImage!, fit: BoxFit.cover)),
            ),
          IconButton(
            tooltip: 'Subir foto',
            icon: const Icon(Icons.add_photo_alternate_outlined),
            onPressed: () async {
              final file = await _pick('Foto de la pregunta',
                  hasImage: hasImage,
                  onRemove: () => setState(() {
                        _localImage = null;
                        _imageUrl.clear();
                      }));
              if (file != null) setState(() => _localImage = file);
            },
          ),
        ],
      ),
    );
  }

  Widget _buildSliderConfig() {
    const attrs = {'picante': 'Picante', 'presupuesto': 'Presupuesto'};
    return Padding(
      padding: const EdgeInsets.only(top: 12),
      child: Row(
        children: [
          Expanded(
            child: DropdownButtonFormField<int>(
              initialValue: _sliderMin,
              decoration: _dec('Desde'),
              items: [for (var v = 0; v <= 3; v++) DropdownMenuItem(value: v, child: Text('$v'))],
              onChanged: (v) => setState(() {
                _sliderMin = v ?? 0;
                if (_sliderMax <= _sliderMin) _sliderMax = _sliderMin + 1;
                _fitOptionsToType();
              }),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: DropdownButtonFormField<int>(
              key: ValueKey('max$_sliderMin'),
              initialValue: _sliderMax,
              decoration: _dec('Hasta'),
              items: [
                for (var v = _sliderMin + 1; v <= _sliderMin + 5; v++) DropdownMenuItem(value: v, child: Text('$v')),
              ],
              onChanged: (v) => setState(() {
                _sliderMax = v ?? _sliderMin + 1;
                _fitOptionsToType();
              }),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            flex: 2,
            child: DropdownButtonFormField<String>(
              initialValue: attrs.containsKey(_sliderAttribute) ? _sliderAttribute : 'picante',
              decoration: _dec('Guarda el valor en'),
              items: [for (final e in attrs.entries) DropdownMenuItem(value: e.key, child: Text(e.value))],
              onChanged: (v) => setState(() => _sliderAttribute = v ?? 'picante'),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildShowIf() {
    final enabled = _showIfProfile != null;
    return Container(
      margin: const EdgeInsets.only(top: 4),
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
      decoration: BoxDecoration(
        color: const Color(0xFFFAF5FF),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: const Color(0xFFE9D5FF)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: const Text('Solo si va ganando un perfil', style: TextStyle(fontWeight: FontWeight.w600)),
            subtitle: const Text('Pregunta de desempate: aparece a mitad del quiz si se cumple la condición'),
            value: enabled,
            onChanged: (v) => setState(() => _showIfProfile = v ? (_showIfProfile ?? 'aventurero') : null),
          ),
          if (enabled) ...[
            DropdownButtonFormField<String>(
              initialValue: _showIfProfile,
              decoration: _dec('Perfil'),
              items: [
                for (final p in hueQuitoProfiles) DropdownMenuItem(value: p.id, child: Text('${p.emoji} ${p.shortEs}')),
              ],
              onChanged: (v) => setState(() => _showIfProfile = v),
            ),
            const SizedBox(height: 8),
            Text(
              'Si ese perfil tiene al menos ${(_showIfShare * 100).round()} % de los puntos',
              style: const TextStyle(fontSize: 12.5, color: _ink),
            ),
            Slider(
              value: _showIfShare,
              min: 0.1,
              max: 0.6,
              divisions: 10,
              label: '${(_showIfShare * 100).round()} %',
              onChanged: (v) => setState(() => _showIfShare = v),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildOptionEditor(int i) {
    final o = _options[i];
    final open = _expanded == i;
    final summary = quizProfileIds
        .where((id) => o.weights[id]! > 0)
        .map((id) => '${_profile(id).emoji}${_fmt(o.weights[id]!)}')
        .join(' ');
    final title = _type == QuizQuestionType.slider
        ? 'Valor ${_sliderMin + i}'
        : 'Opción ${String.fromCharCode(65 + i)}';
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      decoration: BoxDecoration(
        color: const Color(0xFFF8FAFC),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: open ? AppTheme.primary.withValues(alpha: 0.5) : _line),
      ),
      child: Column(
        children: [
          InkWell(
            onTap: () => setState(() => _expanded = open ? -1 : i),
            borderRadius: BorderRadius.circular(14),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
              child: Row(
                children: [
                  Text(o.emoji.text.isEmpty ? '🍽️' : o.emoji.text, style: const TextStyle(fontSize: 20)),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          o.textEs.text.isEmpty ? title : '$title · ${o.textEs.text}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 13, color: _ink),
                        ),
                        Text(summary.isEmpty ? 'Sin puntos' : summary, style: const TextStyle(fontSize: 12, color: _muted)),
                      ],
                    ),
                  ),
                  if (_type != QuizQuestionType.slider && _type != QuizQuestionType.thisOrThat)
                    IconButton(
                      icon: const Icon(Icons.delete_outline, size: 20, color: Colors.redAccent),
                      tooltip: 'Quitar opción',
                      onPressed: () => _removeOption(i),
                    ),
                  Icon(open ? Icons.expand_less : Icons.expand_more, color: _muted),
                  const SizedBox(width: 6),
                ],
              ),
            ),
          ),
          if (open)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      SizedBox(
                        width: 70,
                        child: TextFormField(
                          controller: o.emoji,
                          textAlign: TextAlign.center,
                          decoration: _dec('Emoji'),
                          onChanged: (_) => setState(() {}),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextFormField(
                          controller: o.textEs,
                          decoration: _dec('Texto en español'),
                          onChanged: (_) => setState(() {}),
                          validator: (v) => (v == null || v.trim().isEmpty) ? 'Falta el texto' : null,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  TextFormField(controller: o.textEn, decoration: _dec('Texto en inglés')),
                  const SizedBox(height: 8),
                  _buildOptionImage(o),
                  const SizedBox(height: 12),
                  const Text('Puntos por perfil (0 a 3)',
                      style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5, color: _ink)),
                  for (final p in hueQuitoProfiles)
                    Row(
                      children: [
                        SizedBox(width: 108, child: Text('${p.emoji} ${p.shortEs}', style: const TextStyle(fontSize: 12.5))),
                        Expanded(
                          child: Slider(
                            value: o.weights[p.id]!,
                            min: 0,
                            max: 3,
                            divisions: 3,
                            activeColor: p.color,
                            label: _fmt(o.weights[p.id]!),
                            onChanged: (v) => setState(() => o.weights[p.id] = v),
                          ),
                        ),
                        SizedBox(
                          width: 20,
                          child: Text(_fmt(o.weights[p.id]!),
                              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 12.5)),
                        ),
                      ],
                    ),
                  const SizedBox(height: 6),
                  const Text('Etiquetas (no suman a perfiles, sirven para recomendar)',
                      style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12.5, color: _ink)),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: _dropdown<int>(
                          label: '🌶️ Picante',
                          value: o.picante,
                          items: const {0: '0 · Nada', 1: '1 · Poco', 2: '2 · Bastante', 3: '3 · Todo'},
                          onChanged: (v) => setState(() => o.picante = v),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _dropdown<String>(
                          label: 'Ambiente',
                          value: o.ambiente,
                          items: quizAmbienteLabels,
                          onChanged: (v) => setState(() => o.ambiente = v),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: _dropdown<String>(
                          label: 'Horario',
                          value: o.horario,
                          items: quizHorarioLabels,
                          onChanged: (v) => setState(() => o.horario = v),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: _dropdown<int>(
                          label: 'Presupuesto',
                          value: o.presupuesto,
                          items: quizPresupuestoLabels,
                          onChanged: (v) => setState(() => o.presupuesto = v),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _buildOptionImage(_OptionDraft o) {
    final hasImage = o.localImage != null || o.imageUrl.text.trim().isNotEmpty;
    Widget preview;
    if (o.localImage != null) {
      preview = ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: SizedBox(width: 48, height: 48, child: ImagePickerHelper.preview(o.localImage!, fit: BoxFit.cover)),
      );
    } else {
      preview = quizOptionVisual(
        QuizOption(id: o.id, textEs: '', textEn: '', emoji: o.emoji.text.isEmpty ? '🍽️' : o.emoji.text,
            imageUrl: o.imageUrl.text.trim().isEmpty ? null : o.imageUrl.text.trim()),
        size: 48,
        radius: 10,
      );
    }
    return Row(
      children: [
        preview,
        const SizedBox(width: 8),
        Expanded(
          child: TextFormField(
            controller: o.imageUrl,
            decoration: _dec('Foto (opcional)', hint: 'URL o sube una; sin foto se usa el emoji'),
            onChanged: (_) => setState(() => o.localImage = null),
          ),
        ),
        IconButton(
          tooltip: 'Subir foto de la opción',
          icon: const Icon(Icons.add_photo_alternate_outlined),
          onPressed: () async {
            final file = await _pick('Foto de la opción',
                hasImage: hasImage,
                onRemove: () => setState(() {
                      o.localImage = null;
                      o.imageUrl.clear();
                    }));
            if (file != null) setState(() => o.localImage = file);
          },
        ),
      ],
    );
  }
}
