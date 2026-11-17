import 'dart:math';

import 'package:hue_quito/models/gastronomic_profile.dart';
import 'package:hue_quito/models/quito_zones.dart';
import 'package:hue_quito/models/user_food_profile.dart';
import 'package:hue_quito/repositories/hueca_repository.dart';

/// Un factor que sumó al puntaje de una hueca, con su frase para el motivo.
class RecommendationFactor {
  final String key;
  final double contribution;
  final String reasonEs;
  final String reasonEn;

  const RecommendationFactor(this.key, this.contribution, this.reasonEs, this.reasonEn);
}

class HuecaRecommendation {
  final Hueca hueca;
  final double score;
  final List<RecommendationFactor> factors;

  const HuecaRecommendation({required this.hueca, required this.score, required this.factors});

  /// "Porque eres Sopero y te gusta el ambiente de mercado", con los 1 o 2 factores que más aportaron.
  String reason(bool isEn) {
    final top = factors.where((f) => f.contribution > 0).take(2).toList();
    if (top.isEmpty) {
      return isEn ? 'A well-rated hueca to get started' : 'Una hueca bien calificada para empezar';
    }
    final parts = top.map((f) => isEn ? f.reasonEn : f.reasonEs).toList();
    return isEn ? 'Because ${parts.join(' and ')}' : 'Porque ${parts.join(' y ')}';
  }
}

/// Recomienda huecas según el perfil gastronómico del usuario. Dart puro y testeable.
class HuecaRecommender {
  HuecaRecommender._();

  // Pesos del puntaje: perfil, atributos y sector (suman 1)
  static const double weightProfile = 0.70;
  static const double weightAttributes = 0.20;
  static const double weightSector = 0.10;

  /// Bono de sector cuando el usuario eligió "Otro sector" / "Todo Quito".
  static const double otherSectorBonus = 0.5;

  static const int defaultLimit = 5;

  static const Map<String, List<String>> _ambienteLabels = {
    'mercado': ['de mercado', 'market'],
    'barrio': ['de barrio', 'neighborhood'],
    'al_paso': ['al paso', 'grab-and-go'],
    'cafeteria': ['de cafetería', 'café'],
  };

  static const Map<String, List<String>> _horarioLabels = {
    'desayuno': ['el desayuno', 'breakfast'],
    'almuerzo': ['el almuerzo', 'lunch'],
    'tarde': ['la media tarde', 'an afternoon snack'],
    'noche': ['la noche', 'a late bite'],
  };

  /// Palabras que delatan cada perfil cuando la hueca todavía no tiene la etiqueta `perfil`.
  static const Map<String, List<String>> _profileKeywords = {
    'sopero': ['sopa', 'caldo', 'locro', 'yahuarlocro', 'yaguarlocro', 'encebollado', 'sancocho', 'fanesca'],
    'carnivoro': ['hornado', 'fritada', 'cerdo', 'carne', 'asado', 'parrillada', 'churrasco', 'costilla'],
    'callejero': ['salchipapa', 'hamburguesa', 'pollo frito', 'broaster', 'alitas', 'comida rapida', 'hot dog'],
    'dulcero': ['dulce', 'postre', 'helado', 'higos', 'pristino', 'quesadilla', 'espumilla', 'pastel'],
    'picador': ['empanada', 'humita', 'tamal', 'quimbolito', 'morocho', 'snack', 'antojito'],
    'aventurero': ['tripa mishqui', 'guatita', 'cuy', 'menudencia', 'caldo de 31', 'mercado', 'ceviche'],
  };

  static final Map<String, Map<String, double>> _inferredCache = {};

  /// Perfil de la hueca: el que puso el admin o, si no hay, uno estimado por sus tags, plato y menú.
  /// Cada perfil vale 1 si alguna de sus palabras aparece. Así las recomendaciones funcionan
  /// antes de etiquetar las huecas a mano.
  static Map<String, double> effectivePerfil(Hueca hueca) {
    if (hueca.perfil.isNotEmpty) return hueca.perfil;
    final key = '${hueca.id}|${hueca.name}|${hueca.tags.join(',')}';
    return _inferredCache.putIfAbsent(key, () {
      final out = <String, double>{};
      _profileKeywords.forEach((profile, words) {
        if (words.any((w) => hueca.matchesSearch(w, checkVariations: false))) out[profile] = 1.0;
      });
      return out;
    });
  }

  /// Similitud coseno entre dos vectores de perfiles (0 a 1).
  static double cosine(Map<String, double> a, Map<String, double> b) {
    double dot = 0, na = 0, nb = 0;
    for (final k in {...a.keys, ...b.keys}) {
      final x = a[k] ?? 0, y = b[k] ?? 0;
      dot += x * y;
      na += x * x;
      nb += y * y;
    }
    if (na == 0 || nb == 0) return 0;
    return dot / (sqrt(na) * sqrt(nb));
  }

