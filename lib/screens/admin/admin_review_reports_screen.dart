import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hue_quito/providers/data_provider.dart';
import 'package:hue_quito/repositories/review_moderation_repository.dart';

/// El admin revisa las reseñas denunciadas: las borra o descarta la denuncia.
class AdminReviewReportsScreen extends ConsumerStatefulWidget {
  const AdminReviewReportsScreen({super.key});

  @override
  ConsumerState<AdminReviewReportsScreen> createState() => _AdminReviewReportsScreenState();
}

class _AdminReviewReportsScreenState extends ConsumerState<AdminReviewReportsScreen> {
  final Set<String> _busy = {};

  Future<void> _dismiss(ReviewReport report) => _run(report, () {
        return ref.read(reviewModerationRepositoryProvider).resolve(report, ReviewReport.dismissed);
      }, 'Denuncia descartada');

  Future<void> _removeReview(ReviewReport report) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('¿Eliminar la reseña?'),
        content: const Text('Se borrará para todos y se recalculará la calificación de la hueca.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
          ElevatedButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Eliminar')),
        ],
      ),
    );
    if (confirmed != true) return;
    await _run(report, () async {
      await ref.read(huecaRepositoryProvider).deleteReview(report.huecaId, report.reviewId);
      await ref.read(reviewModerationRepositoryProvider).resolve(report, ReviewReport.removed);
      ref.invalidate(globalReviewsProvider);
    }, 'Reseña eliminada');
  }

  Future<void> _run(ReviewReport report, Future<void> Function() action, String done) async {
    setState(() => _busy.add(report.id));
    try {
      await action();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(done)));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('No se pudo completar. Intenta de nuevo.'), backgroundColor: Colors.redAccent),
        );
      }
    } finally {
      if (mounted) setState(() => _busy.remove(report.id));
    }
  }

  @override
  Widget build(BuildContext context) {
    final reportsAsync = ref.watch(pendingReviewReportsProvider);
    return Scaffold(
      appBar: AppBar(title: const Text('Reseñas denunciadas')),
      body: reportsAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => const Center(child: Text('No se pudieron cargar las denuncias.')),
        data: (reports) {
          if (reports.isEmpty) {
            return const Center(child: Text('No hay denuncias pendientes'));
          }
          return ListView.builder(
            padding: const EdgeInsets.all(16),
            itemCount: reports.length,
            itemBuilder: (context, index) => _card(reports[index]),
          );
        },
      ),
    );
  }

  Widget _card(ReviewReport report) {
    final busy = _busy.contains(report.id);
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(report.reasonLabel(), style: const TextStyle(fontWeight: FontWeight.bold, color: Colors.redAccent)),
            const SizedBox(height: 6),
            Text('Autor: ${report.reviewerName}', style: const TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 6),
            Text(report.comment.isEmpty ? '(Reseña sin comentario)' : report.comment),
            const SizedBox(height: 10),
            Row(
              mainAxisAlignment: MainAxisAlignment.end,
              children: [
                TextButton(onPressed: busy ? null : () => _dismiss(report), child: const Text('Descartar')),
                const SizedBox(width: 8),
                ElevatedButton(onPressed: busy ? null : () => _removeReview(report), child: const Text('Eliminar reseña')),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
