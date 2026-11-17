import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hue_quito/models/user_food_profile.dart';
import 'package:hue_quito/repositories/hueca_repository.dart';
import 'package:hue_quito/services/hueca_recommender.dart';

Hueca _hueca(
  String id, {
  String sector = 'Centro',
  Map<String, double> perfil = const {},
  int? picante,
  String? ambiente,
  List<String> horario = const [],
  int? presupuesto,
  bool isActive = true,
  double rating = 4.0,
  List<String> tags = const [],
}) =>
    Hueca(
      id: id,
      name: 'Hueca $id',
      description: const {'es': ''},
      address: '',
      sector: sector,
      location: const GeoPoint(-0.22, -78.51),
      phone: '',
      schedule: const {},
      mainDish: const {},
      loyaltyCard: const {},
      secretSticker: const {},
      menuItems: const [],
      tags: tags,
      priceLevel: '\$',
      rating: rating,
      reviewCount: 0,
      images: const [],
      ownerId: '',
      isActive: isActive,
      metrics: const {},
      perfil: perfil,
      picante: picante,
      ambiente: ambiente,
      horario: horario,
      presupuesto: presupuesto,
    );

const _sopero = UserFoodProfile(
  scores: {'sopero': 0.6, 'aventurero': 0.4},
  principal: 'sopero',
  secundario: 'aventurero',
  picante: 2,
  ambiente: 'mercado',
  horario: 'desayuno',
  presupuesto: 1,
  sector: 'Centro',
);

