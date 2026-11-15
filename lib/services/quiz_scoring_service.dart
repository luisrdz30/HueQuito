import 'dart:math';

import 'package:hue_quito/models/gastronomic_profile.dart';
import 'package:hue_quito/models/user_food_profile.dart';

/// Lo que respondió el usuario en una pregunta.
class QuizAnswer {
  final String questionId;

  /// Opciones elegidas (una, o hasta dos en las preguntas `multi`).
  final List<String> optionIds;

  /// Valor elegido en las preguntas `slider`.
  final int? sliderValue;

  const QuizAnswer({required this.questionId, this.optionIds = const [], this.sliderValue});
}

/// Resultado del cálculo: puntos brutos, porcentajes, perfiles ganadores y atributos.
class QuizComputation {
  final Map<String, double> raw;
  final Map<String, double> shares;
  final String principal;
  final String? secundario;
  final int? picante;
  final String? ambiente;
  final String? horario;
  final int? presupuesto;

  const QuizComputation({
    required this.raw,
    required this.shares,
    required this.principal,
    this.secundario,
    this.picante,
    this.ambiente,
    this.horario,
    this.presupuesto,
  });

  UserFoodProfile toProfile({String? sector}) => UserFoodProfile(
        scores: shares,
        principal: principal,
        secundario: secundario,
        picante: picante,
        ambiente: ambiente,
        horario: horario,
        presupuesto: presupuesto,
        sector: sector,
        updatedAt: DateTime.now(),
      );
}

/// Cálculo del perfil gastronómico. Es Dart puro: no toca Firebase ni widgets.
class QuizScoringService {
  QuizScoringService._();

  /// Perfil que sale cuando ninguna respuesta sumó puntos.
  static const String defaultProfile = 'callejero';

  /// El secundario solo cuenta si tiene al menos este porcentaje del principal.
  static const double secondaryMinRatio = 0.6;

  /// Preguntas normales por quiz y máximo de preguntas condicionales.
  static const int coreQuestionCount = 8;
  static const int maxBranchQuestions = 2;

  /// Con muy pocas respuestas cualquier perfil pasa el 30 %: las ramas esperan a la tercera.
  static const int minAnswersForBranch = 3;

  /// En `multi` cada opción elegida suma la mitad de sus pesos.
  static const double multiOptionFactor = 0.5;

  static const _attributeKeys = ['picante', 'ambiente', 'horario', 'presupuesto'];

  // ---------------------------------------------------------------------------
  // Puntaje
  // ---------------------------------------------------------------------------

  static List<QuizOption> _pickedOptions(QuizQuestion q, QuizAnswer a) {
    if (q.type == QuizQuestionType.slider) {
      final value = a.sliderValue;
      if (value == null) return const [];
      final index = value - (q.slider?.min ?? 0);
      return (index >= 0 && index < q.options.length) ? [q.options[index]] : const [];
    }
    return [
      for (final id in a.optionIds)
        for (final o in q.options)
          if (o.id == id) o,
    ];
  }

  /// Puntos que aporta una respuesta a cada perfil.
  static Map<String, double> contribution(QuizQuestion q, QuizAnswer a) {
    final factor = q.type == QuizQuestionType.multi ? multiOptionFactor : 1.0;
    final out = <String, double>{};
    for (final o in _pickedOptions(q, a)) {
      o.weights.forEach((profile, w) {
        if (w > 0) out[profile] = (out[profile] ?? 0) + w * factor;
      });
    }
    return out;
  }

  /// Suma de todos los pesos elegidos, por perfil.
  static Map<String, double> rawScores(List<QuizQuestion> questions, List<QuizAnswer> answers) {
    final byId = {for (final q in questions) q.id: q};
    final raw = {for (final id in quizProfileIds) id: 0.0};
    for (final a in answers) {
      final q = byId[a.questionId];
      if (q == null) continue;
      contribution(q, a).forEach((p, w) => raw[p] = (raw[p] ?? 0) + w);
    }
    return raw;
  }

