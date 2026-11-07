import 'dart:math';

import 'package:cloud_functions/cloud_functions.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Resultado de canjear un QR de sellos en el servidor.
class StampRedemption {
  final String huecaId;
  final String branchId;
  final String branchName;
  final int points;

  const StampRedemption({
    required this.huecaId,
    required this.branchId,
    required this.branchName,
    required this.points,
  });
}

/// Sellos y premios de zona: solo el servidor los entrega (ver functions/index.js).
class LoyaltyService {
  LoyaltyService._();

  static const String _guestKeyPref = 'guest_stamp_key';
  static const String _region = 'southamerica-east1';

  /// En pruebas se reemplaza para no llamar a Firebase.
  @visibleForTesting
  static Future<Map<String, dynamic>> Function(String name, Map<String, dynamic> data)? callOverride;

  static Future<Map<String, dynamic>> _call(String name, Map<String, dynamic> data) async {
    final override = callOverride;
    if (override != null) return override(name, data);
    final result = await FirebaseFunctions.instanceFor(region: _region).httpsCallable(name).call(data);
    return Map<String, dynamic>.from(result.data as Map);
  }

  /// Clave aleatoria de este teléfono para los sellos ganados sin iniciar sesión.
  static Future<String> guestKey() async {
    final prefs = await SharedPreferences.getInstance();
    final existing = prefs.getString(_guestKeyPref);
    if (existing != null && existing.isNotEmpty) return existing;
    const chars = 'ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789';
    final random = Random.secure();
    final key = List.generate(48, (_) => chars[random.nextInt(chars.length)]).join();
    await prefs.setString(_guestKeyPref, key);
    return key;
  }

  /// Canjea un QR. Lanza [FirebaseFunctionsException] si el servidor lo rechaza.
  static Future<StampRedemption> redeemQr({required String token, required bool signedIn}) async {
    final data = await _call('canjearQrSellos', {
      'token': token,
      if (!signedIn) 'guestKey': await guestKey(),
    });
    return StampRedemption(
      huecaId: data['huecaId'].toString(),
      branchId: data['branchId'].toString(),
      branchName: data['branchName'].toString(),
      points: (data['points'] as num).toInt(),
    );
  }

  /// Pasa a la cuenta los sellos ganados como invitado en este teléfono.
  static Future<void> migrateGuestStamps() async {
    final prefs = await SharedPreferences.getInstance();
    final key = prefs.getString(_guestKeyPref);
    if (key == null || key.isEmpty) return;
    await _call('migrarSellosInvitado', {'guestKey': key});
  }

  static Future<void> claimZonePrize({required String sector, required String huecaId}) async {
    await _call('reclamarPremioZona', {'sector': sector, 'huecaId': huecaId});
  }

  /// Mensaje para el usuario según el motivo por el que el servidor rechazó el QR.
  static String redeemErrorMessage(Object error, {required bool isEn}) {
    final code = error is FirebaseFunctionsException ? error.code : '';
    final message = error is FirebaseFunctionsException ? error.message : null;
    switch (code) {
      case 'already-exists':
        return isEn
            ? 'This QR code has already been used.'
            : 'Este código QR ya fue utilizado y no puede ser usado de nuevo.';
      case 'deadline-exceeded':
        return isEn
            ? 'This QR code has expired. Ask the store for a fresh code.'
            : 'Este código QR ha expirado. Pide al negocio que genere uno nuevo.';
      case 'not-found':
      case 'invalid-argument':
        return isEn
            ? 'Invalid QR code. Please request a new code from the store.'
            : 'Código QR no válido. Solicita al negocio generar uno nuevo.';
      case 'failed-precondition':
        if (message == 'suspendida') {
          return isEn
              ? 'This spot cannot give stamps right now (subscription pending).'
              : 'Esta hueca no puede entregar sellos por ahora (suscripción pendiente de pago).';
        }
        return isEn
            ? 'This spot is pending admin confirmation. Stamps cannot be recorded yet.'
            : 'Esta hueca está pendiente de confirmación por administración. Los sellos no están habilitados aún.';
      default:
        return isEn
            ? 'Could not save your stamp. Check your connection and scan the code again.'
            : 'No se pudo guardar tu sello. Revisa tu conexión y escanea el código de nuevo.';
    }
  }
}
