import 'quiz_profiles.dart';

export 'quiz_profiles.dart';

/// Tipos de pregunta del quiz.
enum QuizQuestionType { single, imageChoice, slider, thisOrThat, multi }

QuizQuestionType quizTypeFromString(String? raw) {
  switch (raw) {
    case 'image_choice':
      return QuizQuestionType.imageChoice;
    case 'slider':
      return QuizQuestionType.slider;
    case 'this_or_that':
      return QuizQuestionType.thisOrThat;
    case 'multi':
      return QuizQuestionType.multi;
    default:
      return QuizQuestionType.single;
  }
}

String quizTypeToString(QuizQuestionType type) {
  switch (type) {
    case QuizQuestionType.imageChoice:
      return 'image_choice';
    case QuizQuestionType.slider:
      return 'slider';
    case QuizQuestionType.thisOrThat:
      return 'this_or_that';
    case QuizQuestionType.multi:
      return 'multi';
    case QuizQuestionType.single:
      return 'single';
  }
}

/// Lee un mapa de pesos {perfil: número} desde Firestore, ignorando valores raros.
Map<String, double> _readWeights(dynamic raw) {
  if (raw is! Map) return {};
  final out = <String, double>{};
  raw.forEach((k, v) {
    final n = v is num ? v.toDouble() : double.tryParse(v?.toString() ?? '');
    if (n != null && n > 0) out[k.toString()] = n;
  });
  return out;
}

class QuizOption {
  final String id;
  final String textEs;
  final String textEn;
  final String emoji;
  final String? imageUrl;

  /// Puntos que reparte la opción entre perfiles (0 a 3 por perfil).
  final Map<String, double> weights;

  /// Atributos que no son perfil: picante (0-3), ambiente, horario, presupuesto (1-3).
  final Map<String, dynamic> tags;

  QuizOption({
    required this.id,
    required this.textEs,
    required this.textEn,
    required this.emoji,
    String? profileId,
    Map<String, num>? weights,
    this.imageUrl,
    Map<String, dynamic>? tags,
  })  : weights = weights != null
            ? weights.map((k, v) => MapEntry(k, v.toDouble()))
            : {(profileId ?? 'aventurero'): 1.0},
        tags = tags ?? const {};

  String text(bool isEn) => isEn ? textEn : textEs;

  /// Perfil que más suma esta opción (lo usa el admin viejo y la app v5).
  String get profileId {
    String? best;
    double bestValue = -1;
    for (final id in quizProfileIds) {
      final v = weights[id] ?? 0;
      if (v > bestValue) {
        best = id;
        bestValue = v;
      }
    }
    if (bestValue <= 0) {
      return weights.isNotEmpty ? weights.keys.first : 'aventurero';
    }
    return best!;
  }

  Map<String, dynamic> toMap() => {
        'id': id,
        'text_es': textEs,
        'text_en': textEn,
        'emoji': emoji,
        'imageUrl': imageUrl,
        'weights': weights,
        'tags': tags,
        // Se guarda también el perfil principal, para leerlo de un vistazo
        'profileId': profileId,
      };

  /// Acepta el formato nuevo (text_es, weights) y el viejo (textEs, profileId).
  factory QuizOption.fromMap(Map<String, dynamic> map, [String? fallbackId]) {
    // Si trae 'weights' es formato nuevo (aunque esté vacío: esa opción no suma puntos)
    final weights = map['weights'] is Map ? _readWeights(map['weights']) : null;
    return QuizOption(
      id: map['id']?.toString() ?? fallbackId ?? '',
      textEs: (map['text_es'] ?? map['textEs'])?.toString() ?? '',
      textEn: (map['text_en'] ?? map['textEn'])?.toString() ?? '',
      emoji: map['emoji']?.toString() ?? '🍽️',
      imageUrl: (map['imageUrl']?.toString().isNotEmpty ?? false) ? map['imageUrl'].toString() : null,
      weights: weights,
      profileId: map['profileId']?.toString() ?? 'aventurero',
      tags: map['tags'] is Map ? Map<String, dynamic>.from(map['tags'] as Map) : null,
    );
  }

  QuizOption copyWith({
    String? id,
    String? textEs,
    String? textEn,
    String? emoji,
    String? imageUrl,
    Map<String, num>? weights,
    Map<String, dynamic>? tags,
  }) =>
      QuizOption(
        id: id ?? this.id,
        textEs: textEs ?? this.textEs,
        textEn: textEn ?? this.textEn,
        emoji: emoji ?? this.emoji,
        imageUrl: imageUrl ?? this.imageUrl,
        weights: weights ?? this.weights,
        tags: tags ?? this.tags,
      );
}

/// Condición para que una pregunta aparezca: el perfil debe tener al menos [minShare] del total.
class QuizShowIf {
  final String profile;
  final double minShare;

  const QuizShowIf({required this.profile, required this.minShare});

  Map<String, dynamic> toMap() => {'profile': profile, 'minShare': minShare};

