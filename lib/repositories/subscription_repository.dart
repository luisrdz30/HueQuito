import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hue_quito/repositories/hueca_repository.dart';

/// Sellos gratis si el admin todavía no guardó otro valor (igual que en las Cloud Functions).
const int kDefaultFreeTierMaxStamps = 50;

/// Configuración global de suscripciones para las huecas.
///
/// Se guarda en dos documentos: `settings/subscription` (precio, sellos gratis y días de gracia),
/// que puede leer cualquiera, y `settings/payment` (cuenta bancaria, cédula y correo de cobro),
/// que solo leen los dueños de huecas y el admin.
class SubscriptionSettings {
  final double monthlyPrice;
  final int freeTierMaxStamps;
  final int gracePeriodDays;
  final String bankName;
  final String accountType;
  final String accountNumber;
  final String accountHolder;
  final String identificationNumber; // Cédula o RUC
  final String notificationEmail;

  /// Campos que van en el documento privado `settings/payment`.
  static const paymentKeys = [
    'bankName', 'accountType', 'accountNumber', 'accountHolder', 'identificationNumber', 'notificationEmail',
  ];

  const SubscriptionSettings({
    this.monthlyPrice = 9.99,
    this.freeTierMaxStamps = kDefaultFreeTierMaxStamps,
    this.gracePeriodDays = 7,
    this.bankName = '',
    this.accountType = '',
    this.accountNumber = '',
    this.accountHolder = '',
    this.identificationNumber = '',
    this.notificationEmail = '',
  });

  /// Lee la configuración pública y, si se pudo leer, la de pago.
  factory SubscriptionSettings.fromMap(Map<String, dynamic>? data, [Map<String, dynamic>? payment]) {
    if (data == null && payment == null) return const SubscriptionSettings();
    final d = data ?? const <String, dynamic>{};
    final merged = {...d, ...?payment};
    String text(String key) => merged[key]?.toString() ?? '';
    return SubscriptionSettings(
      monthlyPrice: (d['monthlyPrice'] as num?)?.toDouble() ?? 9.99,
      freeTierMaxStamps: (d['freeTierMaxStamps'] as num?)?.toInt() ?? kDefaultFreeTierMaxStamps,
      gracePeriodDays: (d['gracePeriodDays'] as num?)?.toInt() ?? 7,
      bankName: text('bankName'),
      accountType: text('accountType'),
      accountNumber: text('accountNumber'),
      accountHolder: text('accountHolder'),
      identificationNumber: text('identificationNumber'),
      notificationEmail: text('notificationEmail'),
    );
  }

  /// Lo que puede ver cualquiera: precio, sellos gratis y días de gracia.
  Map<String, dynamic> toPublicMap() => {
        'monthlyPrice': monthlyPrice,
        'freeTierMaxStamps': freeTierMaxStamps,
        'gracePeriodDays': gracePeriodDays,
        'updatedAt': FieldValue.serverTimestamp(),
      };

  /// Datos para la transferencia: solo dueños de huecas y admin.
  Map<String, dynamic> toPaymentMap() => {
        'bankName': bankName,
        'accountType': accountType,
        'accountNumber': accountNumber,
        'accountHolder': accountHolder,
        'identificationNumber': identificationNumber,
        'notificationEmail': notificationEmail,
        'updatedAt': FieldValue.serverTimestamp(),
      };

  Map<String, dynamic> toMap() => {...toPublicMap(), ...toPaymentMap()};
}

enum HuecaSubscriptionState {
  freeTier,     // Dentro de los sellos gratis de prueba (freeTierMaxStamps)
  gracePeriod,  // Llegó a la meta de sellos gratis, dentro de los días de gracia para pagar
  underReview,  // Comprobante de transferencia subido, esperando validación
  active,       // Pago aprobado, suscripción vigente (30 días)
  suspended,    // Gracia vencida sin pagar: no entrega sellos ni envía avisos (sigue visible)
}

class HuecaSubscriptionInfo {
  final HuecaSubscriptionState state;
  final int stampsGiven;
  final int maxFreeStamps;
  final int daysRemainingInGrace;
  final DateTime? gracePeriodEnd;
  final DateTime? nextCutoffDate;
  final DateTime? lastPaymentDate;
  final String? receiptImageUrl;
  final String? referenceNumber;
  final String? rejectionReason;
  final double price;

  const HuecaSubscriptionInfo({
    required this.state,
    required this.stampsGiven,
    required this.maxFreeStamps,
    this.daysRemainingInGrace = 0,
    this.gracePeriodEnd,
    this.nextCutoffDate,
    this.lastPaymentDate,
    this.receiptImageUrl,
    this.referenceNumber,
    this.rejectionReason,
    required this.price,
  });

