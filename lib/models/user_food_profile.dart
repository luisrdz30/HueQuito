import 'dart:convert';

import 'package:cloud_firestore/cloud_firestore.dart';

/// Perfil gastronómico que sale del quiz (versión 2).
/// Se guarda en `users/{uid}.perfilGastronomico` o, para invitados, en SharedPreferences.
class UserFoodProfile {
  static const int currentVersion = 2;

  /// Porcentaje de cada perfil (suman 1).
  final Map<String, double> scores;
  final String principal;
  final String? secundario;
  final int? picante;
  final String? ambiente;
  final String? horario;
  final int? presupuesto;
  final String? sector;
  final DateTime? updatedAt;
  final int version;

  const UserFoodProfile({
    required this.scores,
    required this.principal,
    this.secundario,
    this.picante,
    this.ambiente,
    this.horario,
    this.presupuesto,
    this.sector,
    this.updatedAt,
    this.version = currentVersion,
  });

  /// Perfil armado solo con el perfil viejo (`preferences.persona`), para quien hizo el quiz antes.
  factory UserFoodProfile.fromLegacyPersona(String persona, {String? sector}) => UserFoodProfile(
        scores: {persona: 1.0},
        principal: persona,
        sector: sector,
        version: 1,
      );

  UserFoodProfile copyWith({String? sector, DateTime? updatedAt}) => UserFoodProfile(
        scores: scores,
        principal: principal,
        secundario: secundario,
        picante: picante,
        ambiente: ambiente,
        horario: horario,
        presupuesto: presupuesto,
        sector: sector ?? this.sector,
        updatedAt: updatedAt ?? this.updatedAt,
        version: version,
      );

  Map<String, dynamic> toMap({bool serverTime = false}) => {
        'scores': scores,
        'principal': principal,
        'secundario': secundario,
        'picante': picante,
        'ambiente': ambiente,
        'horario': horario,
        'presupuesto': presupuesto,
        'sector': sector,
        'updatedAt': serverTime
            ? FieldValue.serverTimestamp()
            : (updatedAt ?? DateTime.now()).toIso8601String(),
        'version': version,
      };

  static UserFoodProfile? fromMap(dynamic raw) {
    if (raw is! Map) return null;
    final principal = raw['principal']?.toString();
    if (principal == null || principal.isEmpty) return null;
    final scores = <String, double>{};
    if (raw['scores'] is Map) {
      (raw['scores'] as Map).forEach((k, v) {
        if (v is num) scores[k.toString()] = v.toDouble();
      });
    }
    int? readInt(dynamic v) => v is num ? v.toInt() : int.tryParse(v?.toString() ?? '');
    String? readStr(dynamic v) => (v == null || v.toString().isEmpty) ? null : v.toString();
    final rawDate = raw['updatedAt'];
    return UserFoodProfile(
      scores: scores.isEmpty ? {principal: 1.0} : scores,
      principal: principal,
      secundario: readStr(raw['secundario']),
      picante: readInt(raw['picante']),
      ambiente: readStr(raw['ambiente']),
      horario: readStr(raw['horario']),
      presupuesto: readInt(raw['presupuesto']),
      sector: readStr(raw['sector']),
      updatedAt: rawDate is Timestamp
          ? rawDate.toDate()
          : (rawDate is String ? DateTime.tryParse(rawDate) : null),
      version: readInt(raw['version']) ?? currentVersion,
    );
  }

  String toJson() => jsonEncode(toMap());

  static UserFoodProfile? fromJson(String? json) {
    if (json == null || json.isEmpty) return null;
    try {
      return fromMap(jsonDecode(json));
    } catch (_) {
      return null;
    }
  }
}
