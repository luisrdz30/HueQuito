import 'package:flutter/material.dart';
import 'package:hue_quito/utils/schedule_utils.dart';

/// Pregunta a qué días copiar el horario de [fromDay]. Devuelve los días elegidos o null si
/// se cancela. Sirve para el editor del admin y el del dueño.
Future<List<String>?> showScheduleCopyDialog(
  BuildContext context, {
  required String fromDay,
  required String value,
}) {
  final others = scheduleDaysEs.where((d) => d != fromDay).toList();
  // Por defecto: los días del mismo grupo (entre semana o fin de semana)
  final weekdays = scheduleDaysEs.sublist(0, 5);
  final weekend = scheduleDaysEs.sublist(5);
  final selected = <String>{...(weekdays.contains(fromDay) ? weekdays : weekend)}..remove(fromDay);

  return showDialog<List<String>>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setState) {
        Widget quick(String label, Iterable<String> days) => ActionChip(
              label: Text(label, style: const TextStyle(fontSize: 12)),
              onPressed: () => setState(() {
                selected
                  ..clear()
                  ..addAll(days.where((d) => d != fromDay));
              }),
            );
        final isClosed = value.trim().toLowerCase() == 'cerrado';
        return AlertDialog(
          title: Text('Copiar el horario del $fromDay'),
          content: SizedBox(
            width: 380,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isClosed ? 'Esos días quedarán cerrados.' : 'Esos días quedarán de $value.',
                  style: const TextStyle(fontSize: 13, color: Color(0xFF475569)),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    quick('Lun a Vie', weekdays),
                    quick('Sáb y Dom', weekend),
                    quick('Todos', scheduleDaysEs),
                    quick('Ninguno', const []),
                  ],
                ),
                const Divider(height: 22),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final d in others)
                      FilterChip(
                        label: Text(d),
                        selected: selected.contains(d),
                        onSelected: (v) => setState(() => v ? selected.add(d) : selected.remove(d)),
                      ),
                  ],
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
            ElevatedButton(
              onPressed: selected.isEmpty
                  ? null
                  : () => Navigator.pop(ctx, scheduleDaysEs.where(selected.contains).toList()),
              child: Text(selected.length == 1 ? 'Copiar a 1 día' : 'Copiar a ${selected.length} días'),
            ),
          ],
        );
      },
    ),
  );
}

/// Enlace chico "Copiar" que va debajo del nombre del día.
Widget scheduleCopyLink({required VoidCallback onTap}) => InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(6),
      child: const Padding(
        padding: EdgeInsets.symmetric(vertical: 3, horizontal: 2),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.content_copy, size: 12, color: Color(0xFF0284C7)),
            SizedBox(width: 3),
            Text('Copiar', style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: Color(0xFF0284C7))),
          ],
        ),
      ),
    );