  static QuizShowIf? fromMap(dynamic raw) {
    if (raw is! Map || raw['profile'] == null) return null;
    final share = raw['minShare'];
    return QuizShowIf(
      profile: raw['profile'].toString(),
      minShare: share is num ? share.toDouble() : double.tryParse(share?.toString() ?? '') ?? 0.3,
    );
  }
}

/// Configuración de una pregunta tipo slider. Cada valor del slider usa la opción del mismo
/// índice (valor - min) para sumar pesos, y además guarda el valor en el atributo indicado.
class QuizSliderConfig {
  final int min;
  final int max;
  final String attribute;

  const QuizSliderConfig({this.min = 0, this.max = 3, this.attribute = 'picante'});

  Map<String, dynamic> toMap() => {'min': min, 'max': max, 'attribute': attribute};

  static QuizSliderConfig? fromMap(dynamic raw) {
    if (raw is! Map) return null;
    int readInt(dynamic v, int fallback) => v is num ? v.toInt() : int.tryParse(v?.toString() ?? '') ?? fallback;
    return QuizSliderConfig(
      min: readInt(raw['min'], 0),
      max: readInt(raw['max'], 3),
      attribute: raw['attribute']?.toString() ?? 'picante',
    );
  }
}

class QuizQuestion {
  final String id;
  final int order;
  final String titleEs;
  final String titleEn;
  final String imageUrl;
  final List<QuizOption> options;
  final QuizQuestionType type;
  final bool active;

  /// 'core' (entra en el sorteo de las 8) o 'extra' (solo completa si faltan core).
  final String pool;
  final QuizShowIf? showIf;
  final QuizSliderConfig? slider;

  QuizQuestion({
    required this.id,
    required this.order,
    required this.titleEs,
    required this.titleEn,
    required this.imageUrl,
    required this.options,
    this.type = QuizQuestionType.single,
    this.active = true,
    this.pool = 'core',
    this.showIf,
    this.slider,
  });

  String title(bool isEn) => isEn ? titleEn : titleEs;
  bool get isConditional => showIf != null;

  Map<String, dynamic> toMap() => {
        'id': id,
        'order': order,
        'active': active,
        'type': quizTypeToString(type),
        'text_es': titleEs,
        'text_en': titleEn,
        'imageUrl': imageUrl,
        'pool': pool,
        'showIf': showIf?.toMap(),
        'options': options.map((o) => o.toMap()).toList(),
        if (slider != null) 'slider': slider!.toMap(),
        'version': 2,
      };

  /// Acepta el formato nuevo y el viejo (titleEs, una opción = un perfil).
  factory QuizQuestion.fromMap(Map<String, dynamic> map, String docId) {
    final rawOptions = map['options'] as List<dynamic>? ?? [];
    final type = quizTypeFromString(map['type']?.toString());
    return QuizQuestion(
      id: docId,
      order: map['order'] is int ? map['order'] as int : int.tryParse(map['order']?.toString() ?? '0') ?? 0,
      titleEs: (map['text_es'] ?? map['titleEs'])?.toString() ?? '',
      titleEn: (map['text_en'] ?? map['titleEn'])?.toString() ?? '',
      imageUrl: map['imageUrl']?.toString() ?? '',
      options: [
        for (var i = 0; i < rawOptions.length; i++)
          if (rawOptions[i] is Map) QuizOption.fromMap(Map<String, dynamic>.from(rawOptions[i] as Map), 'o$i'),
      ],
      type: type,
      active: map['active'] != false,
      pool: map['pool']?.toString() == 'extra' ? 'extra' : 'core',
      showIf: QuizShowIf.fromMap(map['showIf']),
      slider: QuizSliderConfig.fromMap(map['slider']) ??
          (type == QuizQuestionType.slider ? const QuizSliderConfig() : null),
    );
  }

  QuizQuestion copyWith({
    String? id,
    int? order,
    String? titleEs,
    String? titleEn,
    String? imageUrl,
    List<QuizOption>? options,
    QuizQuestionType? type,
    bool? active,
    String? pool,
    QuizShowIf? showIf,
    bool clearShowIf = false,
    QuizSliderConfig? slider,
  }) {
    return QuizQuestion(
      id: id ?? this.id,
      order: order ?? this.order,
      titleEs: titleEs ?? this.titleEs,
      titleEn: titleEn ?? this.titleEn,
      imageUrl: imageUrl ?? this.imageUrl,
      options: options ?? this.options,
      type: type ?? this.type,
      active: active ?? this.active,
      pool: pool ?? this.pool,
      showIf: clearShowIf ? null : (showIf ?? this.showIf),
      slider: slider ?? this.slider,
    );
  }
}

