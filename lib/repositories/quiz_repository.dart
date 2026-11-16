import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import '../models/gastronomic_profile.dart';
import '../models/quiz_seed_bank.dart';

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

  /// Mientras la colección nueva esté vacía (o no se pueda leer) se usa el banco inicial.
  Future<List<QuizQuestion>> _legacyOrDefaults() async => quizSeedBankV2;

  /// Lee la colección nueva. Mientras esté vacía (o no se pueda leer), usa el banco inicial.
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

  /// Cuántas preguntas hay guardadas de verdad en la colección nueva. Con 0, el quiz usa el
  /// banco inicial que viene en el código y el admin no debe editar sueltas (crearía una sola).
  Stream<int> streamStoredCount() {
    try {
      return _collection.snapshots().map((s) => s.docs.length).handleError((_) {});
    } catch (_) {
      return Stream.value(0);
    }
  }

  /// Guarda el orden nuevo (1, 2, 3...) de todas las preguntas en un solo lote.
  Future<void> saveOrder(List<QuizQuestion> ordered) async {
    final batch = _firestore.batch();
    for (var i = 0; i < ordered.length; i++) {
      batch.update(_collection.doc(ordered[i].id), {'order': i + 1});
    }
    await batch.commit();
  }

  Future<void> setActive(String id, bool active) => _collection.doc(id).update({'active': active});

  /// Carga el banco inicial en la colección nueva. Idempotente: no pisa las que ya existen.
  Future<QuizMigrationReport> importSeedBank() async {
    final log = <String>[];
    var copied = 0, skipped = 0;
    for (final q in quizSeedBankV2) {
      final ref = _collection.doc(q.id);
      if ((await ref.get()).exists) {
        skipped++;
        log.add('Ya existe, se salta: ${q.id}');
        continue;
      }
      await ref.set(q.toMap());
      copied++;
      log.add('Cargada: ${q.id} (${q.titleEs})');
    }
    log.add('Listo: $copied cargadas, $skipped ya existían');
    for (final line in log) {
      debugPrint('[quiz-banco] $line');
    }
    return QuizMigrationReport(copied: copied, skipped: skipped, log: log);
  }

  /// Copia las preguntas viejas a la colección nueva, ya convertidas (cada opción pasa a
  /// `weights: {perfil: 1}`). Entran desactivadas porque el banco nuevo ya cubre esos temas;
  /// el admin puede activarlas. Es idempotente: usa el mismo id y salta las que ya existen.
  /// No borra ni modifica la colección vieja.
  Future<QuizMigrationReport> migrateLegacyToV2() async {
    final log = <String>[];
    var copied = 0, skipped = 0;
    final legacy = await _legacy.get();
    log.add('Preguntas viejas encontradas: ${legacy.docs.length}');
    // Van al final de la lista, después de las que ya hay, para no mezclarse con el banco nuevo
    final current = await _collection.get();
    var nextOrder = current.docs
            .map((d) => (d.data()['order'] as num?)?.toInt() ?? 0)
            .fold<int>(0, (a, b) => a > b ? a : b) +
        1;
    for (final doc in legacy.docs) {
      final target = _collection.doc(doc.id);
      if ((await target.get()).exists) {
        skipped++;
        log.add('Ya migrada, se salta: ${doc.id}');
        continue;
      }
      final q = QuizQuestion.fromMap(doc.data(), doc.id);
      await target.set({
        ...q.copyWith(active: false, pool: 'extra', order: nextOrder++).toMap(),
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