  bool get isLocked => state == HuecaSubscriptionState.suspended;
  bool get needsPayment => state == HuecaSubscriptionState.gracePeriod || state == HuecaSubscriptionState.suspended;
  bool get isUnderReview => state == HuecaSubscriptionState.underReview;
  bool get isFreeTier => state == HuecaSubscriptionState.freeTier;
  bool get isActive => state == HuecaSubscriptionState.active;
}

final subscriptionRepositoryProvider = Provider<SubscriptionRepository>((ref) {
  try {
    return SubscriptionRepository(FirebaseFirestore.instance);
  } catch (_) {
    return SubscriptionRepository(null);
  }
});

final subscriptionSettingsProvider = StreamProvider<SubscriptionSettings>((ref) {
  try {
    return ref.watch(subscriptionRepositoryProvider).streamSettings();
  } catch (_) {
    return Stream.value(const SubscriptionSettings());
  }
});

class SubscriptionRepository {
  final FirebaseFirestore? _firestore;

  SubscriptionRepository([FirebaseFirestore? firestore]) : _firestore = firestore;
  FirebaseFirestore get firestore => _firestore ?? FirebaseFirestore.instance;

  /// Datos de pago: si quien pregunta no es dueño de una hueca ni admin, las reglas no lo dejan leer.
  Future<Map<String, dynamic>?> _paymentData(FirebaseFirestore db) async {
    try {
      final doc = await db.collection('settings').doc('payment').get();
      return doc.data();
    } catch (_) {
      return null;
    }
  }

  /// Obtiene los ajustes globales de suscripciones
  Future<SubscriptionSettings> getSettings() async {
    try {
      final db = _firestore ?? FirebaseFirestore.instance;
      final doc = await db.collection('settings').doc('subscription').get();
      return SubscriptionSettings.fromMap(doc.data(), await _paymentData(db));
    } catch (_) {
      return const SubscriptionSettings();
    }
  }

  /// Stream en tiempo real de los ajustes globales
  Stream<SubscriptionSettings> streamSettings() {
    try {
      final db = _firestore ?? FirebaseFirestore.instance;
      return db
          .collection('settings')
          .doc('subscription')
          .snapshots()
          .asyncMap((doc) async => SubscriptionSettings.fromMap(doc.data(), await _paymentData(db)))
          .handleError((_) => const SubscriptionSettings());
    } catch (_) {
      return Stream.value(const SubscriptionSettings());
    }
  }

  /// Actualiza los ajustes globales. Los datos de pago van al documento privado y se borran del público.
  Future<void> updateSettings(SubscriptionSettings settings) async {
    final batch = firestore.batch();
    batch.set(
      firestore.collection('settings').doc('subscription'),
      {
        ...settings.toPublicMap(),
        for (final k in SubscriptionSettings.paymentKeys) k: FieldValue.delete(),
      },
      SetOptions(merge: true),
    );
    batch.set(firestore.collection('settings').doc('payment'), settings.toPaymentMap(), SetOptions(merge: true));
    await batch.commit();
  }

