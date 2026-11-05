import 'package:flutter_test/flutter_test.dart';
import 'package:hue_quito/repositories/hueca_repository.dart';
import 'package:hue_quito/repositories/review_moderation_repository.dart';

Review _review(String userId) => Review(
      id: userId,
      huecaId: 'h1',
      userId: userId,
      rating: 5,
      comment: 'Rico',
      userName: userId,
      userPic: '',
    );

void main() {
  test('oculta solo las reseñas de usuarios bloqueados', () {
    final visible = ReviewModerationRepository.visibleReviews(
      [_review('ana'), _review('beto'), _review('caro')],
      {'beto'},
    );
    expect(visible.map((r) => r.userId), ['ana', 'caro']);
  });

  test('una persona tiene un solo ID de denuncia por reseña', () {
    expect(ReviewReport.docId('h1', 'r1', 'u1'), ReviewReport.docId('h1', 'r1', 'u1'));
    expect(ReviewReport.docId('h1', 'r1', 'u1'), isNot(ReviewReport.docId('h1', 'r1', 'u2')));
  });

  test('un motivo desconocido se muestra como otro motivo', () {
    const report = ReviewReport(
      id: 'x',
      huecaId: 'h1',
      reviewId: 'r1',
      reviewerId: 'u1',
      reviewerName: 'Ana',
      comment: '',
      reason: 'raro',
      reporterId: 'u2',
      status: ReviewReport.pending,
    );
    expect(report.reasonLabel(), 'Otro motivo');
    expect(report.reasonLabel(isEn: true), 'Other reason');
  });
}
