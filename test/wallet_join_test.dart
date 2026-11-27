import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:hue_quito/providers/data_provider.dart';
import 'package:hue_quito/repositories/hueca_repository.dart';
import 'package:hue_quito/repositories/user_repository.dart';
import 'package:hue_quito/screens/business/wallet_join_qr_screen.dart';
import 'package:hue_quito/screens/join_wallet_screen.dart';
import 'package:hue_quito/services/loyalty_service.dart';
import 'package:hue_quito/widgets/member_qr_view.dart';
import 'package:shared_preferences/shared_preferences.dart';

Hueca _hueca({bool active = true}) => Hueca(
      id: 'h1',
      name: 'Tacomex',
      description: {'es': ''},
      address: 'Quito',
      sector: 'Centro',
      location: const GeoPoint(-0.22, -78.51),
      phone: '',
      schedule: const {},
      mainDish: const {},
      loyaltyCard: {'maxStamps': 6, 'rewardText': 'Un taco gratis'},
      secretSticker: const {},
      menuItems: const [],
      tags: const [],
      priceLevel: '\$',
      rating: 4.5,
      reviewCount: 0,
      images: const [],
      ownerId: 'owner',
      isActive: active,
      isSectorConfirmed: true,
      metrics: const {},
    );

UserModel _user() => UserModel(
      uid: 'u1',
      name: 'Carla Méndez',
      email: 'carla@example.com',
      profilePicUrl: '',
      gamification: const {},
      preferences: const {},
      sectorAlbums: const [],
    );

void main() {
  late List<Map<String, dynamic>> calls;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    calls = [];
    LoyaltyService.callOverride = (name, data) async {
      calls.add({'name': name, ...data});
      return name == 'miHistorialSellos'
          ? {
              'items': [
                {'huecaId': 'h1', 'stamps': -6, 'via': 'canje', 'reward': 'Un taco gratis', 'date': DateTime.now().millisecondsSinceEpoch},
              ],
            }
          : {'code': 'ABCDE23456'};
    };
  });
  tearDown(() => LoyaltyService.callOverride = null);

  test('el enlace para unirse lleva a la página de la hueca', () {
    expect(joinWalletUrl('h1'), 'https://huequito-b091a.web.app/#/unirse?h=h1');
  });

  testWidgets('el negocio ve el QR con el enlace de su hueca', (tester) async {
    await tester.pumpWidget(ProviderScope(
      overrides: [myHuecaProvider.overrideWith((ref) => Future.value(_hueca()))],
      child: const MaterialApp(home: WalletJoinQrScreen()),
    ));
    await tester.pumpAndSettle();
    final qr = tester.widget<QrImageView>(find.byKey(const Key('wallet_join_qr')));
    expect(qr, isNotNull);
    expect(find.textContaining('No necesita instalar HueQuito'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Copiar enlace'), 200);
    expect(find.text('Copiar enlace'), findsOneWidget);
  });

  testWidgets('sin sesión, la página pide entrar con Google o con correo', (tester) async {
    await tester.pumpWidget(ProviderScope(
      overrides: [
        huecasProvider.overrideWith((ref) async => [_hueca()]),
        currentUserProvider.overrideWith((ref) async => null),
      ],
      child: const MaterialApp(home: JoinWalletScreen(huecaId: 'h1')),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Tacomex'), findsOneWidget);
    expect(find.text('Junta 6 sellos y gana: Un taco gratis.'), findsOneWidget);
    expect(find.byKey(const Key('join_google')), findsOneWidget);
    expect(find.text('Entrar con correo'), findsOneWidget);
    expect(find.byKey(const Key('join_wallet_button')), findsNothing);
  });

  testWidgets('con sesión, muestra el botón de Google Wallet y su código', (tester) async {
    await tester.pumpWidget(ProviderScope(
      overrides: [
        huecasProvider.overrideWith((ref) async => [_hueca()]),
        currentUserProvider.overrideWith((ref) async => _user()),
      ],
      child: const MaterialApp(home: JoinWalletScreen(huecaId: 'h1')),
    ));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('join_wallet_button')), findsOneWidget);
    expect(find.byKey(const Key('join_member_qr')), findsOneWidget);
    expect(find.text('ABCDE-23456'), findsOneWidget);
    expect(calls.first['name'], 'miCodigoSocio');
  });

  testWidgets('una hueca que no está activa no deja sacar la tarjeta', (tester) async {
    await tester.pumpWidget(ProviderScope(
      overrides: [
        huecasProvider.overrideWith((ref) async => [_hueca(active: false)]),
        currentUserProvider.overrideWith((ref) async => _user()),
      ],
      child: const MaterialApp(home: JoinWalletScreen(huecaId: 'h1')),
    ));
    await tester.pumpAndSettle();
    expect(find.text('Esta hueca no está disponible por ahora.'), findsOneWidget);
  });

  testWidgets('el historial muestra los premios canjeados', (tester) async {
    await tester.pumpWidget(ProviderScope(
      overrides: [
        currentUserProvider.overrideWith((ref) async => _user()),
        huecasProvider.overrideWith((ref) async => [_hueca()]),
      ],
      child: MaterialApp(home: Scaffold(body: MemberQrView(onScanInstead: () {}))),
    ));
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.card_giftcard), findsOneWidget);
    expect(find.textContaining('Premio canjeado: Un taco gratis'), findsOneWidget);
  });
}