  /// Convierte los puntos en porcentajes (suman 1). Sin puntos, todo va al perfil por defecto.
  static Map<String, double> normalize(Map<String, double> raw) {
    final total = raw.values.fold<double>(0, (s, v) => s + v);
    if (total <= 0) {
      return {for (final id in raw.keys) id: id == defaultProfile ? 1.0 : 0.0}
        ..putIfAbsent(defaultProfile, () => 1.0);
    }
    return raw.map((k, v) => MapEntry(k, v / total));
  }

  /// Desempate: gana quien sumó más en la última respuesta que le dio puntos a alguno
  /// de los empatados; si siguen iguales, el que esté primero en la lista de perfiles.
  static String _breakTie(List<String> tied, List<Map<String, double>> contributions) {
    final ordered = _inListOrder(tied);
    for (final c in contributions.reversed) {
      double best = 0;
      for (final id in ordered) {
        best = max(best, c[id] ?? 0);
      }
      if (best <= 0) continue;
      return ordered.firstWhere((id) => (c[id] ?? 0) == best);
    }
    return ordered.first;
  }

  static List<String> _inListOrder(Iterable<String> ids) {
    final order = quizProfileIds;
    final list = ids.toList();
    int pos(String id) {
      final i = order.indexOf(id);
      return i < 0 ? order.length : i;
    }

    list.sort((a, b) => pos(a).compareTo(pos(b)));
    return list;
  }

  static String _top(Map<String, double> shares, Set<String> exclude, List<Map<String, double>> contributions) {
    final candidates = shares.keys.where((k) => !exclude.contains(k)).toList();
    final best = candidates.map((k) => shares[k]!).fold<double>(-1, max);
    final tied = candidates.where((k) => (shares[k]! - best).abs() < 1e-9).toList();
    return tied.length == 1 ? tied.first : _breakTie(tied, contributions);
  }

  /// El valor más elegido; si hay empate, el más reciente.
  static dynamic _mode(List<dynamic> values) {
    if (values.isEmpty) return null;
    final counts = <dynamic, int>{};
    for (final v in values) {
      counts[v] = (counts[v] ?? 0) + 1;
    }
    final top = counts.values.reduce(max);
    for (final v in values.reversed) {
      if (counts[v] == top) return v;
    }
    return values.last;
  }

  static int? _asInt(dynamic v) => v is num ? v.toInt() : int.tryParse(v?.toString() ?? '');

  static QuizComputation compute(List<QuizQuestion> questions, List<QuizAnswer> answers) {
    final byId = {for (final q in questions) q.id: q};
    final contributions = <Map<String, double>>[];
    final tagValues = {for (final k in _attributeKeys) k: <dynamic>[]};
    final sliderValues = <String, int>{};

    for (final a in answers) {
      final q = byId[a.questionId];
      if (q == null) continue;
      contributions.add(contribution(q, a));
      for (final o in _pickedOptions(q, a)) {
        o.tags.forEach((k, v) {
          if (tagValues.containsKey(k) && v != null && v.toString().isNotEmpty) tagValues[k]!.add(v);
        });
      }
      if (q.type == QuizQuestionType.slider && a.sliderValue != null) {
        sliderValues[q.slider?.attribute ?? 'picante'] = a.sliderValue!;
      }
    }

    final raw = rawScores(questions, answers);
    final shares = normalize(raw);
    final principal = _top(shares, const {}, contributions);

    String? secundario;
    final others = shares.keys.where((k) => k != principal);
    if (others.isNotEmpty) {
      final second = _top(shares, {principal}, contributions);
      final s = shares[second] ?? 0;
      if (s > 0 && s >= secondaryMinRatio * (shares[principal] ?? 0)) secundario = second;
    }

    // El slider manda sobre su atributo; el resto sale por moda
    final picante = sliderValues['picante'] ?? _asInt(_mode(tagValues['picante']!));
    final presupuesto = sliderValues['presupuesto'] ?? _asInt(_mode(tagValues['presupuesto']!));

    return QuizComputation(
      raw: raw,
      shares: shares,
      principal: principal,
      secundario: secundario,
      picante: picante,
      ambiente: _mode(tagValues['ambiente']!)?.toString(),
      horario: _mode(tagValues['horario']!)?.toString(),
      presupuesto: presupuesto,
    );
  }

