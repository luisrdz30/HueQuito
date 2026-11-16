import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hue_quito/repositories/hueca_repository.dart';
import 'package:hue_quito/utils/schedule_utils.dart';
import 'package:hue_quito/widgets/quiz/quiz_result_view.dart';

Hueca _withDish(Map<String, dynamic> mainDish) => Hueca(
      id: 'h',
      name: 'H',
      description: const {'es': ''},
      address: '',
      sector: 'Centro',
      location: const GeoPoint(-0.22, -78.51),
      phone: '',
      schedule: const {},
      mainDish: mainDish,
      loyaltyCard: const {},
      secretSticker: const {},
      menuItems: const [],
      tags: const [],
      priceLevel: '\$',
      rating: 4,
      reviewCount: 0,
      images: const [],
      ownerId: '',
      isActive: true,
      metrics: const {},
    );

void main() {
  group('Horarios', () {
    test('lee días en inglés y los pasa a español', () {
      final s = normalizeSchedule({'monday': '08:00 - 16:00', 'sunday': 'Cerrado'});
      expect(s, {'Lunes': '08:00 - 16:00', 'Domingo': 'Cerrado'});
    });

    test('con español e inglés mezclados gana el español (lo último que se editó)', () {
      // Así está hoy Salchipapas San Juan en producción
      final raw = {'monday': '08:00 - 19:00', 'Lunes': 'Cerrado', 'Martes': '18:00 - 22:00', 'tuesday': '08:00 - 19:00'};
      expect(scheduleForDay(raw, 0), 'Cerrado');
      expect(scheduleForDay(raw, 1), '18:00 - 22:00');
    });

    test('lee el formato resumido viejo', () {
      final s = normalizeSchedule({'lunes_a_viernes': '09:00 - 17:00', 'sabado_domingo': '10:00 - 14:00'});
      expect(s['Miércoles'], '09:00 - 17:00');
      expect(s['Sábado'], '10:00 - 14:00');
      expect(s.length, 7);
    });

    test('no inventa horas para días que no están', () {
      expect(normalizeSchedule({'Lunes': '08:00 - 12:00'}), {'Lunes': '08:00 - 12:00'});
      expect(normalizeSchedule({}), isEmpty);
    });

    test('resumen agrupa días seguidos iguales', () {
      final s = {
        for (final d in scheduleDaysEs.sublist(0, 5)) d: '08:00 - 18:00',
        'Sábado': '09:00 - 14:00',
        'Domingo': 'Cerrado',
      };
      expect(summarizeSchedule(s), 'Lun a Vie 08:00 - 18:00 · Sáb 09:00 - 14:00 · Dom cerrado');
      expect(summarizeSchedule({for (final d in scheduleDaysEs) d: '10:00 - 20:00'}), 'Lun a Dom 10:00 - 20:00');
      expect(summarizeSchedule({'Sábado': 'Cerrado', 'Domingo': 'Cerrado', 'Lunes': '07:00 - 12:00'}),
          'Lun 07:00 - 12:00 · Mar a Vie sin dato · Sáb y Dom cerrado');
      expect(summarizeSchedule({}), 'Sin horario');
    });

    test('marca para borrar todo lo que no es día en español', () {
      expect(staleScheduleKeys({'Lunes': 'x', 'monday': 'y', 'lunes_a_viernes': 'z'}), ['monday', 'lunes_a_viernes']);
    });
  });

  group('Nombre del plato principal', () {
    test('mapa es/en', () {
      final h = _withDish({'name': {'es': 'Corvina con arroz, papas y ceviche', 'en': 'Corvina with rice'}});
      expect(FoodProfileLabels.starDishName(h, false), 'Corvina con arroz, papas y ceviche');
      expect(FoodProfileLabels.starDishName(h, true), 'Corvina with rice');
    });

    test('texto + nameEn', () {
      final h = _withDish({'name': 'Hornado', 'nameEn': 'Roast pork'});
      expect(FoodProfileLabels.starDishName(h, false), 'Hornado');
      expect(FoodProfileLabels.starDishName(h, true), 'Roast pork');
    });

    test('texto viejo "{es: ..., en: ...}" respeta las comas del nombre', () {
      final h = _withDish({'name': '{es: Fritada, mote y maduro, en: Fritada with mote}'});
      expect(FoodProfileLabels.starDishName(h, false), 'Fritada, mote y maduro');
      expect(FoodProfileLabels.starDishName(h, true), 'Fritada with mote');
    });
  });
}
