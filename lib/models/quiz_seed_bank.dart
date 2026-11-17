import 'gastronomic_profile.dart';

/// Banco inicial del quiz nuevo. Se usa mientras `quiz_questions_v2` esté vacía y es lo que
/// carga el admin con "Cargar preguntas nuevas". Los ids son fijos para que la carga sea idempotente.
///
/// Abreviaturas de perfiles en los comentarios: so=sopero, ca=carnivoro, cl=callejero,
/// du=dulcero, pi=picador, av=aventurero.

QuizOption _o(
  String id,
  String es,
  String en,
  String emoji,
  Map<String, num> weights, [
  Map<String, dynamic> tags = const {},
]) =>
    QuizOption(id: id, textEs: es, textEn: en, emoji: emoji, weights: weights, tags: tags);

const _emojiOnlyQuizOptionIds = {
  'seed_q06_d',
  'seed_q09_a',
  'seed_q09_d',
  'seed_q11_b',
  'seed_q11_c',
  'seed_q11_d',
};

QuizQuestion _q(
  int order,
  String es,
  String en,
  List<QuizOption> options, {
  QuizQuestionType type = QuizQuestionType.single,
  String pool = 'core',
  QuizShowIf? showIf,
  QuizSliderConfig? slider,
}) {
  final qId = 'seed_q${order.toString().padLeft(2, '0')}';
  final resolvedOptions = options.map((opt) {
    if (order == 3) return opt; // Medidor de ají se queda con emoji dinámico
    final optKey = '${qId}_${opt.id}';
    if (_emojiOnlyQuizOptionIds.contains(optKey)) return opt;
    final path = 'assets/images/quiz/$optKey.jpg';
    return opt.copyWith(imageUrl: opt.imageUrl ?? path);
  }).toList();

  return QuizQuestion(
    id: qId,
    order: order,
    titleEs: es,
    titleEn: en,
    imageUrl: 'assets/images/quiz/$qId.jpg',
    options: resolvedOptions,
    type: type,
    pool: pool,
    showIf: showIf,
    slider: slider,
  );
}

