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

/// Código personal del comensal: el mismo QR en la app y en sus tarjetas de Google Wallet.
class MemberCode {
  static const String qrPrefix = 'HQM:';
  final String code;

  const MemberCode(this.code);

  factory MemberCode.fromCode(String code) => MemberCode(code.trim().toUpperCase());

  String get qrValue => '$qrPrefix$code';

  /// "ABCDE23456" -> "ABCDE-23456"
  String get display => code.length == 10 ? '${code.substring(0, 5)}-${code.substring(5)}' : code;

  /// ¿Es el QR de un comensal? (lo que escanea la hueca)
  static bool looksLikeMemberQr(String raw) => raw.trim().toUpperCase().startsWith(qrPrefix);
}

/// Resultado de dar sellos a un comensal escaneando su QR.
class CustomerStampResult {
  final String customerName;
  final int stamps;
  final int huecaStamps;
  final int target;
  final String branchName;

  const CustomerStampResult({
    required this.customerName,
    required this.stamps,
    required this.huecaStamps,
    required this.target,
    required this.branchName,
  });
}

/// Resultado de canjear el premio de un comensal escaneando su QR.
class RewardRedemptionResult {
  final String customerName;
  final String reward;
  final int stampsUsed;
  final int remaining;
  final int target;

  const RewardRedemptionResult({
    required this.customerName,
    required this.reward,
    required this.stampsUsed,
    required this.remaining,
    required this.target,
  });
}

/// Dirección pública de la app web, para el QR con el que el cliente guarda la tarjeta.
const String kAppUrl = 'https://huequito-b091a.web.app';

/// Enlace que abre la página para guardar la tarjeta de una hueca sin instalar la app.
String joinWalletUrl(String huecaId) => '$kAppUrl/#/unirse?h=${Uri.encodeComponent(huecaId)}';

/// Un sello recibido, para el historial del comensal.
class StampLogEntry {
  final String huecaId;
  final String huecaName;
  final int stamps;
  final String branchName;
  final String via;
  final String reward;
  final DateTime? date;

  /// Es un premio canjeado (los sellos bajaron), no una entrega de sellos.
  bool get isRedemption => via == 'canje';

  const StampLogEntry({
    required this.huecaId,
    required this.huecaName,
    required this.stamps,
    required this.branchName,
    required this.via,
    this.reward = '',
    required this.date,
  });

  factory StampLogEntry.fromMap(Map data) {
    final millis = data['date'];
    return StampLogEntry(
      huecaId: data['huecaId']?.toString() ?? '',
      huecaName: data['huecaName']?.toString() ?? '',
      stamps: (data['stamps'] as num?)?.toInt() ?? 0,
      branchName: data['branchName']?.toString() ?? '',
      via: data['via']?.toString() ?? '',
      reward: data['reward']?.toString() ?? '',
      date: millis is num ? DateTime.fromMillisecondsSinceEpoch(millis.toInt()) : null,
    );
  }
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

  /// El dueño autoriza o retira la participación de su hueca en el álbum por zona.
  static Future<void> setZoneRewardConsent({required String huecaId, required bool accepted}) async {
    await _call('autorizarPremioZona', {'huecaId': huecaId, 'accepted': accepted});
  }

  static String _memberPref(String uid) => 'member_code_$uid';

  /// Código del comensal guardado en el teléfono, para mostrar el QR aunque no haya conexión.
  static Future<MemberCode?> cachedMemberCode(String uid) async {
    final prefs = await SharedPreferences.getInstance();
    final code = prefs.getString(_memberPref(uid));
    return code == null ? null : MemberCode.fromCode(code);
  }

  /// Pide al servidor el código del comensal (lo crea la primera vez) y lo guarda en el teléfono.
  static Future<MemberCode> memberCode(String uid) async {
    final data = await _call('miCodigoSocio', {});
    final member = MemberCode.fromCode(data['code'].toString());
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(_memberPref(uid), member.code);
    return member;
  }

  /// La hueca escanea el QR del comensal y le da sellos.
  static Future<CustomerStampResult> stampCustomer({
    required String huecaId,
    required String code,
    required int stamps,
  }) async {
    final data = await _call('sellarCliente', {'huecaId': huecaId, 'code': code, 'stamps': stamps});
    return CustomerStampResult(
      customerName: data['customerName']?.toString() ?? 'Cliente',
      stamps: (data['stamps'] as num?)?.toInt() ?? stamps,
      huecaStamps: (data['huecaStamps'] as num?)?.toInt() ?? 0,
      target: (data['target'] as num?)?.toInt() ?? 5,
      branchName: data['branchName']?.toString() ?? '',
    );
  }

  /// Últimos sellos que recibió el comensal (del más nuevo al más viejo).
  static Future<List<StampLogEntry>> stampHistory() async {
    final data = await _call('miHistorialSellos', {});
    final items = data['items'];
    if (items is! List) return const [];
    return [for (final item in items) if (item is Map) StampLogEntry.fromMap(item)];
  }

  /// Enlace del botón oficial de Google Wallet con la tarjeta de esa hueca.
  static Future<String> walletPassUrl(String huecaId) async {
    final data = await _call('paseWallet', {'huecaId': huecaId});
    return data['url'].toString();
  }

  /// La hueca canjea el premio del comensal escaneando su QR (app o Google Wallet).
  static Future<RewardRedemptionResult> redeemCustomerReward({required String huecaId, required String code}) async {
    final data = await _call('canjearPremioCliente', {'huecaId': huecaId, 'code': code});
    return RewardRedemptionResult(
      customerName: data['customerName']?.toString() ?? 'Cliente',
      reward: data['reward']?.toString() ?? '',
      stampsUsed: (data['stampsUsed'] as num?)?.toInt() ?? 0,
      remaining: (data['remaining'] as num?)?.toInt() ?? 0,
      target: (data['target'] as num?)?.toInt() ?? 5,
    );
  }

  /// Mensaje para el negocio cuando el servidor no deja dar los sellos.
  static String stampCustomerErrorMessage(Object error) {
    final code = error is FirebaseFunctionsException ? error.code : '';
    // En la web el mensaje llega con el código HTTP al final ("... [429]")
    final message = error is FirebaseFunctionsException
        ? error.message?.replaceAll(RegExp(r'\s*\[\d+\]$'), '')
        : null;
    switch (code) {
      case 'invalid-argument':
      case 'not-found':
      case 'resource-exhausted':
      case 'permission-denied':
      case 'out-of-range':
        return message ?? 'No se pudo validar este QR.';
      case 'failed-precondition':
        return message == 'suspendida'
            ? 'No puedes entregar sellos por ahora: la suscripción está pendiente de pago.'
            : 'Tu hueca todavía no está confirmada por administración.';
      default:
        return 'No se pudieron dar los sellos. Revisa tu conexión e inténtalo de nuevo.';
    }
  }

  /// Mensaje para el comensal si no se pudo crear la tarjeta del Wallet.
  static String walletErrorMessage(Object error, {required bool isEn}) {
    final code = error is FirebaseFunctionsException ? error.code : '';
    if (code == 'failed-precondition') {
      return isEn
          ? 'Google Wallet cards are not available yet.'
          : 'Las tarjetas de Google Wallet todavía no están disponibles.';
    }
    return isEn
        ? 'Could not create the Google Wallet card. Try again.'
        : 'No se pudo crear la tarjeta de Google Wallet. Inténtalo de nuevo.';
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
