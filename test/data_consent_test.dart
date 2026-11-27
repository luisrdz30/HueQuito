import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hue_quito/models/data_consent.dart';
import 'package:hue_quito/providers/data_provider.dart';
import 'package:hue_quito/screens/register_screen.dart';
import 'package:hue_quito/widgets/privacy_consent_gate.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:hue_quito/repositories/hueca_repository.dart';
import 'package:hue_quito/repositories/user_repository.dart';
import 'package:hue_quito/services/loyalty_service.dart';
import 'package:hue_quito/widgets/data_consent_box.dart';
import 'package:hue_quito/widgets/zone_reward_consent_card.dart';

Hueca _hueca({Map<String, dynamic> consent = const {}}) => Hueca(
      id: 'h1',
      name: 'Tacomex',
      description: {'es': ''},
      address: 'Quito',
      sector: 'Centro',
      location: const GeoPoint(-0.22, -78.51),
      phone: '',
      schedule: const {},
      mainDish: const {},
      loyaltyCard: const {},
      secretSticker: const {},
      menuItems: const [],
      tags: const [],
      priceLevel: '\$',
      rating: 4.5,
      reviewCount: 0,
      images: const [],
      ownerId: 'owner',
      isActive: true,
      isSectorConfirmed: true,
      metrics: const {},
      zoneRewardConsent: consent,
    );

class _FakeUserRepository extends UserRepository {
  final List<String> accepted = [];
  @override
  Future<void> acceptPrivacyConsent(String uid, {required bool isEn}) async => accepted.add(uid);
}

UserModel _user({Map<String, dynamic> consent = const {}}) => UserModel(
      uid: 'u1',
      name: 'Carla',
      email: 'carla@example.com',
      profilePicUrl: '',
      gamification: const {},
      preferences: const {},
      sectorAlbums: const [],
      privacyConsent: consent,
    );