final List<QuizQuestion> quizSeedBankV2 = [
  _q(1, 'Domingo por la mañana, ¿qué te pide el estómago?', 'Sunday morning: what is your stomach asking for?', [
    _o('a', 'Un caldito para revivir (caldo de pata o de gallina)', 'A "back from the dead" broth (cow foot or hen soup)', '🍲',
        {'sopero': 2, 'aventurero': 1}, {'horario': 'desayuno'}),
    _o('b', 'Hornado o fritada con harto mote', 'Roast pork or fritada with plenty of mote', '🍖',
        {'carnivoro': 2}, {'horario': 'almuerzo'}),
    _o('c', 'Quesadilla o pan con café', 'A quesadilla or bread with coffee', '☕',
        {'dulcero': 2, 'picador': 1}, {'horario': 'desayuno', 'ambiente': 'cafeteria'}),
    _o('d', 'Lo más auténtico que haya en el mercado', 'The most authentic thing at the market', '🧺',
        {'aventurero': 2, 'sopero': 1}, {'ambiente': 'mercado'}),
  ]),
  _q(2, '¿Cuál de estos platos te comerías ya?', 'Which of these dishes would you eat right now?', type: QuizQuestionType.imageChoice, [
    _o('a', 'Encebollado', 'Encebollado (fish soup)', '🐟', {'sopero': 2}),
    _o('b', 'Hornado', 'Hornado (roast pork)', '🐷', {'carnivoro': 2}),
    _o('c', 'Guatita', 'Guatita (tripe stew)', '🥘', {'aventurero': 2, 'sopero': 1}),
    _o('d', 'Empanada de viento', 'Empanada de viento', '🥟', {'picador': 2, 'dulcero': 1}),
  ]),
  _q(3, '¿Qué tanto ají le pones a la comida?', 'How much hot sauce do you put on your food?',
      type: QuizQuestionType.slider, slider: const QuizSliderConfig(min: 0, max: 3, attribute: 'picante'), [
    _o('0', 'Cero ají', 'No hot sauce', '🙂', {}, {'picante': 0}),
    _o('1', 'Un chorrito', 'Just a dash', '🌶️', {}, {'picante': 1}),
    _o('2', 'Bastante', 'Quite a lot', '🔥', {}, {'picante': 2}),
    _o('3', '¡Con todo, con pepa!', 'All in, seeds and all!', '🌋', {'aventurero': 1}, {'picante': 3}),
  ]),
  _q(4, '¿Qué ambiente prefieres para comer bien rico?', 'Where do you most enjoy a good meal?', [
    _o('a', 'Un mercado popular, lleno de gente', 'A busy, lively food market', '🏪',
        {'aventurero': 1, 'sopero': 1}, {'ambiente': 'mercado'}),
    _o('b', 'Una hueca clásica de barrio', 'A classic neighborhood hueca', '🏠',
        {'carnivoro': 1, 'sopero': 1}, {'ambiente': 'barrio'}),
    _o('c', 'Algo rápido, para comer al paso', 'On the go, quick', '🚶', {'callejero': 2, 'picador': 1}, {'ambiente': 'al_paso'}),
    _o('d', 'Una cafetería con pan recién horneado', 'A café with fresh-baked bread', '🥐',
        {'dulcero': 2}, {'ambiente': 'cafeteria'}),
  ]),
  _q(5, '¿Mote o papas fritas?', 'Mote or french fries?', type: QuizQuestionType.thisOrThat, [
    _o('a', 'Mote', 'Mote (hominy)', '🌽', {'carnivoro': 1, 'sopero': 1, 'picador': 1}),
    _o('b', 'Papas fritas', 'French fries', '🍟', {'callejero': 2}),
  ]),
  _q(6, 'Tienes \$5 en el bolsillo, ¿qué haces?', 'You have \$5 in your pocket. What do you do?', [
    _o('a', 'Almuerzo completo con sopa y segundo', 'A full set lunch with soup and a main', '🍛',
        {'sopero': 2}, {'presupuesto': 1}),
    _o('b', 'Una salchipapa con gaseosa', 'A salchipapa (fries and sausage) with a soda', '🌭',
        {'callejero': 2}, {'presupuesto': 1}),
    _o('c', 'Tres empanadas con morocho', 'Three empanadas with morocho', '🥟',
        {'picador': 2, 'dulcero': 1}, {'presupuesto': 1}),
    _o('d', 'Junto para algo más especial después', 'Save it for something more special later', '💰',
        {'carnivoro': 1}, {'presupuesto': 3}),
  ]),
  _q(7, '¿A qué hora eres más feliz comiendo?', 'When are you happiest eating?', [
    _o('a', 'Temprano, con un buen desayuno', 'Early, with a hearty breakfast', '🌅',
        {'sopero': 1}, {'horario': 'desayuno'}),
    _o('b', 'Al almuerzo, sin falta', 'At lunch, no matter what', '🕛',
        {'carnivoro': 1, 'sopero': 1}, {'horario': 'almuerzo'}),
    _o('c', 'A media tarde con un dulce', 'Mid-afternoon with something sweet', '🍰',
        {'dulcero': 2, 'picador': 1}, {'horario': 'tarde'}),
    _o('d', 'Bien de noche, después de salir', 'Late at night, after going out', '🌙',
        {'callejero': 2, 'carnivoro': 1}, {'horario': 'noche'}),
  ]),
  _q(8, 'Para cerrar con broche de oro:', 'To finish on a high note:', [
    _o('a', 'Helado de paila o un postre', 'Paila ice cream or a dessert', '🍨', {'dulcero': 2}),
    _o('b', 'Pollo broaster o alitas', 'Fried chicken or wings', '🍗',
        {'callejero': 2, 'carnivoro': 1}, {'horario': 'noche'}),
    _o('c', 'Fritada con cuerito crocante o un asado', 'Fritada with crispy pork skin or a barbecue', '🥩', {'carnivoro': 2}),
    _o('d', 'Empanadas de viento con morocho caliente', 'Empanadas de viento with hot morocho', '🥟',
        {'picador': 2, 'dulcero': 1}),
  ]),
  _q(9, '¿Cómo pides en un lugar nuevo?', 'How do you order at a new place?', [
    _o('a', 'Lo que recomiende la casa, sin preguntar', 'Whatever the house recommends, no questions', '🎲', {'aventurero': 2}),
    _o('b', 'Lo de siempre, como un seco de pollo', 'The usual: chicken stew, never fails', '🍗',
        {'sopero': 1, 'carnivoro': 1}),
    _o('c', 'Varias cositas para probar de todo', 'Several small things to try a bit of everything', '🍢', {'picador': 2}),
    _o('d', 'Lo más rápido que tengan', 'Whatever is quickest', '⚡', {'callejero': 2}),
  ]),
  _q(10, '¿Colada morada o café pasado?', 'Colada morada or drip coffee?', type: QuizQuestionType.thisOrThat, pool: 'extra', [
    _o('a', 'Colada morada', 'Colada morada (spiced berry drink)', '🍇', {'dulcero': 1, 'aventurero': 1}),
    _o('b', 'Café pasado', 'Drip coffee', '☕', {'dulcero': 1, 'picador': 1}),
  ]),
  _q(11, '¿Fanesca en Semana Santa?', 'Fanesca at Easter?', pool: 'extra', [
    _o('a', 'Dos platos, mínimo', 'Two bowls, at least', '🥣', {'sopero': 2, 'aventurero': 1}),
    _o('b', 'Una y ya', 'One and done', '🙂', {'sopero': 1}),
    _o('c', 'No me llama', 'Not my thing', '🙅', {'callejero': 1}),
    _o('d', 'Nunca la he probado', 'Never tried it', '🤔', {'aventurero': 1}),
  ]),
  _q(12, '¿Te animas a...?', 'Would you dare to try...?', type: QuizQuestionType.multi,
      showIf: const QuizShowIf(profile: 'aventurero', minShare: 0.3), [
    _o('a', 'Tripa mishqui', 'Tripa mishqui (grilled tripe)', '🔥', {'aventurero': 2, 'callejero': 1}),
    _o('b', 'Caldo de 31', 'Caldo de 31 (offal soup)', '🍲', {'aventurero': 2, 'sopero': 1}),
    _o('c', 'Cuy asado', 'Roast guinea pig', '🐹', {'aventurero': 2, 'carnivoro': 1}),
    _o('d', 'Yaguarlocro', 'Yaguarlocro (potato and blood soup)', '🥔', {'sopero': 1, 'aventurero': 1}),
  ]),
  _q(13, 'Tu dulce quiteño favorito:', 'Your favorite Quito sweet:', type: QuizQuestionType.imageChoice,
      showIf: const QuizShowIf(profile: 'dulcero', minShare: 0.3), [
    _o('a', 'Helado de paila', 'Paila ice cream', '🍨', {'dulcero': 2}),
    _o('b', 'Quesadillas', 'Quesadillas (cheese pastries)', '🧁', {'dulcero': 2, 'picador': 1}),
    _o('c', 'Espumilla', 'Espumilla (meringue cone)', '🍦', {'dulcero': 2, 'callejero': 1}),
    _o('d', 'Higos con queso', 'Figs with cheese', '🧀', {'dulcero': 2}),
  ]),
  _q(14, '¿Qué carne te gusta más?', 'Which meat do you like best?',
      showIf: const QuizShowIf(profile: 'carnivoro', minShare: 0.3), [
    _o('a', 'Hornado', 'Hornado (roast pork)', '🐷', {'carnivoro': 2}),
    _o('b', 'Fritada', 'Fritada (fried pork)', '🥓', {'carnivoro': 2}),
    _o('c', 'Chuzos (carne en palito)', 'Skewers', '🍢', {'carnivoro': 1, 'callejero': 1}),
    _o('d', 'Costilla BBQ', 'BBQ ribs', '🍖', {'carnivoro': 2}),
  ]),
  _q(15, 'La salchipapa ideal lleva...', 'The perfect salchipapa has...',
      showIf: const QuizShowIf(profile: 'callejero', minShare: 0.3), [
    _o('a', 'Todas las salsas', 'Every sauce', '🥫', {'callejero': 2, 'picador': 1}),
    _o('b', 'Huevo frito encima', 'A fried egg on top', '🍳', {'callejero': 2, 'carnivoro': 1}),
    _o('c', 'Solo ají y mayonesa', 'Just hot sauce and mayo', '🌶️', {'callejero': 2}),
    _o('d', 'Prefiero un hot dog', "I'd rather have a hot dog", '🌭', {'callejero': 2}),
  ]),
];
