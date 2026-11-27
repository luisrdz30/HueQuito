import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:hue_quito/providers/data_provider.dart';
import 'package:hue_quito/providers/settings_provider.dart';
import 'package:hue_quito/repositories/hueca_repository.dart';
import 'package:hue_quito/repositories/user_repository.dart';
import 'package:hue_quito/services/loyalty_service.dart';
import 'package:hue_quito/theme/theme.dart';

/// Sellos por hueca del usuario, en vivo: cuando la hueca escanea su QR, la lista se actualiza sola.
final memberStampsProvider = StreamProvider.autoDispose.family<Map<String, int>, String>((ref, uid) {
  return FirebaseFirestore.instance.collection('users').doc(uid).snapshots().map((doc) {
    final raw = doc.data()?['gamification']?['huecaStamps'];
    if (raw is! Map) return const <String, int>{};
    return {for (final e in raw.entries) e.key.toString(): (e.value as num?)?.toInt() ?? 0};
  });
});

/// Historial de sellos del comensal. Se vuelve a pedir cuando cambian sus sellos.
final stampLogProvider = FutureProvider.autoDispose.family<List<StampLogEntry>, String>((ref, uid) async {
  ref.watch(memberStampsProvider(uid).select((s) => s.value));
  return LoyaltyService.stampHistory();
});

/// Fechas del historial: "Hoy, 14:05", "Ayer, 09:10" o "3 nov, 13:30".
class MemberQrViewDates {
  MemberQrViewDates._();

  static const _monthsEs = ['ene', 'feb', 'mar', 'abr', 'may', 'jun', 'jul', 'ago', 'sep', 'oct', 'nov', 'dic'];
  static const _monthsEn = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

  static String format(DateTime? date, bool isEn, {DateTime? now}) {
    if (date == null) return '';
    final today = now ?? DateTime.now();
    final time = '${date.hour.toString().padLeft(2, '0')}:${date.minute.toString().padLeft(2, '0')}';
    final day = DateTime(date.year, date.month, date.day);
    final diff = DateTime(today.year, today.month, today.day).difference(day).inDays;
    if (diff == 0) return isEn ? 'Today, $time' : 'Hoy, $time';
    if (diff == 1) return isEn ? 'Yesterday, $time' : 'Ayer, $time';
    final month = (isEn ? _monthsEn : _monthsEs)[date.month - 1];
    final year = date.year == today.year ? '' : ' ${date.year}';
    return isEn ? '$month ${date.day}$year, $time' : '${date.day} $month$year, $time';
  }
}

/// "Mi QR": el código del comensal que la hueca escanea para darle sellos. Es el mismo
/// QR que lleva cada una de sus tarjetas de Google Wallet (una por hueca).
class MemberQrView extends ConsumerStatefulWidget {
  /// Cambia a la cámara para escanear el QR de la hueca.
  final VoidCallback onScanInstead;

  const MemberQrView({super.key, required this.onScanInstead});

  @override
  ConsumerState<MemberQrView> createState() => _MemberQrViewState();
}

class _MemberQrViewState extends ConsumerState<MemberQrView> {
  MemberCode? _code;
  String? _loadedFor;
  bool _loading = false;
  bool _failed = false;
  Future<void> _load(String uid) async {
    _loadedFor = uid;
    setState(() {
      _loading = true;
      _failed = false;
    });
    final cached = await LoyaltyService.cachedMemberCode(uid);
    if (mounted && cached != null) setState(() => _code = cached);
    try {
      final fresh = await LoyaltyService.memberCode(uid);
      if (mounted) setState(() => _code = fresh);
    } catch (_) {
      if (mounted && _code == null) setState(() => _failed = true);
    }
    if (mounted) setState(() => _loading = false);
  }