  /// Calcula el estado exacto de suscripción de una hueca
  HuecaSubscriptionInfo evaluateHuecaSubscription({
    required Hueca hueca,
    required SubscriptionSettings settings,
  }) {
    final subData = hueca.subscription;
    final stampsGiven = hueca.metrics['stampsGiven'] is num
        ? (hueca.metrics['stampsGiven'] as num).toInt()
        : 0;
    final maxFreeStamps = settings.freeTierMaxStamps;
    final explicitStatus = subData['status']?.toString();

    final lastReceipt = subData['lastReceipt'] is Map
        ? Map<String, dynamic>.from(subData['lastReceipt'])
        : null;
    final receiptImageUrl = lastReceipt?['imageUrl']?.toString();
    final referenceNumber = lastReceipt?['referenceNumber']?.toString();
    final rejectionReason = lastReceipt?['rejectionReason']?.toString();

    DateTime? nextCutoff;
    if (subData['nextCutoffDate'] != null) {
      if (subData['nextCutoffDate'] is Timestamp) {
        nextCutoff = (subData['nextCutoffDate'] as Timestamp).toDate();
      } else if (subData['nextCutoffDate'] is String) {
        nextCutoff = DateTime.tryParse(subData['nextCutoffDate']);
      }
    }

    DateTime? lastPayment;
    if (subData['lastPaymentDate'] != null) {
      if (subData['lastPaymentDate'] is Timestamp) {
        lastPayment = (subData['lastPaymentDate'] as Timestamp).toDate();
      } else if (subData['lastPaymentDate'] is String) {
        lastPayment = DateTime.tryParse(subData['lastPaymentDate']);
      }
    }

    final now = DateTime.now();

    // 1. Si está explícitamente en revisión
    if (explicitStatus == 'under_review') {
      return HuecaSubscriptionInfo(
        state: HuecaSubscriptionState.underReview,
        stampsGiven: stampsGiven,
        maxFreeStamps: maxFreeStamps,
        receiptImageUrl: receiptImageUrl,
        referenceNumber: referenceNumber,
        price: settings.monthlyPrice,
        nextCutoffDate: nextCutoff,
        lastPaymentDate: lastPayment,
      );
    }

    // 2. Si está activa (suscripción pagada vigente)
    if (explicitStatus == 'active') {
      if (nextCutoff != null && now.isAfter(nextCutoff)) {
        // Venció el mes pagado -> Inicia periodo de gracia de 7 días
        final graceEnd = nextCutoff.add(Duration(days: settings.gracePeriodDays));
        if (now.isAfter(graceEnd)) {
          return HuecaSubscriptionInfo(
            state: HuecaSubscriptionState.suspended,
            stampsGiven: stampsGiven,
            maxFreeStamps: maxFreeStamps,
            price: settings.monthlyPrice,
            rejectionReason: rejectionReason,
          );
        } else {
          final diff = (graceEnd.difference(now).inSeconds / 86400).ceil().clamp(0, settings.gracePeriodDays);
          return HuecaSubscriptionInfo(
            state: HuecaSubscriptionState.gracePeriod,
            stampsGiven: stampsGiven,
            maxFreeStamps: maxFreeStamps,
            daysRemainingInGrace: diff,
            gracePeriodEnd: graceEnd,
            price: settings.monthlyPrice,
            rejectionReason: rejectionReason,
          );
        }
      }
      return HuecaSubscriptionInfo(
        state: HuecaSubscriptionState.active,
        stampsGiven: stampsGiven,
        maxFreeStamps: maxFreeStamps,
        nextCutoffDate: nextCutoff,
        lastPaymentDate: lastPayment,
        price: settings.monthlyPrice,
      );
    }

    // 3. Si aún no llega a la meta de sellos gratuitos
    if (stampsGiven < maxFreeStamps) {
      return HuecaSubscriptionInfo(
        state: HuecaSubscriptionState.freeTier,
        stampsGiven: stampsGiven,
        maxFreeStamps: maxFreeStamps,
        price: settings.monthlyPrice,
      );
    }

    // 4. Llegó a la meta de sellos gratuitos -> Evaluar fecha de inicio de gracia
    DateTime? graceStart;
    if (subData['gracePeriodStartDate'] != null) {
      if (subData['gracePeriodStartDate'] is Timestamp) {
        graceStart = (subData['gracePeriodStartDate'] as Timestamp).toDate();
      } else if (subData['gracePeriodStartDate'] is String) {
        graceStart = DateTime.tryParse(subData['gracePeriodStartDate']);
      }
    }
    graceStart ??= now;

    final graceEnd = graceStart.add(Duration(days: settings.gracePeriodDays));
    if (now.isAfter(graceEnd) || explicitStatus == 'suspended') {
      return HuecaSubscriptionInfo(
        state: HuecaSubscriptionState.suspended,
        stampsGiven: stampsGiven,
        maxFreeStamps: maxFreeStamps,
        price: settings.monthlyPrice,
        rejectionReason: rejectionReason,
      );
    }

    final diff = (graceEnd.difference(now).inSeconds / 86400).ceil().clamp(0, settings.gracePeriodDays);
    return HuecaSubscriptionInfo(
      state: HuecaSubscriptionState.gracePeriod,
      stampsGiven: stampsGiven,
      maxFreeStamps: maxFreeStamps,
      daysRemainingInGrace: diff,
      gracePeriodEnd: graceEnd,
      price: settings.monthlyPrice,
      rejectionReason: rejectionReason,
    );
  }

  /// true si la hueca ya no puede entregar sellos (gracia vencida sin pago).
  Future<bool> isHuecaSuspended(String huecaId) async {
    try {
      final snap = await firestore.collection('huecas').doc(huecaId).get();
      if (!snap.exists) return false;
      final settings = await getSettings();
      return evaluateHuecaSubscription(hueca: Hueca.fromFirestore(snap), settings: settings).isLocked;
    } catch (_) {
      return false; // Sin conexión no se bloquea al comensal; las reglas de Firestore validan igual
    }
  }

