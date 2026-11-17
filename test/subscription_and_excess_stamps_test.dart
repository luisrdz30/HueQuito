import 'package:flutter_test/flutter_test.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:hue_quito/repositories/hueca_repository.dart';
import 'package:hue_quito/repositories/subscription_repository.dart';

void main() {
  group('SubscriptionSettings Unit Tests', () {
    test('Valores por defecto: \$9.99, 50 sellos, 7 días de gracia y sin datos de pago inventados', () {
      const settings = SubscriptionSettings();
      expect(settings.monthlyPrice, equals(9.99));
      expect(settings.freeTierMaxStamps, equals(50));
      expect(settings.gracePeriodDays, equals(7));
      expect(settings.bankName, isEmpty);
      expect(settings.accountNumber, isEmpty);
      expect(settings.identificationNumber, isEmpty);
      expect(settings.notificationEmail, isEmpty);
    });

    test('Los datos de pago van aparte de lo público', () {
      final s = SubscriptionSettings.fromMap(
        {'monthlyPrice': 4.99, 'freeTierMaxStamps': 50, 'gracePeriodDays': 7},
        {'bankName': 'Banco X', 'accountNumber': '123', 'identificationNumber': '1799999999001', 'notificationEmail': 'pagos@x.ec'},
      );
      expect(s.monthlyPrice, 4.99);
      expect(s.accountNumber, '123');
      expect(s.identificationNumber, '1799999999001');
      final pub = s.toPublicMap();
      for (final k in SubscriptionSettings.paymentKeys) {
        expect(pub.containsKey(k), isFalse, reason: k);
      }
      expect(s.toPaymentMap()['notificationEmail'], 'pagos@x.ec');
      // Sin permiso para leer los datos de pago, solo queda lo público
      final soloPublico = SubscriptionSettings.fromMap({'monthlyPrice': 4.99});
      expect(soloPublico.identificationNumber, isEmpty);
    });

    test('Serialization toMap and fromMap works accurately', () {
      final custom = SubscriptionSettings.fromMap({
        'monthlyPrice': 12.50,
        'freeTierMaxStamps': 80,
        'gracePeriodDays': 10,
        'bankName': 'Banco Guayaquil',
        'accountType': 'Cuenta Corriente',
        'accountNumber': '99887766',
        'accountHolder': 'Fundación HueQuito',
        'identificationNumber': '1799999999001',
        'notificationEmail': 'admin@huequito.ec',
      });

      expect(custom.monthlyPrice, equals(12.50));
      expect(custom.freeTierMaxStamps, equals(80));
      expect(custom.gracePeriodDays, equals(10));
      expect(custom.bankName, equals('Banco Guayaquil'));

      final map = custom.toMap();
      expect(map['monthlyPrice'], equals(12.50));
      expect(map['freeTierMaxStamps'], equals(80));
      expect(map['gracePeriodDays'], equals(10));
      expect(map['accountNumber'], equals('99887766'));
    });
  });

  group('Subscription Lifecycle State Machine Tests', () {
    final subRepo = SubscriptionRepository();
    const settings = SubscriptionSettings(
      freeTierMaxStamps: 50,
      gracePeriodDays: 7,
      monthlyPrice: 9.99,
    );

    Hueca createHuecaWithMetrics({
      required int stampsGiven,
      Map<String, dynamic> subscription = const {},
      bool isActive = true,
    }) {
      return Hueca(
        id: 'hueca_test',
        name: 'Hueca de Prueba',
        description: {'es': 'Desc'},
        address: 'Quito',
        sector: 'Centro Histórico',
        location: const GeoPoint(0, 0),
        phone: '0999999999',
        schedule: {},
        mainDish: {},
        loyaltyCard: {'maxStamps': 10},
        secretSticker: {},
        menuItems: [],
        tags: [],
        priceLevel: r'$',
        rating: 5.0,
        reviewCount: 1,
        images: [],
        ownerId: 'owner_1',
        isActive: isActive,
        metrics: {'stampsGiven': stampsGiven},
        subscription: subscription,
      );
    }

    test('Hueca with < 50 stamps is in freeTier state', () {
      final hueca = createHuecaWithMetrics(stampsGiven: 35);
      final info = subRepo.evaluateHuecaSubscription(hueca: hueca, settings: settings);

      expect(info.state, equals(HuecaSubscriptionState.freeTier));
      expect(info.isFreeTier, isTrue);
      expect(info.needsPayment, isFalse);
      expect(info.isLocked, isFalse);
      expect(info.stampsGiven, equals(35));
      expect(info.maxFreeStamps, equals(50));
    });

    test('Hueca reaching 50 stamps enters gracePeriod with days countdown', () {
      final hueca = createHuecaWithMetrics(
        stampsGiven: 52,
        subscription: {
          'gracePeriodStartDate': DateTime.now().toIso8601String(),
        },
      );
      final info = subRepo.evaluateHuecaSubscription(hueca: hueca, settings: settings);

      expect(info.state, equals(HuecaSubscriptionState.gracePeriod));
      expect(info.needsPayment, isTrue);
      expect(info.isLocked, isFalse);
      expect(info.daysRemainingInGrace, greaterThan(0));
      expect(info.daysRemainingInGrace, lessThanOrEqualTo(7));
    });

    test('Hueca with expired grace period is suspended', () {
      final expiredStart = DateTime.now().subtract(const Duration(days: 8));
      final hueca = createHuecaWithMetrics(
        stampsGiven: 60,
        subscription: {
          'gracePeriodStartDate': expiredStart.toIso8601String(),
        },
      );
      final info = subRepo.evaluateHuecaSubscription(hueca: hueca, settings: settings);

      expect(info.state, equals(HuecaSubscriptionState.suspended));
      expect(info.isLocked, isTrue);
      expect(info.needsPayment, isTrue);
    });

    test('Hueca with uploaded receipt is underReview and not locked', () {
      final hueca = createHuecaWithMetrics(
        stampsGiven: 55,
        subscription: {
          'status': 'under_review',
          'lastReceipt': {
            'imageUrl': 'https://storage/receipt.jpg',
            'referenceNumber': 'TRF-123456',
            'amount': 9.99,
          },
        },
      );
      final info = subRepo.evaluateHuecaSubscription(hueca: hueca, settings: settings);

      expect(info.state, equals(HuecaSubscriptionState.underReview));
      expect(info.isUnderReview, isTrue);
      expect(info.isLocked, isFalse);
      expect(info.referenceNumber, equals('TRF-123456'));
    });

    test('Approved subscription is active with valid cutoff date', () {
      final nextCutoff = DateTime.now().add(const Duration(days: 25));
      final hueca = createHuecaWithMetrics(
        stampsGiven: 120,
        subscription: {
          'status': 'active',
          'nextCutoffDate': nextCutoff.toIso8601String(),
        },
      );
      final info = subRepo.evaluateHuecaSubscription(hueca: hueca, settings: settings);

      expect(info.state, equals(HuecaSubscriptionState.active));
      expect(info.isActive, isTrue);
      expect(info.isLocked, isFalse);
      expect(info.nextCutoffDate, isNotNull);
    });
  });
}