  /// Qué tanto encaja el perfil de la hueca con el usuario (0 a 1). La mitad es el coseno de los
  /// dos vectores y la otra mitad es el peso que la hueca da al perfil principal del usuario.
  /// Sin esa segunda mitad, a un Dulcero con callejero y picador cerca le salía primero un local
  /// de tacos, porque el coseno de perfiles mezclados casi no separa y el horario o el sector
  /// terminaban decidiendo.
  static double profileMatch(UserFoodProfile user, Map<String, double> perfil) {
    final principal = (perfil[user.principal] ?? 0).clamp(0.0, 1.0);
    return 0.5 * cosine(user.scores, perfil) + 0.5 * principal;
  }

  static bool _isOtherSector(String? sector) {
    final s = (sector ?? '').trim().toLowerCase();
    return s.isEmpty || s == 'todo quito' || s == 'all quito' || s == 'otro' || s == 'other';
  }

  static HuecaRecommendation score(UserFoodProfile user, Hueca hueca) {
    final factors = <RecommendationFactor>[];

    // 1. Perfil
    double profilePart = 0;
    final perfil = effectivePerfil(hueca);
    if (perfil.isNotEmpty) {
      final sim = profileMatch(user, perfil);
      profilePart = weightProfile * sim;
      // El motivo nombra el perfil del usuario que más pesa en esta hueca
      String? bestId;
      double best = 0;
      for (final e in user.scores.entries) {
        final v = e.value * (perfil[e.key] ?? 0);
        if (v > best) {
          best = v;
          bestId = e.key;
        }
      }
      final p = profileById(bestId ?? user.principal);
      if (p != null && profilePart > 0) {
        factors.add(RecommendationFactor(
          'perfil',
          profilePart,
          'eres ${p.shortEs}',
          "you're ${RegExp('^[AEIOU]').hasMatch(p.shortEn) ? 'an' : 'a'} ${p.shortEn}",
        ));
      }
    }

    // 2. Atributos (se ignoran los que falten en el usuario o en la hueca)
    final attr = <RecommendationFactor>[];
    final attrValues = <double>[];
    if (user.ambiente != null && hueca.ambiente != null) {
      final match = user.ambiente == hueca.ambiente ? 1.0 : 0.0;
      attrValues.add(match);
      final label = _ambienteLabels[user.ambiente] ?? [user.ambiente!, user.ambiente!];
      attr.add(RecommendationFactor('ambiente', match, 'te gusta el ambiente ${label[0]}', 'you like the ${label[1]} vibe'));
    }
    if (user.horario != null && hueca.horario.isNotEmpty) {
      final match = hueca.horario.contains(user.horario) ? 1.0 : 0.0;
      attrValues.add(match);
      final label = _horarioLabels[user.horario] ?? [user.horario!, user.horario!];
      attr.add(RecommendationFactor('horario', match, 'es ideal para ${label[0]}', "it's great for ${label[1]}"));
    }
    if (user.picante != null && hueca.picante != null) {
      final v = 1 - (user.picante! - hueca.picante!).abs() / 3;
      attrValues.add(v);
      attr.add(RecommendationFactor('picante', v, 'tiene el ají que te gusta', 'it has the heat you like'));
    }
    if (user.presupuesto != null && hueca.presupuesto != null) {
      final v = 1 - (user.presupuesto! - hueca.presupuesto!).abs() / 2;
      attrValues.add(v);
      attr.add(RecommendationFactor('presupuesto', v, 'va con tu presupuesto', 'it fits your budget'));
    }
    double attrPart = 0;
    if (attrValues.isNotEmpty) {
      final avg = attrValues.reduce((a, b) => a + b) / attrValues.length;
      attrPart = weightAttributes * avg;
      // Cada atributo aporta su parte del promedio
      for (final f in attr) {
        factors.add(RecommendationFactor(
          f.key,
          weightAttributes * f.contribution / attrValues.length,
          f.reasonEs,
          f.reasonEn,
        ));
      }
    }

    // 3. Sector
    double sectorPart = 0;
    if (_isOtherSector(user.sector)) {
      sectorPart = weightSector * otherSectorBonus;
    } else {
      final userZone = normalizeQuitoZone(user.sector) ?? user.sector;
      final huecaZone = normalizeQuitoZone(hueca.sector) ?? normalizeQuitoZone(hueca.address);
      if (huecaZone != null && huecaZone == userZone) {
        sectorPart = weightSector;
        factors.add(RecommendationFactor('sector', sectorPart, 'queda en tu zona', "it's in your area"));
      }
    }

    factors.sort((a, b) => b.contribution.compareTo(a.contribution));
    return HuecaRecommendation(hueca: hueca, score: profilePart + attrPart + sectorPart, factors: factors);
  }

  /// Las [limit] huecas activas que mejor encajan, de mayor a menor puntaje.
  /// A igual puntaje se prefiere la mejor calificada.
  static List<HuecaRecommendation> recommend(
    UserFoodProfile user,
    List<Hueca> huecas, {
    int limit = defaultLimit,
  }) {
    final scored = huecas.where((h) => h.isActive).map((h) => score(user, h)).toList()
      ..sort((a, b) {
        final byScore = b.score.compareTo(a.score);
        if (byScore != 0) return byScore;
        return b.hueca.rating.compareTo(a.hueca.rating);
      });
    return scored.take(limit).toList();
  }
}