  @override
  Widget build(BuildContext context) {
    final isEn = ref.watch(settingsProvider).language == 'en';
    final userAsync = ref.watch(currentUserProvider);
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return userAsync.when(
      loading: () => const Center(child: CircularProgressIndicator(color: AppTheme.primary)),
      error: (_, _) => _guest(isEn, isDark),
      data: (user) {
        if (user == null) return _guest(isEn, isDark);
        if (_loadedFor != user.uid && !_loading) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted && _loadedFor != user.uid) _load(user.uid);
          });
        }
        return _content(user, isEn, isDark);
      },
    );
  }

  Widget _guest(bool isEn, bool isDark) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(Icons.qr_code_2, size: 72, color: AppTheme.primary),
            const SizedBox(height: 16),
            Text(
              isEn ? 'Your own QR code' : 'Tu propio código QR',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold, color: isDark ? Colors.white : AppTheme.textDark),
            ),
            const SizedBox(height: 8),
            Text(
              isEn
                  ? 'Create your account to get a QR that any hueca can scan to give you stamps.'
                  : 'Crea tu cuenta para tener un QR que cualquier hueca pueda escanear para darte sellos.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 14, height: 1.4, color: isDark ? Colors.white70 : AppTheme.textMedium),
            ),
            const SizedBox(height: 24),
            ElevatedButton(
              onPressed: () => context.push('/login'),
              child: Text(isEn ? 'Log in or sign up' : 'Inicia sesión o regístrate'),
            ),
            const SizedBox(height: 8),
            TextButton.icon(
              onPressed: widget.onScanInstead,
              icon: const Icon(Icons.qr_code_scanner),
              label: Text(isEn ? 'Scan the hueca QR instead' : 'Mientras tanto, escanea el QR de la hueca'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _content(UserModel user, bool isEn, bool isDark) {
    final huecas = ref.watch(huecasProvider).value ?? const <Hueca>[];
    // Aviso en pantalla cuando la hueca le da sellos mientras muestra su QR
    ref.listen<AsyncValue<Map<String, int>>>(memberStampsProvider(user.uid), (prev, next) {
      final before = prev?.value;
      final after = next.value;
      if (before == null || after == null) return;
      for (final entry in after.entries) {
        final added = entry.value - (before[entry.key] ?? 0);
        if (added == 0) continue;
        final name = huecas.where((h) => h.id == entry.key).firstOrNull?.name ?? 'la hueca';
        if (added < 0) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(isEn ? 'You redeemed your reward at $name!' : '¡Canjeaste tu premio en $name!'),
            backgroundColor: AppTheme.accentGreen,
          ));
          continue;
        }
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(isEn
              ? 'You got $added ${added == 1 ? 'stamp' : 'stamps'} at $name!'
              : '¡Recibiste $added ${added == 1 ? 'sello' : 'sellos'} en $name!'),
          backgroundColor: AppTheme.accentGreen,
        ));
      }
    });
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
      children: [
        Container(
          padding: const EdgeInsets.all(24),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(28),
            boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.12), blurRadius: 24, offset: const Offset(0, 10))],
          ),
          child: Column(
            children: [
              SizedBox(
                width: 230,
                height: 230,
                child: _code != null
                    ? QrImageView(
                        key: const Key('member_qr'),
                        data: _code!.qrValue,
                        version: QrVersions.auto,
                        size: 230,
                        backgroundColor: Colors.white,
                        eyeStyle: const QrEyeStyle(eyeShape: QrEyeShape.square, color: AppTheme.textDark),
                        dataModuleStyle: const QrDataModuleStyle(dataModuleShape: QrDataModuleShape.square, color: AppTheme.textDark),
                      )
                    : Center(
                        child: _failed
                            ? TextButton.icon(
                                onPressed: () => _load(user.uid),
                                icon: const Icon(Icons.refresh),
                                label: Text(isEn ? 'Retry' : 'Reintentar'),
                              )
                            : const CircularProgressIndicator(color: AppTheme.primary),
                      ),
              ),
              const SizedBox(height: 14),
              Text(
                _code?.display ?? '·····-·····',
                style: const TextStyle(
                  fontSize: 22,
                  fontWeight: FontWeight.w800,
                  letterSpacing: 2,
                  color: AppTheme.textDark,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                user.name.trim().isEmpty ? '' : user.name.trim(),
                style: const TextStyle(fontSize: 14, color: AppTheme.textMedium),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        Text(
          isEn
              ? 'Show this code at the hueca and they will give you your stamps. It is the same QR as your Google Wallet cards.'
              : 'Muéstrale este código a la hueca para que te dé tus sellos. Es el mismo QR de tus tarjetas de Google Wallet.',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 13.5, height: 1.4, color: isDark ? Colors.white70 : AppTheme.textMedium),
        ),
        const SizedBox(height: 28),
        Text(
          isEn ? 'History' : 'Historial',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: isDark ? Colors.white : AppTheme.textDark),
        ),
        const SizedBox(height: 8),
        ..._history(user.uid, huecas, isEn, isDark),
      ],
    );
  }

  List<Widget> _history(String uid, List<Hueca> huecas, bool isEn, bool isDark) {
    final async = ref.watch(stampLogProvider(uid));
    final items = async.value;
    final muted = TextStyle(fontSize: 13.5, height: 1.4, color: isDark ? Colors.white70 : AppTheme.textMedium);
    if (items == null) {
      if (async.hasError) {
        return [
          Text(isEn ? 'Could not load your history.' : 'No se pudo cargar tu historial.', style: muted),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: () => ref.invalidate(stampLogProvider(uid)),
              icon: const Icon(Icons.refresh),
              label: Text(isEn ? 'Retry' : 'Reintentar'),
            ),
          ),
        ];
      }
      return const [Padding(padding: EdgeInsets.all(16), child: Center(child: CircularProgressIndicator(color: AppTheme.primary)))];
    }
    if (items.isEmpty) {
      return [
        Text(
          isEn
              ? 'Every stamp you get will show up here. Tap one to see that hueca in your album.'
              : 'Aquí verás cada sello que recibas. Toca uno para ver esa hueca en tu álbum.',
          style: muted,
        ),
      ];
    }
    return [for (final entry in items) _historyTile(entry, huecas, isEn, isDark)];
  }

  Widget _historyTile(StampLogEntry entry, List<Hueca> huecas, bool isEn, bool isDark) {
    final hueca = huecas.where((h) => h.id == entry.huecaId).firstOrNull;
    final name = hueca?.name ?? (entry.huecaName.isNotEmpty ? entry.huecaName : 'Hueca');
    final details = [
      if (entry.isRedemption)
        isEn
            ? 'Reward redeemed${entry.reward.isEmpty ? '' : ': ${entry.reward}'}'
            : 'Premio canjeado${entry.reward.isEmpty ? '' : ': ${entry.reward}'}',
      MemberQrViewDates.format(entry.date, isEn),
      if (entry.branchName.isNotEmpty && entry.branchName != 'Matriz Principal') entry.branchName,
    ].where((t) => t.isNotEmpty).join(' · ');
    return Card(
      margin: const EdgeInsets.only(bottom: 8),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: ListTile(
        key: Key('history_${entry.huecaId}'),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        leading: entry.isRedemption
            ? CircleAvatar(
                backgroundColor: AppTheme.accentGreen.withValues(alpha: 0.15),
                child: const Icon(Icons.card_giftcard, color: AppTheme.accentGreen),
              )
            : CircleAvatar(
                backgroundColor: AppTheme.primary.withValues(alpha: 0.12),
                child: Text('+${entry.stamps}', style: const TextStyle(color: AppTheme.primary, fontWeight: FontWeight.bold)),
              ),
        title: Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
        subtitle: Text(
          details.isEmpty
              ? (isEn ? '${entry.stamps} ${entry.stamps == 1 ? 'stamp' : 'stamps'}' : '${entry.stamps} ${entry.stamps == 1 ? 'sello' : 'sellos'}')
              : details,
          style: TextStyle(fontSize: 12.5, color: isDark ? Colors.white70 : AppTheme.textMedium),
        ),
        trailing: const Icon(Icons.chevron_right),
        // Lleva al álbum con la tarjeta de esa hueca abierta
        onTap: entry.huecaId.isEmpty
            ? null
            : () => context.go('/album?hueca=${Uri.encodeComponent(entry.huecaId)}&t=${DateTime.now().millisecondsSinceEpoch}'),
      ),
    );
  }
}
