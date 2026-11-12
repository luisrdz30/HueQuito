import 'dart:async';
import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hue_quito/providers/data_provider.dart';
import 'package:hue_quito/repositories/hueca_repository.dart';
import 'package:hue_quito/repositories/subscription_repository.dart';
import 'package:hue_quito/screens/hueca_detail_screen.dart';
import 'package:hue_quito/utils/web_install_info.dart';
import 'package:hue_quito/widgets/ios_install_sheet.dart';

class _FakeHttpOverrides extends HttpOverrides {
  @override
  HttpClient createHttpClient(SecurityContext? context) => _FakeHttpClient();
}

class _FakeHttpClient implements HttpClient {
  @override
  dynamic noSuchMethod(Invocation invocation) => null;
}

/// Repositorio falso: la ficha recibe los cambios de la hueca por este stream.
class _RepoEnVivo extends HuecaRepository {
  final StreamController<Hueca> cambios = StreamController<Hueca>();
  String? escuchada;

  @override
  Future<void> incrementHuecaViews(String huecaId) async {}

  @override
  Stream<Hueca> watchHueca(String huecaId) {
    escuchada = huecaId;
    return cambios.stream;
  }
}

Hueca _hueca(double precioEmpanada) => Hueca(
      id: 'hueca_en_vivo',
      name: 'Salchipapas de Prueba',
      description: {'es': 'Prueba'},
      address: 'Calle 10',
      sector: 'Norte',
      location: const GeoPoint(-0.18, -78.48),
      phone: '0999999999',
      schedule: {},
      mainDish: {},
      loyaltyCard: {},
      secretSticker: {},
      menuItems: [
        {'name': 'Empanada', 'price': precioEmpanada, 'category': 'Entradas'},
      ],
      tags: [],
      priceLevel: '\$',
      rating: 0,
      reviewCount: 0,
      images: ['https://example.com/foto.jpg'],
      ownerId: 'owner_1',
      isActive: true,
      metrics: {},
    );

void main() {
  setUpAll(() => HttpOverrides.global = _FakeHttpOverrides());
  tearDownAll(() => HttpOverrides.global = null);

  testWidgets('La ficha abierta muestra el precio nuevo cuando el dueño lo cambia', (tester) async {
    final repo = _RepoEnVivo();
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          huecaRepositoryProvider.overrideWithValue(repo),
          currentUserProvider.overrideWith((ref) => Future.value(null)),
        ],
        child: MaterialApp(home: HuecaDetailScreen(hueca: _hueca(0.80))),
      ),
    );
    await tester.pump();

    expect(repo.escuchada, 'hueca_en_vivo');
    expect(find.text('\$0.80', skipOffstage: false), findsOneWidget);

    repo.cambios.add(_hueca(0.85));
    await tester.pump(); // llega el cambio
    await tester.pump(); // se dibuja

    expect(find.text('\$0.85', skipOffstage: false), findsOneWidget);
    expect(find.text('\$0.80', skipOffstage: false), findsNothing);

    await tester.pumpWidget(const SizedBox());
    repo.cambios.close(); // sin await: la ficha ya canceló su suscripción
  });

  test('Si el admin no guardó la meta, los sellos gratis son 50', () {
    expect(kDefaultFreeTierMaxStamps, 50);
    expect(const SubscriptionSettings().freeTierMaxStamps, 50);
    expect(SubscriptionSettings.fromMap({'monthlyPrice': 9.99}).freeTierMaxStamps, 50);
    expect(SubscriptionSettings.fromMap({'freeTierMaxStamps': 60}).freeTierMaxStamps, 60);
  });

  test('Fuera de la web no se ofrece instalar desde el navegador', () {
    expect(isIosBrowserNotInstalled(), isFalse);
  });

  testWidgets('La guía de iPhone no aparece fuera de la web', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () => maybeShowIosInstallGuide(context, isEs: true),
          child: const Text('abrir'),
        ),
      ),
    ));
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();
    expect(find.text('Instala HueQuito en tu iPhone'), findsNothing);
  });

  testWidgets('La guía de iPhone explica cómo agregarla al inicio y activar las alertas', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Builder(
        builder: (context) => TextButton(
          onPressed: () => showIosInstallGuide(context, isEs: true, allowHide: true),
          child: const Text('abrir'),
        ),
      ),
    ));
    await tester.tap(find.text('abrir'));
    await tester.pumpAndSettle();
    expect(find.text('Instala HueQuito en tu iPhone'), findsOneWidget);
    expect(find.textContaining('Agregar a inicio'), findsOneWidget);
    expect(find.textContaining('toca Alertas'), findsOneWidget);
    expect(find.text('No volver a mostrar'), findsOneWidget);
  });
}