final List<QuizQuestion> defaultQuizQuestions = [
  QuizQuestion(
    id: 'default_q1',
    order: 1,
    titleEs: 'Es domingo por la mañana y el cuerpo lo sabe, ¿qué te pide el estómago?',
    titleEn: 'It is Sunday morning, what is your stomach craving?',
    imageUrl: 'https://images.unsplash.com/photo-1547592180-85f173990554?w=800&auto=format&fit=crop&q=80',
    options: [
      QuizOption(
        id: 'q1_o1',
        textEs: 'Un caldito caliente "levanta muertos"',
        textEn: 'A hot "reviving" broth',
        profileId: 'sopero',
        emoji: '🥣',
      ),
      QuizOption(
        id: 'q1_o2',
        textEs: 'Un hornado o fritada con harto mote',
        textEn: 'A big plate of roast pork and mote',
        profileId: 'carnivoro',
        emoji: '🍖',
      ),
      QuizOption(
        id: 'q1_o3',
        textEs: 'Algo dulce, quesadilla o pan con café',
        textEn: 'Something sweet with hot fresh coffee',
        profileId: 'dulcero',
        emoji: '☕',
      ),
      QuizOption(
        id: 'q1_o4',
        textEs: 'Lo más auténtico que haya en el mercado',
        textEn: 'Whatever authentic spot the local market has',
        profileId: 'aventurero',
        emoji: '🎪',
      ),
    ],
  ),
  QuizQuestion(
    id: 'default_q2',
    order: 2,
    titleEs: 'Seamos sinceros... ¿qué tanto ají le pones a la comida?',
    titleEn: 'Be honest... how much spicy sauce do you add?',
    imageUrl: 'https://images.unsplash.com/photo-1596797038530-2c107229654b?w=800&auto=format&fit=crop&q=80',
    options: [
      QuizOption(
        id: 'q2_o1',
        textEs: 'Cero ají, prefiero cuidar mi estómago',
        textEn: 'No spicy sauce, prefer to protect my stomach',
        profileId: 'picador',
        emoji: '🛑',
      ),
      QuizOption(
        id: 'q2_o2',
        textEs: 'Solo un chorrito para realzar el caldo',
        textEn: 'Just a few drops to bring out the soup flavor',
        profileId: 'sopero',
        emoji: '🤏',
      ),
      QuizOption(
        id: 'q2_o3',
        textEs: 'En las papas o hamburguesas, ¡bastante!',
        textEn: 'On fries or street burgers, plenty of it!',
        profileId: 'callejero',
        emoji: '🍟',
      ),
      QuizOption(
        id: 'q2_o4',
        textEs: '¡Póngale ají de la casa con pepa y con todo!',
        textEn: 'Put the house spicy sauce with seeds and all!',
        profileId: 'aventurero',
        emoji: '🔥',
      ),
    ],
  ),
  QuizQuestion(
    id: 'default_q3',
    order: 3,
    titleEs: '¿Qué ambiente prefieres para comer bien rico?',
    titleEn: 'What atmosphere do you prefer for great food?',
    imageUrl: 'https://images.unsplash.com/photo-1555396273-367ea4eb4db5?w=800&auto=format&fit=crop&q=80',
    options: [
      QuizOption(
        id: 'q3_o1',
        textEs: 'El mercado popular, bullicioso y auténtico',
        textEn: 'The traditional market, buzzing and lively',
        profileId: 'aventurero',
        emoji: '🗣️',
      ),
      QuizOption(
        id: 'q3_o2',
        textEs: 'Una hueca clásica de barrio, tranquilo',
        textEn: 'A cozy neighborhood spot, relaxing vibe',
        profileId: 'picador',
        emoji: '🏡',
      ),
      QuizOption(
        id: 'q3_o3',
        textEs: 'Al paso, rápido y contundente sin rodeos',
        textEn: 'Quick street counter, fast and hearty',
        profileId: 'callejero',
        emoji: '⚡',
      ),
      QuizOption(
        id: 'q3_o4',
        textEs: 'Una cafetería con aroma a pan recién horneado',
        textEn: 'A quiet bakery with fresh baked aromas',
        profileId: 'dulcero',
        emoji: '🥐',
      ),
    ],
  ),
  QuizQuestion(
    id: 'default_q4',
    order: 4,
    titleEs: 'Para cerrar con broche de oro, tu plan ideal es:',
    titleEn: 'To top off the day, your ideal plan is:',
    imageUrl: 'https://images.unsplash.com/photo-1563805042-7684c019e1cb?w=800&auto=format&fit=crop&q=80',
    options: [
      QuizOption(
        id: 'q4_o1',
        textEs: 'Helado de paila o postrecito en La Ronda',
        textEn: 'Paila ice cream or dessert in historic downtown',
        profileId: 'dulcero',
        emoji: '🍦',
      ),
      QuizOption(
        id: 'q4_o2',
        textEs: 'Salir tarde y rematar con pollo broaster o alitas',
        textEn: 'Late night out and finish with crispy fried chicken',
        profileId: 'callejero',
        emoji: '🍗',
      ),
      QuizOption(
        id: 'q4_o3',
        textEs: 'Ir por una fritada con cuero reventado o asado',
        textEn: 'Feast on crispy pork fritada or prime BBQ',
        profileId: 'carnivoro',
        emoji: '🥩',
      ),
      QuizOption(
        id: 'q4_o4',
        textEs: 'Picar empanadas de viento con morocho caliente',
        textEn: 'Nibble cheese empanadas with sweet spiced morocho',
        profileId: 'picador',
        emoji: '🥟',
      ),
    ],
  ),
];