void main() {
  group('Autorización de datos de la cuenta', () {
    setUp(() => SharedPreferences.setMockInitialValues({}));

    test('una cuenta sin la constancia todavía no aceptó', () {
      expect(_user().hasPrivacyConsent, isFalse);
      expect(_user(consent: {'accepted': true}).hasPrivacyConsent, isTrue);
      final r = accountConsentRecord(isEn: false, acceptedAt: 'ahora');
      expect(r['version'], accountConsentVersion);
      expect(r['text'], contains('autorizo a HueQuito'));
    });

    testWidgets('no deja aceptar sin marcar la casilla y guarda la constancia al aceptar', (tester) async {
      final repo = _FakeUserRepository();
      tester.view.physicalSize = const Size(1200, 4000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(ProviderScope(
        overrides: [userRepositoryProvider.overrideWithValue(repo)],
        child: MaterialApp(home: PrivacyConsentScreen(user: _user())),
      ));
      await tester.pumpAndSettle();
      expect(find.text('Tus datos en HueQuito'), findsOneWidget);
      expect(tester.widget<FilledButton>(find.byKey(const Key('account_consent_accept'))).onPressed, isNull);
      await tester.tap(find.byKey(const Key('account_consent_checkbox')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('account_consent_accept')));
      await tester.pump();
      expect(repo.accepted, ['u1']);
    });

    testWidgets('el registro con correo tiene la casilla sin marcar', (tester) async {
      tester.view.physicalSize = const Size(1200, 4000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(const ProviderScope(child: MaterialApp(home: RegisterScreen())));
      await tester.pumpAndSettle();
      expect(tester.widget<Checkbox>(find.byKey(const Key('data_consent_checkbox'))).value, isFalse);
      expect(find.textContaining('Leí la política de privacidad'), findsOneWidget);
    });
  });

  group('Autorización de datos del formulario', () {
    test('el texto dice qué datos se usan y para qué', () {
      final t = dataConsentText(isEn: false);
      expect(t, contains('Autorizo a HueQuito'));
      expect(t, contains('mi nombre y mi correo'));
      expect(t, contains('revisar mi solicitud'));
      expect(dataConsentVersion, isNotEmpty);
    });

    test('el detalle cubre lo que pide el art. 12 de la LOPDP', () {
      final labels = dataConsentDetails(isEn: false).map((e) => e.$1).join(' | ');
      for (final l in ['responsable', 'Base legal', 'Dónde se guardan', 'cuánto tiempo', 'derechos', 'no lo autorizas', 'Reclamos']) {
        expect(labels.toLowerCase(), contains(l.toLowerCase()));
      }
      final derechos = dataConsentDetails(isEn: false).firstWhere((e) => e.$1 == 'Tus derechos').$2;
      expect(derechos, contains('retirar'));
    });

    testWidgets('la casilla empieza sin marcar y se marca al tocar el texto', (tester) async {
      var value = false;
      await tester.pumpWidget(MaterialApp(
        home: Scaffold(
          body: StatefulBuilder(
            builder: (context, setState) => SingleChildScrollView(
              child: DataConsentBox(value: value, isEn: false, onChanged: (v) => setState(() => value = v)),
            ),
          ),
        ),
      ));
      expect(tester.widget<Checkbox>(find.byKey(const Key('data_consent_checkbox'))).value, isFalse);
      await tester.tap(find.textContaining('Autorizo a HueQuito'));
      await tester.pump();
      expect(value, isTrue);
      expect(find.text('Leer la política de privacidad completa'), findsOneWidget);
      await tester.tap(find.text('Cómo tratamos tus datos'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Superintendencia de Protección de Datos Personales'), findsOneWidget);
    });
  });

  group('Premio de zona y álbum de cromos', () {
    test('las huecas antiguas siguen en el álbum y las nuevas entran al autorizar', () {
      expect(_hueca().joinsZoneAlbum, isTrue);
      expect(_hueca().zoneRewardConsentSigned, isFalse);
      expect(_hueca(consent: {'accepted': false}).joinsZoneAlbum, isFalse);
      expect(_hueca(consent: {'accepted': true}).joinsZoneAlbum, isTrue);
      expect(_hueca(consent: {'accepted': true}).zoneRewardConsentSigned, isTrue);
    });

    test('el premio por completar la zona son 5 sellos y el texto lo dice', () {
      expect(UserRepository.zonePrizeStamps, 5);
      final t = zoneRewardConsentText(_hueca());
      expect(t, contains('Yo, como responsable de Tacomex'));
      expect(t, contains('zona Centro'));
      expect(t, contains('5 sellos'));
    });

    late List<Map<String, dynamic>> calls;
    setUp(() {
      calls = [];
      LoyaltyService.callOverride = (name, data) async {
        calls.add({'name': name, ...data});
        return {'accepted': data['accepted']};
      };
    });
    tearDown(() => LoyaltyService.callOverride = null);

    Future<void> pump(WidgetTester tester, Hueca h, {bool isOwner = true}) async {
      await tester.pumpWidget(ProviderScope(
        child: MaterialApp(
          home: Scaffold(body: SingleChildScrollView(child: ZoneRewardConsentCard(hueca: h, isOwner: isOwner))),
        ),
      ));
    }

    testWidgets('una hueca nueva ve la casilla sin marcar y el dueño la autoriza', (tester) async {
      await pump(tester, _hueca(consent: {'accepted': false}));
      expect(tester.widget<Checkbox>(find.byKey(const Key('zone_reward_checkbox'))).value, isFalse);
      expect(find.textContaining('sticker secreto queda desactivado'), findsOneWidget);
      await tester.tap(find.byKey(const Key('zone_reward_checkbox')));
      await tester.pumpAndSettle();
      expect(calls.single, {'name': 'autorizarPremioZona', 'huecaId': 'h1', 'accepted': true});
      expect(tester.widget<Checkbox>(find.byKey(const Key('zone_reward_checkbox'))).value, isTrue);
    });

    testWidgets('una hueca antigua aparece autorizada y salir del álbum pide confirmación', (tester) async {
      await pump(tester, _hueca());
      expect(tester.widget<Checkbox>(find.byKey(const Key('zone_reward_checkbox'))).value, isTrue);
      expect(find.textContaining('ya participaba en el álbum'), findsOneWidget);
      await tester.tap(find.byKey(const Key('zone_reward_checkbox')));
      await tester.pumpAndSettle();
      expect(find.text('¿Salir del álbum de cromos?'), findsOneWidget);
      await tester.tap(find.text('Cancelar'));
      await tester.pumpAndSettle();
      expect(calls, isEmpty);
    });

    testWidgets('un encargado ve la autorización pero no la puede cambiar', (tester) async {
      await pump(tester, _hueca(consent: {'accepted': false}), isOwner: false);
      expect(tester.widget<Checkbox>(find.byKey(const Key('zone_reward_checkbox'))).onChanged, isNull);
      expect(find.text('Solo el dueño de la hueca puede cambiar esta autorización.'), findsOneWidget);
    });
  });
}
