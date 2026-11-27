import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hue_quito/providers/data_provider.dart';
import 'package:hue_quito/repositories/hueca_repository.dart';
import 'package:hue_quito/repositories/user_repository.dart';
import 'package:hue_quito/screens/business/customer_stamp_screen.dart';
import 'package:hue_quito/screens/scan_screen.dart';
import 'package:hue_quito/services/loyalty_service.dart';
import 'package:hue_quito/widgets/camera_error_view.dart';
import 'package:hue_quito/widgets/member_qr_view.dart';
import 'package:mobile_scanner/mobile_scanner.dart' show MobileScannerException, MobileScannerErrorCode;
import 'package:shared_preferences/shared_preferences.dart';

Hueca _hueca(String id, String name, {int target = 5}) => Hueca(
      id: id,
      name: name,
      description: {'es': ''},
      address: 'Quito',
      sector: 'Centro',
      location: const GeoPoint(-0.22, -78.51),
      phone: '',
      schedule: const {},
      mainDish: const {},
      loyaltyCard: {'maxStamps': target},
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

UserModel _user(Map<String, int> stamps) => UserModel(
      uid: 'u1',
      name: 'Luis Rodríguez',
      email: 'luis@example.com',
      profilePicUrl: '',
      gamification: {'huecaStamps': stamps},
      preferences: const {},
      sectorAlbums: const [],
    );

void main() {
  late List<Map<String, dynamic>> calls;
  late Map<String, dynamic> Function(String name) reply;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    calls = [];
    reply = (name) => {};
    LoyaltyService.callOverride = (name, data) async {
      calls.add({'name': name, ...data});
      return reply(name);
    };
  });

  tearDown(() => LoyaltyService.callOverride = null);

  group('MemberCode', () {
    test('arma el QR con prefijo y muestra el código partido en dos', () {
      final m = MemberCode.fromCode(' abcde23456 ');
      expect(m.qrValue, 'HQM:ABCDE23456');
      expect(m.display, 'ABCDE-23456');
    });

    test('reconoce el QR del comensal y no el QR de sellos de la hueca', () {
      expect(MemberCode.looksLikeMemberQr('HQM:ABCDE23456'), isTrue);
      expect(MemberCode.looksLikeMemberQr('hqm:abcde23456'), isTrue);
      expect(MemberCode.looksLikeMemberQr('{"type":"points","token":"t"}'), isFalse);
    });
  });

  group('LoyaltyService', () {
    test('memberCode pide el código y lo deja guardado para usarlo sin conexión', () async {
      reply = (_) => {'code': 'ABCDE23456'};
      expect(await LoyaltyService.cachedMemberCode('u1'), isNull);
      final m = await LoyaltyService.memberCode('u1');
      expect(calls.single['name'], 'miCodigoSocio');
      expect(m.code, 'ABCDE23456');
      expect((await LoyaltyService.cachedMemberCode('u1'))!.code, 'ABCDE23456');
    });

    test('stampCustomer manda hueca, código y sellos y lee la respuesta', () async {
      reply = (_) => {'customerName': 'Luis', 'stamps': 2, 'huecaStamps': 4, 'target': 8, 'branchName': 'Matriz'};
      final r = await LoyaltyService.stampCustomer(huecaId: 'h1', code: 'HQM:ABCDE23456', stamps: 2);
      expect(calls.single, {'name': 'sellarCliente', 'huecaId': 'h1', 'code': 'HQM:ABCDE23456', 'stamps': 2});
      expect(r.customerName, 'Luis');
      expect(r.huecaStamps, 4);
      expect(r.target, 8);
    });

    test('walletPassUrl devuelve el enlace de Google Wallet', () async {
      reply = (_) => {'url': 'https://pay.google.com/gp/v/save/jwt'};
      expect(await LoyaltyService.walletPassUrl('h1'), 'https://pay.google.com/gp/v/save/jwt');
      expect(calls.single, {'name': 'paseWallet', 'huecaId': 'h1'});
    });

    test('los errores del servidor se explican al negocio', () {
      FirebaseFunctionsException err(String code, [String? message]) =>
          FirebaseFunctionsException(code: code, message: message ?? code);
      expect(LoyaltyService.stampCustomerErrorMessage(err('resource-exhausted', 'Espera 7 min.')), 'Espera 7 min.');
      // En la web el mensaje trae el código HTTP al final
      expect(LoyaltyService.stampCustomerErrorMessage(err('resource-exhausted', 'Espera 7 min. [429]')), 'Espera 7 min.');
      expect(LoyaltyService.stampCustomerErrorMessage(err('failed-precondition', 'suspendida')), contains('pendiente de pago'));
      expect(LoyaltyService.stampCustomerErrorMessage(err('failed-precondition', 'sin-confirmar')), contains('no está confirmada'));
      expect(LoyaltyService.stampCustomerErrorMessage(Exception('red')), contains('Revisa tu conexión'));
      expect(LoyaltyService.walletErrorMessage(err('failed-precondition'), isEn: false), contains('todavía no están disponibles'));
    });
  });

  group('Pantalla del comensal', () {
    testWidgets('abre en Mi QR; sin cuenta invita a registrarse y deja cambiar a la cámara', (tester) async {
      await tester.pumpWidget(ProviderScope(
        overrides: [currentUserProvider.overrideWith((ref) async => null)],
        child: const MaterialApp(home: ScanScreen()),
      ));
      await tester.pumpAndSettle();
      expect(find.byType(MemberQrView), findsOneWidget);
      expect(find.text('Tu propio código QR'), findsOneWidget);

      await tester.tap(find.text('Mientras tanto, escanea el QR de la hueca'));
      await tester.pump();
      expect(find.byType(MemberQrView), findsNothing);
      expect(find.text('Apunta al QR del puesto'), findsOneWidget);

      await tester.tap(find.byKey(const Key('scan_mode_my_qr')));
      await tester.pumpAndSettle();
      expect(find.byType(MemberQrView), findsOneWidget);
    });

    testWidgets('con cuenta muestra su QR y el historial de sellos, sin tarjetas', (tester) async {
      final now = DateTime.now();
      reply = (name) => name == 'miHistorialSellos'
          ? {
              'items': [
                {'huecaId': 'h3', 'huecaName': '', 'stamps': 2, 'branchName': 'Matriz Principal', 'via': 'qr_cliente', 'date': now.millisecondsSinceEpoch},
                {'huecaId': 'h1', 'huecaName': '', 'stamps': 1, 'branchName': 'Sucursal Norte', 'via': 'qr_hueca', 'date': now.subtract(const Duration(days: 1)).millisecondsSinceEpoch},
              ],
            }
          : {'code': 'ABCDE23456'};
      await tester.pumpWidget(ProviderScope(
        overrides: [
          currentUserProvider.overrideWith((ref) async => _user({'h1': 3, 'h2': 0, 'h3': 6})),
          huecasProvider.overrideWith((ref) async => [
                _hueca('h1', 'Tacomex', target: 8),
                _hueca('h2', 'Sin sellos'),
                _hueca('h3', 'Hornados Brianita'),
              ]),
        ],
        child: MaterialApp(home: Scaffold(body: MemberQrView(onScanInstead: () {}))),
      ));
      await tester.pumpAndSettle();

      expect(find.byKey(const Key('member_qr')), findsOneWidget);
      expect(find.text('ABCDE-23456'), findsOneWidget);
      expect(find.text('Historial'), findsOneWidget);
      expect(find.text('Tus tarjetas'), findsNothing);
      expect(find.textContaining('Agregar a'), findsNothing);
      expect(find.text('Hornados Brianita'), findsOneWidget);
      expect(find.text('+2'), findsOneWidget);
      expect(find.textContaining('Hoy, '), findsOneWidget);
      expect(find.textContaining('Ayer, '), findsOneWidget);
      expect(find.textContaining('Sucursal Norte'), findsOneWidget);
      // El más nuevo va primero
      expect(tester.getTopLeft(find.text('Hornados Brianita')).dy, lessThan(tester.getTopLeft(find.text('Tacomex')).dy));
    });

    testWidgets('sin sellos todavía explica qué va a aparecer en el historial', (tester) async {
      reply = (name) => name == 'miHistorialSellos' ? {'items': []} : {'code': 'ABCDE23456'};
      await tester.pumpWidget(ProviderScope(
        overrides: [
          currentUserProvider.overrideWith((ref) async => _user({})),
          huecasProvider.overrideWith((ref) async => <Hueca>[]),
        ],
        child: MaterialApp(home: Scaffold(body: MemberQrView(onScanInstead: () {}))),
      ));
      await tester.pumpAndSettle();
      expect(find.textContaining('Aquí verás cada sello que recibas'), findsOneWidget);
    });

    test('las fechas del historial se leen como hoy, ayer o día y mes', () {
      final now = DateTime(2026, 11, 21, 18, 0);
      expect(MemberQrViewDates.format(DateTime(2026, 11, 21, 9, 5), false, now: now), 'Hoy, 09:05');
      expect(MemberQrViewDates.format(DateTime(2026, 11, 20, 13, 30), false, now: now), 'Ayer, 13:30');
      expect(MemberQrViewDates.format(DateTime(2026, 11, 3, 13, 30), false, now: now), '3 nov, 13:30');
      expect(MemberQrViewDates.format(DateTime(2025, 1, 3, 13, 30), false, now: now), '3 ene 2025, 13:30');
    });
  });

  testWidgets('cuando la hueca le da sellos, aparece un aviso y el historial se vuelve a pedir', (tester) async {
    reply = (name) => name == 'miHistorialSellos' ? {'items': []} : {'code': 'ABCDE23456'};
    final live = StreamController<Map<String, int>>();
    addTearDown(live.close);
    await tester.pumpWidget(ProviderScope(
      overrides: [
        currentUserProvider.overrideWith((ref) async => _user({'h1': 3})),
        huecasProvider.overrideWith((ref) async => [_hueca('h1', 'Tacomex', target: 8)]),
        memberStampsProvider.overrideWith((ref, uid) => live.stream),
      ],
      child: MaterialApp(home: Scaffold(body: MemberQrView(onScanInstead: () {}))),
    ));
    live.add({'h1': 3});
    await tester.pumpAndSettle();
    final before = calls.where((c) => c['name'] == 'miHistorialSellos').length;

    live.add({'h1': 5});
    await tester.pump();
    await tester.pump();
    expect(find.text('¡Recibiste 2 sellos en Tacomex!'), findsOneWidget);
    await tester.pumpAndSettle();
    expect(calls.where((c) => c['name'] == 'miHistorialSellos').length, greaterThan(before));
  });

  group('Cámara', () {
    testWidgets('sin permiso explica cómo darlo y ofrece otra salida', (tester) async {
      var retried = 0;
      var alternative = 0;
      await tester.pumpWidget(MaterialApp(
        home: CameraErrorView(
          error: const MobileScannerException(errorCode: MobileScannerErrorCode.permissionDenied),
          onRetry: () => retried++,
          alternativeLabel: 'Escribir el código del cliente',
          onAlternative: () => alternative++,
        ),
      ));
      expect(find.text('La cámara no tiene permiso'), findsOneWidget);
      expect(find.textContaining('Permisos'), findsOneWidget);
      await tester.tap(find.byKey(const Key('camera_retry')));
      await tester.tap(find.text('Escribir el código del cliente'));
      expect(retried, 1);
      expect(alternative, 1);
    });

    test('otros errores piden cerrar las apps que usen la cámara', () {
      expect(CameraErrorView.title(MobileScannerErrorCode.genericError, false), 'No se pudo abrir la cámara');
      expect(CameraErrorView.help(MobileScannerErrorCode.unsupported, false), contains('Cierra otras apps'));
    });
  });

  group('Pantalla del negocio', () {
    Future<void> openAndType(WidgetTester tester, String code) async {
      await tester.pumpWidget(ProviderScope(
        overrides: [myHuecaProvider.overrideWith((ref) => Future.value(_hueca('h1', 'Tacomex')))],
        child: const MaterialApp(home: CustomerStampScreen(initialStamps: 2)),
      ));
      await tester.pump();
      await tester.tap(find.text('Escribir el código'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), code);
      await tester.tap(find.text('Dar sellos'));
      await tester.pumpAndSettle();
    }

    testWidgets('con el código escrito a mano da los sellos elegidos', (tester) async {
      reply = (_) => {'customerName': 'Luis', 'stamps': 2, 'huecaStamps': 4, 'target': 5, 'branchName': 'Matriz'};
      await openAndType(tester, 'abcde-23456');
      expect(calls.single['name'], 'sellarCliente');
      expect(calls.single['huecaId'], 'h1');
      expect(calls.single['stamps'], 2);
      expect(find.text('¡Listo! +2 sellos para Luis'), findsOneWidget);
      expect(find.text('Ahora lleva 4 de 5 sellos.'), findsOneWidget);
    });

    Future<void> openRedeemAndType(WidgetTester tester, String code) async {
      await tester.pumpWidget(ProviderScope(
        overrides: [myHuecaProvider.overrideWith((ref) => Future.value(_hueca('h1', 'Tacomex')))],
        child: const MaterialApp(home: CustomerStampScreen(redeemMode: true)),
      ));
      await tester.pump();
      expect(find.text('Canjear premio'), findsWidgets);
      expect(find.byKey(const Key('stamps_plus')), findsNothing);
      await tester.tap(find.text('Escribir el código'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), code);
      await tester.tap(find.widgetWithText(FilledButton, 'Canjear premio'));
      await tester.pumpAndSettle();
    }

    testWidgets('en modo canje, el código del cliente canjea su premio', (tester) async {
      reply = (_) => {'customerName': 'Luis', 'reward': 'Un taco gratis', 'stampsUsed': 5, 'remaining': 1, 'target': 5};
      await openRedeemAndType(tester, 'HQM:ABCDE23456');
      expect(calls.single, {'name': 'canjearPremioCliente', 'huecaId': 'h1', 'code': 'HQM:ABCDE23456'});
      expect(find.text('¡Premio canjeado para Luis!'), findsOneWidget);
      expect(find.text('Entrégale: Un taco gratis. Le quedan 1 de 5 sellos.'), findsOneWidget);
    });

    testWidgets('si no le alcanzan los sellos se explica cuántos faltan', (tester) async {
      LoyaltyService.callOverride = (name, data) async => throw FirebaseFunctionsException(
          code: 'out-of-range', message: 'Todavía no completa su cartilla: tiene 3 de 5 sellos (le faltan 2).');
      await openRedeemAndType(tester, 'ABCDE-23456');
      expect(find.text('No se canjeó el premio'), findsOneWidget);
      expect(find.textContaining('tiene 3 de 5 sellos'), findsOneWidget);
    });

    testWidgets('al completar la cartilla se puede canjear ahí mismo', (tester) async {
      reply = (name) => name == 'sellarCliente'
          ? {'customerName': 'Luis', 'stamps': 2, 'huecaStamps': 5, 'target': 5, 'branchName': 'Matriz'}
          : {'customerName': 'Luis', 'reward': 'Un taco gratis', 'stampsUsed': 5, 'remaining': 0, 'target': 5};
      await openAndType(tester, 'abcde-23456');
      expect(find.textContaining('Puedes entregarle su premio ahora'), findsOneWidget);
      await tester.tap(find.byKey(const Key('redeem_now_button')));
      await tester.pumpAndSettle();
      expect(calls.last, {'name': 'canjearPremioCliente', 'huecaId': 'h1', 'code': 'abcde-23456'});
      expect(find.text('¡Premio canjeado para Luis!'), findsOneWidget);
    });

    testWidgets('un texto que no es código no llega al servidor', (tester) async {
      await openAndType(tester, 'hola');
      expect(calls, isEmpty);
      expect(find.textContaining('no es el QR de un cliente'), findsOneWidget);
    });
  });
}