  /// Sube un comprobante de transferencia y pasa el estado a 'under_review'
  Future<void> submitPaymentReceipt({
    required String huecaId,
    required String receiptImageUrl,
    String? referenceNumber,
    required double amount,
  }) async {
    final docRef = firestore.collection('huecas').doc(huecaId);
    final huecaSnap = await docRef.get();
    final huecaName = huecaSnap.data()?['name']?.toString() ?? 'Hueca';

    await docRef.update({
      'subscription.status': 'under_review',
      'subscription.monthlyPrice': amount,
      'subscription.lastReceipt': {
        'imageUrl': receiptImageUrl,
        'referenceNumber': referenceNumber?.trim() ?? '',
        'amount': amount,
        'uploadedAt': FieldValue.serverTimestamp(),
        'rejectionReason': null,
      },
    });

    // Guardar en historial de transferencias
    await docRef.collection('payment_history').add({
      'imageUrl': receiptImageUrl,
      'referenceNumber': referenceNumber?.trim() ?? '',
      'amount': amount,
      'date': FieldValue.serverTimestamp(),
      'status': 'under_review',
    });

    // Crear notificación para administradores
    await firestore.collection('admin_notifications').add({
      'type': 'subscription_receipt',
      'huecaId': huecaId,
      'huecaName': huecaName,
      'amount': amount,
      'referenceNumber': referenceNumber?.trim() ?? '',
      'imageUrl': receiptImageUrl,
      'date': FieldValue.serverTimestamp(),
      'read': false,
    });
  }

  /// Administrador aprueba el comprobante de transferencia y activa por 30 días
  Future<void> approvePayment({
    required String huecaId,
    required String adminId,
    int days = 30,
  }) async {
    final docRef = firestore.collection('huecas').doc(huecaId);
    final nextCutoff = DateTime.now().add(Duration(days: days));

    await docRef.update({
      'subscription.status': 'active',
      'subscription.lastPaymentDate': FieldValue.serverTimestamp(),
      'subscription.nextCutoffDate': Timestamp.fromDate(nextCutoff),
      'subscription.approvedBy': adminId,
      'subscription.lastReceipt.rejectionReason': null,
      'isActive': true, // Reactiva automáticamente la hueca si estaba suspendida
    });

    // Notificar al dueño de la hueca
    final snap = await docRef.get();
    final ownerId = snap.data()?['ownerId']?.toString();
    final huecaName = snap.data()?['name']?.toString() ?? 'Hueca';

    if (ownerId != null && ownerId.isNotEmpty) {
      await firestore.collection('notifications').add({
        'userId': ownerId,
        'huecaId': huecaId,
        'huecaName': huecaName,
        'category': 'suscripcion',
        'title': '¡Suscripción Aprobada!',
        'message': 'Tu pago para $huecaName fue validado con éxito. Tu hueca está activa hasta el ${nextCutoff.day}/${nextCutoff.month}/${nextCutoff.year}.',
        'status': 'system',
        'type': 'subscription_approved',
        'createdBy': adminId,
        'createdAt': FieldValue.serverTimestamp(),
        'read': false,
      });
    }
  }

  /// Administrador rechaza el comprobante con motivo
  Future<void> rejectPayment({
    required String huecaId,
    required String reason,
  }) async {
    final docRef = firestore.collection('huecas').doc(huecaId);

    await docRef.update({
      'subscription.status': 'grace_period',
      'subscription.lastReceipt.rejectionReason': reason,
    });

    final snap = await docRef.get();
    final ownerId = snap.data()?['ownerId']?.toString();
    final huecaName = snap.data()?['name']?.toString() ?? 'Hueca';

    if (ownerId != null && ownerId.isNotEmpty) {
      await firestore.collection('notifications').add({
        'userId': ownerId,
        'huecaId': huecaId,
        'huecaName': huecaName,
        'category': 'suscripcion',
        'title': 'Comprobante no aprobado',
        'message': 'Hubo una observación con el comprobante de $huecaName: "$reason". Por favor sube un nuevo comprobante.',
        'status': 'system',
        'type': 'subscription_rejected',
        'createdBy': 'admin',
        'createdAt': FieldValue.serverTimestamp(),
        'read': false,
      });
    }
  }

  /// Suspende una hueca si su plazo venció sin pago: no entrega sellos ni envía avisos,
  /// pero sigue visible para los comensales (no se toca isActive)
  Future<void> suspendHueca(String huecaId) async {
    await firestore.collection('huecas').doc(huecaId).update({
      'subscription.status': 'suspended',
    });
  }

  /// Stream de todas las huecas que están con comprobante pendiente de verificación
  Stream<List<Hueca>> streamPendingReceiptHuecas() {
    return firestore
        .collection('huecas')
        .where('subscription.status', isEqualTo: 'under_review')
        .snapshots()
        .map((snap) => snap.docs.map((d) => Hueca.fromFirestore(d)).toList());
  }
}