  // ---------------------------------------------------------------------------
  // Qué preguntas se hacen
  // ---------------------------------------------------------------------------

  /// true si la pregunta debe aparecer con los porcentajes actuales.
  static bool shouldShow(QuizQuestion q, Map<String, double> currentShares) {
    final cond = q.showIf;
    if (cond == null) return true;
    final total = currentShares.values.fold<double>(0, (s, v) => s + v);
    if (total <= 0) return false;
    return (currentShares[cond.profile] ?? 0) >= cond.minShare;
  }

  /// Porcentajes con las respuestas que van hasta ahora (sin aplicar el perfil por defecto).
  static Map<String, double> currentShares(List<QuizQuestion> questions, List<QuizAnswer> answers) {
    final raw = rawScores(questions, answers);
    final total = raw.values.fold<double>(0, (s, v) => s + v);
    if (total <= 0) return raw;
    return raw.map((k, v) => MapEntry(k, v / total));
  }

  /// Preguntas condicionales que deben entrar ahora a la cola.
  static List<QuizQuestion> branchesToAdd({
    required List<QuizQuestion> allQuestions,
    required List<QuizAnswer> answers,
    required Set<String> alreadyQueued,
    int alreadyAddedBranches = 0,
  }) {
    final room = maxBranchQuestions - alreadyAddedBranches;
    if (room <= 0 || answers.length < minAnswersForBranch) return const [];
    final shares = currentShares(allQuestions, answers);
    final candidates = allQuestions
        .where((q) => q.active && q.isConditional && !alreadyQueued.contains(q.id) && shouldShow(q, shares))
        .toList()
      ..sort((a, b) => a.order.compareTo(b.order));
    return candidates.take(room).toList();
  }

  static bool _hasTag(QuizQuestion q, String key) => q.options.any((o) => o.tags.containsKey(key));

  static bool isSpicyQuestion(QuizQuestion q) =>
      (q.type == QuizQuestionType.slider && (q.slider?.attribute ?? 'picante') == 'picante') ||
      _hasTag(q, 'picante');
  static bool isAmbienteQuestion(QuizQuestion q) => _hasTag(q, 'ambiente');
  static bool isHorarioQuestion(QuizQuestion q) => _hasTag(q, 'horario');

  /// Elige las preguntas normales del quiz. Si hay más de [count] core activas, sortea [count]
  /// asegurando una de ají, una de ambiente y una de horario. Si hay menos, completa con extras.
  /// Devuelve las preguntas en su orden configurado.
  static List<QuizQuestion> selectCoreQuestions(
    List<QuizQuestion> all, {
    int count = coreQuestionCount,
    Random? random,
  }) {
    final rnd = random ?? Random();
    final normal = all.where((q) => q.active && !q.isConditional).toList();
    final core = normal.where((q) => q.pool != 'extra').toList();
    final extra = normal.where((q) => q.pool == 'extra').toList();

    List<QuizQuestion> chosen;
    if (core.length <= count) {
      extra.shuffle(rnd);
      chosen = [...core, ...extra.take(count - core.length)];
    } else {
      final pool = [...core]..shuffle(rnd);
      chosen = [];
      for (final need in [isSpicyQuestion, isAmbienteQuestion, isHorarioQuestion]) {
        if (chosen.any(need)) continue;
        final match = pool.where((q) => need(q) && !chosen.contains(q));
        if (match.isNotEmpty) chosen.add(match.first);
      }
      for (final q in pool) {
        if (chosen.length >= count) break;
        if (!chosen.contains(q)) chosen.add(q);
      }
    }
    chosen.sort((a, b) => a.order.compareTo(b.order));
    return chosen;
  }
}
