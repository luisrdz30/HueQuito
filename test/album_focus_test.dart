import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hue_quito/providers/data_provider.dart';
import 'package:hue_quito/repositories/hueca_repository.dart';
import 'package:hue_quito/repositories/user_repository.dart';
import 'package:hue_quito/screens/album_screen.dart';
import 'package:shared_preferences/shared_preferences.dart';

Hueca _hueca(String id, String name) => Hueca(
      id: id,
      name: name,
      description: {'es': ''},
      address: 'Quito',
      sector: 'Centro',
      location: const GeoPoint(-0.22, -78.51),
      phone: '',
      schedule: const {},
      mainDish: const {},
      loyaltyCard: {'maxStamps': 5},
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
    );

void main() {
  setUp(() => SharedPreferences.setMockInitialValues({}));

  Future<void> pumpAlbum(WidgetTester tester, {String? focus}) async {
    tester.view.physicalSize = const Size(1080, 2340);
    tester.view.devicePixelRatio = 2.6;
    addTearDown(tester.view.reset);
    final huecas = [for (var i = 1; i <= 8; i++) _hueca('h$i', 'Hueca $i')];
    await tester.pumpWidget(ProviderScope(
      overrides: [
        currentUserProvider.overrideWith((ref) async => UserModel(
              uid: 'u1',
              name: 'Luis',
              email: 'luis@example.com',
              profilePicUrl: '',
              gamification: {'huecaStamps': {for (var i = 1; i <= 8; i++) 'h$i': 2}},
              preferences: const {},
              sectorAlbums: const [],
            )),
        huecasProvider.overrideWith((ref) async => huecas),
      ],
      child: MaterialApp(home: Scaffold(body: AlbumScreen(focusHuecaId: focus, focusNonce: '1'))),
    ));
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
  }

  testWidgets('desde el historial abre la tarjeta de esa hueca y la trae a la vista', (tester) async {
    await pumpAlbum(tester, focus: 'h8');
    expect(find.byKey(const Key('wallet_h8')), findsOneWidget);
    // Es el botón oficial de Google Wallet (imagen de la guía de marca), no uno propio
    expect(find.descendant(of: find.byKey(const Key('wallet_h8')), matching: find.byType(Image)), findsOneWidget);
    expect(find.bySemanticsLabel('Agregar a la Billetera de Google'), findsWidgets);
    expect(find.byKey(const Key('wallet_h1')), findsNothing);
    final top = tester.getTopLeft(find.text('Hueca 8')).dy;
    expect(top, greaterThanOrEqualTo(0));
    expect(top, lessThan(tester.view.physicalSize.height / tester.view.devicePixelRatio));
    await tester.pump(const Duration(seconds: 4));
  });

  testWidgets('sin hueca elegida no abre ninguna tarjeta', (tester) async {
    await pumpAlbum(tester);
    expect(find.byKey(const Key('wallet_h8')), findsNothing);
    expect(find.byKey(const Key('wallet_h1')), findsNothing);
  });
}
