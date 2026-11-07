import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hue_quito/services/loyalty_service.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  late List<Map<String, dynamic>> calls;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    calls = [];
    LoyaltyService.callOverride = (name, data) async {
      calls.add({'name': name, ...data});
      return {'huecaId': 'h1', 'branchId': 'b1', 'branchName': 'Uno', 'points': 3};
    };
  });

  tearDown(() => LoyaltyService.callOverride = null);

  test('la clave de invitado es larga, valida para el servidor y estable', () async {
    final first = await LoyaltyService.guestKey();
    expect(RegExp(r'^[A-Za-z0-9_-]{32,128}$').hasMatch(first), isTrue);
    expect(await LoyaltyService.guestKey(), first);
  });

  test('con sesion no envia clave de invitado y usa lo que responde el servidor', () async {
    final result = await LoyaltyService.redeemQr(token: 't1', signedIn: true);
    expect(calls.single['name'], 'canjearQrSellos');
    expect(calls.single['token'], 't1');
    expect(calls.single.containsKey('guestKey'), isFalse);
    expect(result.points, 3);
    expect(result.branchName, 'Uno');
  });

  test('como invitado envia su clave', () async {
    await LoyaltyService.redeemQr(token: 't1', signedIn: false);
    expect(calls.single['guestKey'], await LoyaltyService.guestKey());
  });

  test('migrar no llama al servidor si el telefono nunca canjeo como invitado', () async {
    await LoyaltyService.migrateGuestStamps();
    expect(calls, isEmpty);
  });

  test('migrar envia la clave guardada', () async {
    final key = await LoyaltyService.guestKey();
    await LoyaltyService.migrateGuestStamps();
    expect(calls.single, {'name': 'migrarSellosInvitado', 'guestKey': key});
  });

  group('mensajes de error', () {
    String mensaje(String code, [String? message]) => LoyaltyService.redeemErrorMessage(
          FirebaseFunctionsException(code: code, message: message ?? ''),
          isEn: false,
        );

    test('distingue cada motivo', () {
      expect(mensaje('already-exists'), contains('ya fue utilizado'));
      expect(mensaje('deadline-exceeded'), contains('expirado'));
      expect(mensaje('not-found'), contains('no válido'));
      expect(mensaje('failed-precondition', 'suspendida'), contains('suscripción'));
      expect(mensaje('failed-precondition', 'sin-confirmar'), contains('confirmación'));
    });

    test('sin conexion pide reintentar', () {
      expect(mensaje('unavailable'), contains('conexión'));
      expect(LoyaltyService.redeemErrorMessage(Exception('x'), isEn: false), contains('conexión'));
    });
  });
}
