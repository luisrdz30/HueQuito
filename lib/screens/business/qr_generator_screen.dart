import 'dart:async';
import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:go_router/go_router.dart';
import 'package:hue_quito/theme/theme.dart';
import 'package:hue_quito/widgets/brand_logo.dart';
import 'package:hue_quito/providers/data_provider.dart';
import 'package:hue_quito/repositories/subscription_repository.dart';
import 'package:uuid/uuid.dart';

class BusinessQrScreen extends ConsumerStatefulWidget {
  const BusinessQrScreen({super.key});

  @override
  ConsumerState<BusinessQrScreen> createState() => _BusinessQrScreenState();
}

class _BusinessQrScreenState extends ConsumerState<BusinessQrScreen> {
  int _stampCount = 1;
  late Timer _timer;
  String _qrToken = const Uuid().v4();
  StreamSubscription<DocumentSnapshot>? _tokenSubscription;
  String? _registeredToken;

  @override
  void initState() {
    super.initState();
    _listenToToken(_qrToken);

    // Refrescar automáticamente cada 60 seg si no ha sido escaneado aún
    _timer = Timer.periodic(const Duration(seconds: 60), (timer) {
      if (mounted) {
        _generateNewToken();
      }
    });
  }

  void _listenToToken(String token) {
    _tokenSubscription?.cancel();
    try {
      _tokenSubscription = FirebaseFirestore.instance
          .collection('redeemed_qr_tokens')
          .doc(token)
          .snapshots()
          .listen((snapshot) {
            if (snapshot.exists && mounted) {
              final data = snapshot.data();
              final stamps = data?['points'] ?? _stampCount;
              ScaffoldMessenger.of(context).hideCurrentSnackBar();
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Row(
                    children: [
                      const Icon(Icons.check_circle, color: Colors.white),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          '¡Sello ($stamps) escaneado exitosamente! 🎉 Generando nuevo código...',
                          style: const TextStyle(fontWeight: FontWeight.bold),
                        ),
                      ),
                    ],
                  ),
                  backgroundColor: Colors.green,
                  duration: const Duration(seconds: 3),
                ),
              );
              // Rotar de inmediato a un nuevo token para el siguiente comensal
              _generateNewToken();
            }
          });
    } catch (_) {}
  }

  void _generateNewToken() {
    final newToken = const Uuid().v4();
    if (mounted) {
      setState(() {
        _qrToken = newToken;
      });
      _listenToToken(newToken);
    }
  }

  /// Registra el QR emitido (issued_qr_tokens): las reglas solo dejan canjear códigos
  /// que el negocio generó, con los sellos que el negocio eligió.
  Future<void> _registerIssuedToken(String huecaId, String branchId) async {
    if (_registeredToken == _qrToken) return;
    final token = _qrToken;
    _registeredToken = token;
    try {
      await FirebaseFirestore.instance.collection('issued_qr_tokens').doc(token).set({
        'huecaId': huecaId,
        'branchId': branchId,
        'points': _stampCount,
        'createdBy': FirebaseAuth.instance.currentUser?.uid ?? '',
        'createdAt': FieldValue.serverTimestamp(),
      });
    } catch (_) {
      if (_registeredToken == token) _registeredToken = null;
    }
  }

  @override
  void dispose() {
    _timer.cancel();
    _tokenSubscription?.cancel();
    super.dispose();
  }

  void _increment() {
    if (_stampCount < 10) {
      setState(() => _stampCount++);
      _generateNewToken();
    }
  }

  void _decrement() {
    if (_stampCount > 1) {
      setState(() => _stampCount--);
      _generateNewToken();
    }
  }

  /// Botón secundario del encabezado de Mi QR.
  Widget _headerAction({required Key key, required IconData icon, required String label, required VoidCallback onTap}) {
    return SizedBox(
      height: 46,
      child: OutlinedButton.icon(
        key: key,
        onPressed: onTap,
        icon: Icon(icon, size: 19),
        label: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis,
            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13)),
        style: OutlinedButton.styleFrom(
          foregroundColor: Colors.white,
          side: const BorderSide(color: Colors.white70),
          padding: const EdgeInsets.symmetric(horizontal: 8),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        ),
      ),
    );
  }

  /// Nombre del cliente en el historial (los registros viejos no lo guardaban).
  static String _historyCustomer(Map<String, dynamic> data, bool isGuest) {
    final name = data['customerName']?.toString().trim() ?? '';
    if (name.isNotEmpty) return name;
    return isGuest ? 'Cliente sin cuenta' : 'Cliente registrado';
  }

  /// Sucursal y cómo se entregaron los sellos.
  static String _historyDetails(Map<String, dynamic> data) {
    final branch = data['branchName']?.toString() ?? 'Matriz Principal';
    final how = switch (data['via']) {
      'qr_cliente' => 'Escaneaste su QR',
      'qr_hueca' => 'Escaneó tu QR',
      _ => '',
    };
    return how.isEmpty ? branch : '$branch · $how';
  }

  /// Sellos entregados hoy (subcolección stamp_history). El encargado solo ve los de su sucursal.
  void _showHistoryModal(BuildContext context) {
    final hueca = ref.read(myHuecaProvider).value;
    if (hueca == null) return;
    final isOwner = ref.read(isOwnerProvider).value ?? true;
    final managedBranch = ref.read(currentManagedBranchProvider).value;
    final branchFilter = (!isOwner && managedBranch != null) ? managedBranch.id : null;

    final now = DateTime.now();
    final startOfDay = DateTime(now.year, now.month, now.day);
    final historyFuture = FirebaseFirestore.instance
        .collection('huecas')
        .doc(hueca.id)
        .collection('stamp_history')
        .where('date', isGreaterThanOrEqualTo: Timestamp.fromDate(startOfDay))
        .orderBy('date', descending: true)
        .get();

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
      builder: (context) {
        return SizedBox(
          height: MediaQuery.of(context).size.height * 0.6,
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: FutureBuilder<QuerySnapshot<Map<String, dynamic>>>(
              future: historyFuture,
              builder: (context, snapshot) {
                Widget body;
                int total = 0;
                if (snapshot.connectionState == ConnectionState.waiting) {
                  body = const Center(child: CircularProgressIndicator());
                } else if (snapshot.hasError) {
                  body = const Center(
                    child: Text('No se pudo cargar el historial.', style: TextStyle(color: Colors.grey)),
                  );
                } else {
                  final docs = snapshot.data!.docs
                      .where((d) => branchFilter == null || (d.data()['branchId'] ?? 'matriz') == branchFilter)
                      .toList();
                  total = docs.fold<int>(0, (acc, d) => acc + ((d.data()['stamps'] as num?)?.toInt() ?? 0));
                  body = docs.isEmpty
                      ? const Center(
                          child: Text('Todavía no has entregado sellos hoy.', style: TextStyle(color: Colors.grey)),
                        )
                      : ListView.separated(
                          itemCount: docs.length,
                          separatorBuilder: (_, _) => const Divider(height: 1),
                          itemBuilder: (context, i) {
                            final data = docs[i].data();
                            final stamps = (data['stamps'] as num?)?.toInt() ?? 0;
                            final date = data['date'] is Timestamp ? (data['date'] as Timestamp).toDate() : null;
                            final time = date != null
                                ? '${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}'
                                : '--:--';
                            final isGuest = (data['userId'] ?? '').toString().startsWith('guest');
                            return ListTile(
                              contentPadding: EdgeInsets.zero,
                              leading: CircleAvatar(
                                backgroundColor: AppTheme.primary.withValues(alpha: 0.12),
                                child: Text('+$stamps',
                                    style: const TextStyle(color: AppTheme.primary, fontWeight: FontWeight.bold)),
                              ),
                              title: Text(_historyCustomer(data, isGuest)),
                              subtitle: Text(_historyDetails(data)),
                              trailing: Text(time, style: const TextStyle(fontWeight: FontWeight.w600)),
                            );
                          },
                        );
                }
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Text('Historial de Sellos (Hoy)', style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold)),
                    const SizedBox(height: 4),
                    Text('$total sellos entregados', style: const TextStyle(color: Colors.grey)),
                    const SizedBox(height: 16),
                    Expanded(child: body),
                  ],
                );
              },
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final huecaAsync = ref.watch(myHuecaProvider);

    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: AppBar(
        centerTitle: false,
        titleSpacing: 16,
        title: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            HueQuitoLogo.symbol(height: 28),
            SizedBox(width: 10),
            Text(
              'Mi QR',
              style: TextStyle(
                color: Colors.white,
                fontWeight: FontWeight.bold,
                fontSize: 20,
              ),
            ),
          ],
        ),
        backgroundColor: AppTheme.primary,
        elevation: 0,
        actions: [
          IconButton(
            icon: const Icon(Icons.refresh, color: Colors.white),
            tooltip: 'Generar Nuevo QR',
            onPressed: () {
              _generateNewToken();
              ScaffoldMessenger.of(context).showSnackBar(
                const SnackBar(
                  content: Text('✨ Nuevo código QR de un solo uso generado.'),
                  backgroundColor: AppTheme.primary,
                  duration: Duration(seconds: 2),
                ),
              );
            },
          ),
          IconButton(
            icon: const Icon(Icons.history, color: Colors.white),
            tooltip: 'Historial de Sellos',
            onPressed: () {
              _showHistoryModal(context);
            },
          ),
        ],
      ),
      body: huecaAsync.when(
        data: (hueca) {
          if (hueca == null) {
            return const Center(child: Text('Hueca no encontrada'));
          }

          // Suscripción vencida sin pago: no se generan QR de sellos
          final subSettings = ref.watch(subscriptionSettingsProvider).value ?? const SubscriptionSettings();
          final subInfo = ref.watch(subscriptionRepositoryProvider).evaluateHuecaSubscription(hueca: hueca, settings: subSettings);
          if (subInfo.isLocked) {
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Icon(Icons.lock_outline, size: 64, color: Colors.red.shade400),
                    const SizedBox(height: 16),
                    Text(
                      'Entrega de sellos pausada',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: isDark ? Colors.white : AppTheme.textDark,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'El periodo de gracia terminó. Sube tu comprobante de pago desde el Panel para volver a entregar sellos.',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 13, color: isDark ? Colors.white70 : AppTheme.textMedium),
                    ),
                    const SizedBox(height: 24),
                    // Los premios que los clientes ya ganaron se siguen entregando
                    _buildRedeemButton(),
                  ],
                ),
              ),
            );
          }

          final managedBranch = ref.watch(currentManagedBranchProvider).value;
          final isOwner = ref.watch(isOwnerProvider).value ?? true;
          final branchId = (!isOwner && managedBranch != null) ? managedBranch.id : 'matriz';
          final branchName = (!isOwner && managedBranch != null) ? managedBranch.name : 'Matriz Principal';

          _registerIssuedToken(hueca.id, branchId);

          final qrData = jsonEncode({
            'type': 'points',
            'business_id': hueca.id,
            'branch_id': branchId,
            'branch_name': branchName,
            'points': _stampCount,
            'timestamp': DateTime.now().millisecondsSinceEpoch,
            'token': _qrToken,
          });

          return SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.center,
              children: [
                // Top Gradient Section
                Container(
                  width: double.infinity,
                  padding: const EdgeInsets.fromLTRB(24, 24, 24, 80),
                  decoration: BoxDecoration(
                    gradient: LinearGradient(
                      colors: [AppTheme.primary, AppTheme.primary.withValues(alpha: 0.8)],
                      begin: Alignment.topCenter,
                      end: Alignment.bottomCenter,
                    ),
                    borderRadius: const BorderRadius.only(
                      bottomLeft: Radius.circular(32),
                      bottomRight: Radius.circular(32),
                    ),
                  ),
                  child: Column(
                    children: [
                      Container(
                        margin: const EdgeInsets.only(bottom: 10),
                        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 5),
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.2),
                          borderRadius: BorderRadius.circular(20),
                          border: Border.all(color: Colors.white30),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.storefront, color: Colors.white, size: 16),
                            const SizedBox(width: 6),
                            Text(
                              branchName,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 13,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                          ],
                        ),
                      ),
                      // Lo principal: la hueca escanea el QR del cliente (app o Google Wallet)
                      SizedBox(
                        width: double.infinity,
                        height: 54,
                        child: ElevatedButton.icon(
                          key: const Key('scan_customer_button'),
                          onPressed: () => context.push('/business/stamp-customer', extra: _stampCount),
                          icon: const Icon(Icons.qr_code_scanner, size: 24),
                          label: const Text('Dar sellos: escanear QR del cliente',
                              style: TextStyle(fontWeight: FontWeight.bold, fontSize: 15.5)),
                          style: ElevatedButton.styleFrom(
                            backgroundColor: Colors.white,
                            foregroundColor: AppTheme.primary,
                            elevation: 0,
                            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
                          ),
                        ),
                      ),
                      const SizedBox(height: 10),
                      Row(
                        children: [
                          Expanded(
                            child: _headerAction(
                              key: const Key('redeem_reward_button'),
                              icon: Icons.card_giftcard,
                              label: 'Canjear premio',
                              onTap: () => context.push('/business/reward-customer'),
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: _headerAction(
                              key: const Key('wallet_join_button'),
                              icon: Icons.wallet,
                              label: 'QR de Wallet',
                              onTap: () => context.push('/business/wallet-join'),
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      const Text(
                        'O muestra este QR para que el cliente lo escanee. Es de un solo uso y se renueva solo.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 13.5,
                          color: Colors.white70,
                          height: 1.3,
                        ),
                      ),
                    ],
                  ),
                ),
                
                // Shifted up QR Card
                Transform.translate(
                  offset: const Offset(0, -50),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: Container(
                      padding: const EdgeInsets.all(28),
                      decoration: BoxDecoration(
                        color: Colors.white,
                        borderRadius: BorderRadius.circular(32),
                        boxShadow: [
                          BoxShadow(
                            color: Colors.black.withValues(alpha: 0.15),
                            blurRadius: 30,
                            offset: const Offset(0, 15),
                          )
                        ],
                      ),
                      child: Column(
                        children: [
                          QrImageView(
                            data: qrData,
                            version: QrVersions.auto,
                            size: 240.0,
                            backgroundColor: Colors.white,
                            eyeStyle: const QrEyeStyle(eyeShape: QrEyeShape.square, color: Colors.black87),
                            dataModuleStyle: const QrDataModuleStyle(dataModuleShape: QrDataModuleShape.square, color: Colors.black87),
                          ),
                          const SizedBox(height: 16),
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 5),
                            decoration: BoxDecoration(
                              color: Colors.green.withValues(alpha: 0.12),
                              borderRadius: BorderRadius.circular(20),
                              border: Border.all(color: Colors.green.withValues(alpha: 0.35)),
                            ),
                            child: const Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(Icons.lock_clock, color: Colors.green, size: 15),
                                SizedBox(width: 6),
                                Text(
                                  '1 Solo Uso • Se renueva al escanear',
                                  style: TextStyle(
                                    color: Colors.green,
                                    fontSize: 11.5,
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          const SizedBox(height: 16),
                          Container(
                            padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 16),
                            decoration: BoxDecoration(
                              color: AppTheme.primary.withValues(alpha: 0.1),
                              borderRadius: BorderRadius.circular(20),
                            ),
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                const Icon(Icons.storefront, color: AppTheme.primary, size: 20),
                                const SizedBox(width: 8),
                                Flexible(
                                  child: Text(
                                    hueca.name,
                                    style: const TextStyle(
                                      fontSize: 16,
                                      fontWeight: FontWeight.bold,
                                      color: AppTheme.primary,
                                    ),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
                
                // Controls
                Transform.translate(
                  offset: const Offset(0, -20),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: Column(
                      children: [
                        Text(
                          '¿Cuántos sellos entregarás?',
                          style: TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.bold,
                            color: isDark ? Colors.white : AppTheme.textDark,
                          ),
                        ),
                        const SizedBox(height: 24),
                        Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            _buildControlButton(Icons.remove, _decrement, isDark),
                            const SizedBox(width: 32),
                            Container(
                              width: 90,
                              height: 90,
                              decoration: BoxDecoration(
                                color: isDark ? Colors.grey[850] : Colors.white,
                                shape: BoxShape.circle,
                                boxShadow: [
                                  BoxShadow(
                                    color: Colors.black.withValues(alpha: 0.05),
                                    blurRadius: 10,
                                    offset: const Offset(0, 5),
                                  )
                                ],
                                border: Border.all(color: AppTheme.primary.withValues(alpha: 0.2), width: 2),
                              ),
                              child: Center(
                                child: Text(
                                  '$_stampCount',
                                  style: const TextStyle(
                                    fontSize: 40,
                                    fontWeight: FontWeight.bold,
                                    color: AppTheme.primary,
                                  ),
                                ),
                              ),
                            ),
                            const SizedBox(width: 32),
                            _buildControlButton(Icons.add, _increment, isDark),
                          ],
                        ),
                        const SizedBox(height: 28),
                        _buildRedeemButton(),
                        const SizedBox(height: 24),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          );
        },
        loading: () => const Center(child: CircularProgressIndicator(color: AppTheme.primary)),
        error: (err, stack) => Center(child: Text('Error: $err', style: const TextStyle(color: Colors.red))),
      ),
    );
  }

  /// Escanea el QR de premio del comensal
  Widget _buildRedeemButton() {
    return SizedBox(
      width: double.infinity,
      height: 50,
      child: OutlinedButton.icon(
        onPressed: () => context.push('/business/redeem'),
        icon: const Icon(Icons.card_giftcard),
        label: const Text('Canjear premio de un cliente', style: TextStyle(fontWeight: FontWeight.bold)),
        style: OutlinedButton.styleFrom(
          foregroundColor: AppTheme.primary,
          side: const BorderSide(color: AppTheme.primary, width: 1.4),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        ),
      ),
    );
  }

  Widget _buildControlButton(IconData icon, VoidCallback onPressed, bool isDark) {
    return Material(
      color: isDark ? Colors.grey[800] : Colors.grey[100],
      shape: const CircleBorder(),
      child: InkWell(
        onTap: onPressed,
        customBorder: const CircleBorder(),
        child: SizedBox(
          width: 56,
          height: 56,
          child: Icon(icon, color: AppTheme.primary, size: 28),
        ),
      ),
    );
  }
}