void main() {
  test('sin etiqueta perfil se estima por los tags de la hueca', () {
    final caldos = _hueca('caldos', tags: ['Caldo de gallina', 'Sopas']);
    final dulces = _hueca('dulces', tags: ['Helados', 'Postres']);
    expect(HuecaRecommender.effectivePerfil(caldos), {'sopero': 1.0});
    expect(HuecaRecommender.effectivePerfil(dulces), {'dulcero': 1.0});
    // La que puso el admin manda
    expect(HuecaRecommender.effectivePerfil(_hueca('x', tags: ['Sopas'], perfil: {'carnivoro': 0.8})), {'carnivoro': 0.8});

    final user = UserFoodProfile(scores: const {'dulcero': 0.7, 'sopero': 0.3}, principal: 'dulcero', sector: 'Todo Quito');
    final recs = HuecaRecommender.recommend(user, [caldos, dulces]);
    expect(recs.first.hueca.id, 'dulces');
    expect(recs.first.reason(false), contains('Dulcero'));
  });

  test('coseno: iguales dan 1 y sin perfiles en común dan 0', () {
    expect(HuecaRecommender.cosine({'sopero': 1}, {'sopero': 0.5}), closeTo(1, 1e-9));
    expect(HuecaRecommender.cosine({'sopero': 1}, {'dulcero': 1}), 0);
    expect(HuecaRecommender.cosine({}, {'dulcero': 1}), 0);
  });

  test('la hueca que encaja con el perfil queda primero y explica por qué', () {
    final huecas = [
      _hueca('dulce', perfil: {'dulcero': 1}, ambiente: 'cafeteria', sector: 'Norte'),
      _hueca('caldos', perfil: {'sopero': 0.9, 'aventurero': 0.5}, ambiente: 'mercado', horario: ['desayuno']),
    ];
    final recs = HuecaRecommender.recommend(_sopero, huecas);
    expect(recs.first.hueca.id, 'caldos');
    expect(recs.first.reason(false), startsWith('Porque eres Sopero'));
    expect(recs.first.reason(true), startsWith("Because you're a Soup Lover"));
    expect(recs.first.score, greaterThan(recs.last.score));
  });

  test('a un Dulcero le salen primero los dulces aunque el resto le favorezca a otro local', () {
    // Caso real: dulcero con callejero y picador cerca, de noche, en los Valles y con ají
    const dulcero = UserFoodProfile(
      scores: {'dulcero': 0.30, 'callejero': 0.25, 'picador': 0.25, 'carnivoro': 0.1, 'sopero': 0.05, 'aventurero': 0.05},
      principal: 'dulcero',
      picante: 2,
      ambiente: 'barrio',
      horario: 'noche',
      presupuesto: 2,
      sector: 'Valles',
    );
    final huecas = [
      _hueca('tacomex', sector: 'Valles', perfil: {'callejero': 1, 'picador': 0.5, 'carnivoro': 0.25},
          ambiente: 'barrio', horario: ['tarde', 'noche'], picante: 2, presupuesto: 2),
      _hueca('pretil', perfil: {'dulcero': 1, 'picador': 0.75}, ambiente: 'cafeteria', horario: ['desayuno', 'tarde'], picante: 0, presupuesto: 1),
      _hueca('tradiciones', perfil: {'dulcero': 1, 'picador': 0.5}, ambiente: 'cafeteria', horario: ['tarde'], picante: 0, presupuesto: 1),
    ];
    final ids = HuecaRecommender.recommend(dulcero, huecas).map((r) => r.hueca.id).toList();
    expect(ids.last, 'tacomex');
  });

  test('las huecas sin etiquetas no rompen nada y quedan con menor prioridad', () {
    final huecas = [
      _hueca('vacia'),
      _hueca('sin_sector', sector: ''),
      _hueca('con_perfil', perfil: {'sopero': 1}, sector: 'Sur'),
    ];
    final recs = HuecaRecommender.recommend(_sopero, huecas);
    expect(recs.length, 3);
    expect(recs.first.hueca.id, 'con_perfil');
    // La vacía solo suma por estar en la zona del usuario
    final vacia = recs.firstWhere((r) => r.hueca.id == 'vacia');
    expect(vacia.score, closeTo(HuecaRecommender.weightSector, 1e-9));
    expect(vacia.reason(false), 'Porque queda en tu zona');
    final sinSector = recs.firstWhere((r) => r.hueca.id == 'sin_sector');
    expect(sinSector.score, 0);
    expect(sinSector.reason(false), isNotEmpty);
  });

  test('sin perfil en la hueca se usan atributos y sector', () {
    final soloAtributos = _hueca('attr', ambiente: 'mercado', picante: 2, presupuesto: 1, horario: ['desayuno']);
    final rec = HuecaRecommender.score(_sopero, soloAtributos);
    expect(rec.score, closeTo(HuecaRecommender.weightAttributes + HuecaRecommender.weightSector, 1e-9));
    expect(rec.reason(false), contains('te gusta el ambiente de mercado'));
  });

  test('picante y presupuesto restan según la distancia', () {
    final lejos = HuecaRecommender.score(_sopero, _hueca('x', picante: 0, presupuesto: 3, sector: 'Norte'));
    // picante: 1 - 2/3, presupuesto: 1 - 2/2 → promedio 1/6
    expect(lejos.score, closeTo(HuecaRecommender.weightAttributes / 6, 1e-9));
  });

  test('"Otro sector" da medio bono a todas', () {
    const otro = UserFoodProfile(scores: {'dulcero': 1}, principal: 'dulcero', sector: 'Todo Quito');
    final rec = HuecaRecommender.score(otro, _hueca('a', sector: 'Valles'));
    expect(rec.score, closeTo(HuecaRecommender.weightSector * HuecaRecommender.otherSectorBonus, 1e-9));
  });

  test('deja fuera las inactivas y devuelve máximo 5', () {
    final huecas = [
      for (var i = 0; i < 8; i++) _hueca('h$i', perfil: {'sopero': i / 10}),
      _hueca('cerrada', perfil: {'sopero': 1}, isActive: false),
    ];
    final recs = HuecaRecommender.recommend(_sopero, huecas);
    expect(recs.length, 5);
    expect(recs.any((r) => r.hueca.id == 'cerrada'), isFalse);
  });

  test('a igual puntaje gana la mejor calificada', () {
    final recs = HuecaRecommender.recommend(
      const UserFoodProfile(scores: {'sopero': 1}, principal: 'sopero'),
      [_hueca('baja', rating: 3.1, sector: ''), _hueca('alta', rating: 4.9, sector: '')],
    );
    expect(recs.first.hueca.id, 'alta');
  });

  test('el perfil del usuario se guarda y se lee igual', () {
    final back = UserFoodProfile.fromJson(_sopero.toJson())!;
    expect(back.principal, 'sopero');
    expect(back.secundario, 'aventurero');
    expect(back.scores['aventurero'], 0.4);
    expect(back.picante, 2);
    expect(back.ambiente, 'mercado');
    expect(back.sector, 'Centro');
    expect(back.version, 2);
  });
}
