import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import '../models/gastronomic_profile.dart';

/// Resultado de la migración de preguntas viejas al formato nuevo.
class QuizMigrationReport {
  final int copied;
  final int skipped;
  final List<String> log;

  const QuizMigrationReport({required this.copied, required this.skipped, required this.log});
}

class QuizRepository {
  /// Colección con el formato nuevo (pesos, tags, tipos y condiciones).
  static const String collectionV2 = 'quiz_questions_v2';

  /// Colección vieja: la sigue leyendo la app v5 de Android, por eso no se toca.
  static const String legacyCollection = 'quiz_questions';

  final FirebaseFirestore? _injected;

  QuizRepository({FirebaseFirestore? firestore}) : _injected = firestore;

  FirebaseFirestore get _firestore => _injected ?? FirebaseFirestore.instance;

  CollectionReference<Map<String, dynamic>> get _collection => _firestore.collection(collectionV2);
  CollectionReference<Map<String, dynamic>> get _legacy => _firestore.collection(legacyCollection);

  static List<QuizQuestion> _parse(QuerySnapshot<Map<String, dynamic>> snapshot) =>
      snapshot.docs.map((doc) => QuizQuestion.fromMap(doc.data(), doc.id)).toList();

  /// Preguntas viejas convertidas a pesos {perfil: 1}; si no hay, las de por defecto.
  Future<List<QuizQuestion>> _legacyOrDefaults() async {
    try {
      final snapshot = await _legacy.orderBy('order').get();
      if (snapshot.docs.isNotEmpty) return _parse(snapshot);
    } catch (_) {}
    return defaultQuizQuestions;
  }

  /// Lee la colección nueva. Mientras esté vacía (o no se pueda leer), usa la vieja convertida.
  Stream<List<QuizQuestion>> streamQuestions() {
    try {
      return _collection
          .orderBy('order')
          .snapshots()
          .asyncMap((snapshot) async => snapshot.docs.isEmpty ? await _legacyOrDefaults() : _parse(snapshot))
          .transform(_fallbackOnError());
    } catch (_) {
      return Stream.fromFuture(_legacyOrDefaults());
    }
  }

  /// Si el stream falla antes de entregar datos (p. ej. por reglas), entrega la versión vieja.
  StreamTransformer<List<QuizQuestion>, List<QuizQuestion>> _fallbackOnError() {
    return StreamTransformer.fromHandlers(
      handleError: (error, stack, sink) async => sink.add(await _legacyOrDefaults()),
    );
  }

  Future<List<QuizQuestion>> getQuestions() async {
    try {
      final snapshot = await _collection.orderBy('order').get();
      if (snapshot.docs.isNotEmpty) return _parse(snapshot);
    } catch (_) {}
    return _legacyOrDefaults();
  }

  Future<void> saveQuestion(QuizQuestion question) async {
    if (question.id.isEmpty) {
      final docRef = _collection.doc();
      final newQuestion = question.copyWith(id: docRef.id);
      await docRef.set(newQuestion.toMap());
    } else {
      await _collection.doc(question.id).set(question.toMap(), SetOptions(merge: true));
    }
  }

  Future<void> deleteQuestion(String id) async {
    await _collection.doc(id).delete();
  }

  Future<void> resetToDefaults() async {
    final snapshot = await _collection.get();
    final batch = _firestore.batch();
    for (var doc in snapshot.docs) {
      batch.delete(doc.reference);
    }
    for (var q in defaultQuizQuestions) {
      final docRef = _collection.doc();
      final item = q.copyWith(id: docRef.id);
      batch.set(docRef, item.toMap());
    }
    await batch.commit();
  }

  /// Copia las preguntas viejas a la colección nueva, ya convertidas (cada opción pasa a
  /// `weights: {perfil: 1}`). Es idempotente: usa el mismo id y salta las que ya existen.
  /// No borra ni modifica la colección vieja.
  Future<QuizMigrationReport> migrateLegacyToV2() async {
    final log = <String>[];
    var copied = 0, skipped = 0;
    final legacy = await _legacy.get();
    log.add('Preguntas viejas encontradas: ${legacy.docs.length}');
    for (final doc in legacy.docs) {
      final target = _collection.doc(doc.id);
      if ((await target.get()).exists) {
        skipped++;
        log.add('Ya migrada, se salta: ${doc.id}');
        continue;
      }
      final q = QuizQuestion.fromMap(doc.data(), doc.id);
      await target.set({
        ...q.toMap(),
        'migratedFrom': legacyCollection,
        'migratedAt': FieldValue.serverTimestamp(),
      });
      copied++;
      log.add('Migrada: ${doc.id} (${q.titleEs})');
    }
    log.add('Listo: $copied copiadas, $skipped ya existían');
    for (final line in log) {
      debugPrint('[quiz-migracion] $line');
    }
    return QuizMigrationReport(copied: copied, skipped: skipped, log: log);
  }
}
