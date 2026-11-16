/// Horarios de las huecas.
///
/// En Firestore conviven tres formatos: días en español ("Lunes"), en inglés ("monday" o
/// "Monday") y el viejo resumido ("lunes_a_viernes", "sabado_domingo"). Algunas huecas tienen
/// mezcla de español e inglés porque los editores agregaban los días en español sin quitar los
/// otros. Aquí se lee todo a un solo formato (días en español) y se arma lo que se guarda.
library;

const List<String> scheduleDaysEs = ['Lunes', 'Martes', 'Miércoles', 'Jueves', 'Viernes', 'Sábado', 'Domingo'];
const List<String> scheduleDaysEn = ['monday', 'tuesday', 'wednesday', 'thursday', 'friday', 'saturday', 'sunday'];

String _cap(String s) => s.isEmpty ? s : s[0].toUpperCase() + s.substring(1);

String? _clean(dynamic v) {
  final s = v?.toString().trim();
  return (s == null || s.isEmpty) ? null : s;
}

/// Horario del día [index] (0 = lunes). Prioridad: español (es lo que guardan los editores
/// actuales, o sea lo más reciente), luego inglés, luego el formato resumido viejo.
String? scheduleForDay(Map<dynamic, dynamic> raw, int index) {
  final es = scheduleDaysEs[index];
  final en = scheduleDaysEn[index];
  return _clean(raw[es]) ??
      _clean(raw[es.toLowerCase()]) ??
      _clean(raw[_cap(en)]) ??
      _clean(raw[en]) ??
      (index < 5 ? _clean(raw['lunes_a_viernes']) : _clean(raw['sabado_domingo']));
}

/// Los 7 días con clave en español. Los días sin dato no aparecen (no se inventan horas).
Map<String, String> normalizeSchedule(Map<dynamic, dynamic>? raw) {
  if (raw == null || raw.isEmpty) return {};
  return {
    for (var i = 0; i < 7; i++)
      if (scheduleForDay(raw, i) != null) scheduleDaysEs[i]: scheduleForDay(raw, i)!,
  };
}

/// Claves que no son días en español. Al guardar con merge se borran para que no queden
/// horarios repetidos (el de inglés taparía o contradiría al nuevo).
List<String> staleScheduleKeys(Map<dynamic, dynamic>? raw) {
  if (raw == null) return const [];
  return raw.keys.map((k) => k.toString()).where((k) => !scheduleDaysEs.contains(k)).toList();
}

const List<String> _shortEs = ['Lun', 'Mar', 'Mié', 'Jue', 'Vie', 'Sáb', 'Dom'];

/// Resumen corto que junta días seguidos con el mismo horario:
/// "Lun a Vie 08:00 - 18:00 · Sáb 09:00 - 14:00 · Dom cerrado".
String summarizeSchedule(Map<dynamic, dynamic>? raw) {
  final s = normalizeSchedule(raw);
  if (s.isEmpty) return 'Sin horario';
  String label(int i) => s[scheduleDaysEs[i]] ?? 'sin dato';
  final parts = <String>[];
  var start = 0;
  for (var i = 1; i <= 7; i++) {
    if (i == 7 || label(i) != label(start)) {
      final days = start == i - 1 ? _shortEs[start] : (i - 1 - start == 1 ? '${_shortEs[start]} y ${_shortEs[i - 1]}' : '${_shortEs[start]} a ${_shortEs[i - 1]}');
      final v = label(start);
      parts.add('$days ${v.toLowerCase() == 'cerrado' ? 'cerrado' : v}');
      start = i;
    }
  }
  return parts.join(' · ');
}
