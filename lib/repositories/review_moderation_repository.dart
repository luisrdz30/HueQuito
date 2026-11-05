import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hue_quito/repositories/hueca_repository.dart';

/// Denuncia de una reseña. Cada usuario denuncia una misma reseña una sola vez:
/// el ID del documento combina hueca, reseña y denunciante.
class ReviewReport {
  static const String pending = 'pending';
  static const String dismissed = 'dismissed';
  static const String removed = 'removed';

  /// Motivos que aceptan las reglas de Firestore: clave -> (español, inglés)
  static const Map<String, (String, String)> reasons = {
    'offensive': ('Lenguaje ofensivo o acoso', 'Offensive language or harassment'),
    'spam': ('Spam o publicidad', 'Spam or advertising'),
    'false': ('Información falsa', 'False information'),
    'inappropriate': ('Contenido inapropiado', 'Inappropriate content'),
    'other': ('Otro motivo', 'Other reason'),
  };

  static String docId(String huecaId, String reviewId, String reporterId) =>
      '${huecaId}_${reviewId}_$reporterId';

  final String id;
  final String huecaId;
  final String reviewId;
  final String reviewerId;
  final String reviewerName;
  final String comment;
  final String reason;
  final String reporterId;
  final String status;
  final DateTime? createdAt;

  const ReviewReport({
    required this.id,
    required this.huecaId,
    required this.reviewId,
    required this.reviewerId,
    required this.reviewerName,
    required this.comment,
    required this.reason,
    required this.reporterId,
    required this.status,
    this.createdAt,
  });

  factory ReviewReport.fromMap(String id, Map<String, dynamic> data) {
    final created = data['createdAt'];
    return ReviewReport(
      id: id,
      huecaId: data['huecaId']?.toString() ?? '',
      reviewId: data['reviewId']?.toString() ?? '',
      reviewerId: data['reviewerId']?.toString() ?? '',
      reviewerName: data['reviewerName']?.toString() ?? '',
      comment: data['comment']?.toString() ?? '',
      reason: data['reason']?.toString() ?? 'other',
      reporterId: data['reporterId']?.toString() ?? '',
      status: data['status']?.toString() ?? pending,
      createdAt: created is Timestamp ? created.toDate() : null,
    );
  }

  String reasonLabel({bool isEn = false}) {
    final labels = reasons[reason] ?? reasons['other']!;
    return isEn ? labels.$2 : labels.$1;
  }
}

/// Usuario que el usuario actual decidió bloquear
class BlockedUser {
  final String id;
  final String name;
  const BlockedUser({required this.id, required this.name});
}

class ReviewModerationRepository {
  final FirebaseFirestore _db;
  ReviewModerationRepository(this._db);

  CollectionReference<Map<String, dynamic>> get _reports => _db.collection('review_reports');

  CollectionReference<Map<String, dynamic>> _blocked(String uid) =>
      _db.collection('users').doc(uid).collection('blocked_users');

  /// Oculta las reseñas de los usuarios bloqueados
  static List<Review> visibleReviews(List<Review> reviews, Set<String> blockedIds) =>
      reviews.where((r) => !blockedIds.contains(r.userId)).toList();

  Future<void> report({required Review review, required String reporterId, required String reason}) {
    return _reports.doc(ReviewReport.docId(review.huecaId, review.id, reporterId)).set({
      'huecaId': review.huecaId,
      'reviewId': review.id,
      'reviewerId': review.userId,
      'reviewerName': review.userName,
      'comment': review.comment,
      'reason': reason,
      'reporterId': reporterId,
      'status': ReviewReport.pending,
      'createdAt': FieldValue.serverTimestamp(),
    });
  }

  Future<Set<String>> blockedIds(String uid) async {
    final snap = await _blocked(uid).get();
    return snap.docs.map((d) => d.id).toSet();
  }

  Future<List<BlockedUser>> blockedUsers(String uid) async {
    final snap = await _blocked(uid).get();
    return snap.docs
        .map((d) => BlockedUser(id: d.id, name: d.data()['name']?.toString() ?? ''))
        .toList();
  }

  Future<void> block({required String uid, required String blockedId, required String name}) {
    return _blocked(uid).doc(blockedId).set({
      'name': name,
      'createdAt': FieldValue.serverTimestamp(),
    });
  }

  Future<void> unblock({required String uid, required String blockedId}) =>
      _blocked(uid).doc(blockedId).delete();

  /// ADMIN: denuncias sin resolver, las más recientes primero
  Stream<List<ReviewReport>> watchPending() {
    return _reports.where('status', isEqualTo: ReviewReport.pending).snapshots().map((snap) {
      final list = snap.docs.map((d) => ReviewReport.fromMap(d.id, d.data())).toList();
      list.sort((a, b) => (b.createdAt ?? DateTime.now()).compareTo(a.createdAt ?? DateTime.now()));
      return list;
    });
  }

  /// ADMIN: marca como resueltas todas las denuncias pendientes de esa reseña
  Future<void> resolve(ReviewReport report, String status) async {
    final snap = await _reports.where('status', isEqualTo: ReviewReport.pending).get();
    final batch = _db.batch();
    for (final doc in snap.docs) {
      final data = doc.data();
      if (data['huecaId'] == report.huecaId && data['reviewId'] == report.reviewId) {
        batch.update(doc.reference, {'status': status});
      }
    }
    await batch.commit();
  }
}

final reviewModerationRepositoryProvider = Provider<ReviewModerationRepository>((ref) {
  return ReviewModerationRepository(FirebaseFirestore.instance);
});

final pendingReviewReportsProvider = StreamProvider.autoDispose<List<ReviewReport>>((ref) {
  return ref.watch(reviewModerationRepositoryProvider).watchPending();
});
