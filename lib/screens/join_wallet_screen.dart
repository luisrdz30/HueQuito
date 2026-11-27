import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:google_sign_in/google_sign_in.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:hue_quito/providers/auth_provider.dart' hide currentUserProvider;
import 'package:hue_quito/providers/data_provider.dart';
import 'package:hue_quito/repositories/hueca_repository.dart';
import 'package:hue_quito/services/loyalty_service.dart';
import 'package:hue_quito/theme/theme.dart';
import 'package:hue_quito/widgets/wallet_button.dart';

/// Página a la que llega el cliente al escanear el QR de la hueca: entra con su cuenta y
/// guarda la tarjeta de esa hueca en Google Wallet, sin instalar HueQuito.
class JoinWalletScreen extends ConsumerStatefulWidget {
  final String huecaId;

  const JoinWalletScreen({super.key, required this.huecaId});

  @override
  ConsumerState<JoinWalletScreen> createState() => _JoinWalletScreenState();
}

class _JoinWalletScreenState extends ConsumerState<JoinWalletScreen> {
  bool _signingIn = false;
  String? _error;
  Future<MemberCode>? _code;
  String? _codeFor;

  String get _back => '/unirse?h=${widget.huecaId}';

  Future<void> _google() async {
    setState(() {
      _signingIn = true;
      _error = null;
    });
    try {
      final account = await GoogleSignIn().signIn();
      if (account == null) {
        setState(() => _signingIn = false);
        return;
      }
      final auth = await account.authentication;
      await FirebaseAuth.instance.signInWithCredential(
        GoogleAuthProvider.credential(accessToken: auth.accessToken, idToken: auth.idToken),
      );
      // Crea el perfil si es la primera vez
      await ref.read(userRepositoryProvider).getCurrentUser();
      ref.invalidate(authStateProvider);
      ref.invalidate(currentUserProvider);
    } catch (e) {
      _error = 'No se pudo entrar con Google. Inténtalo de nuevo.';
    }
    if (mounted) setState(() => _signingIn = false);
  }

  static String rewardOf(Hueca h) {
    final r = h.loyaltyCard['rewardText'];
    if (r is Map) return (r['es'] ?? r.values.firstOrNull ?? '').toString();
    return (r ?? h.loyaltyCard['reward'] ?? '').toString();
  }

  @override
  Widget build(BuildContext context) {
    final huecasAsync = ref.watch(huecasProvider);
    final userAsync = ref.watch(currentUserProvider);
    return Scaffold(
      body: SafeArea(
        child: huecasAsync.when(
          loading: () => const Center(child: CircularProgressIndicator(color: AppTheme.primary)),
          error: (_, _) => _message('No se pudo cargar la hueca. Revisa tu conexión.'),
          data: (huecas) {
            final hueca = huecas.where((h) => h.id == widget.huecaId).firstOrNull;
            if (hueca == null || !hueca.isActive || !hueca.isSectorConfirmed) {
              return _message('Esta hueca no está disponible por ahora.');
            }
            return ListView(
              padding: const EdgeInsets.fromLTRB(24, 24, 24, 32),
              children: [
                _header(hueca),
                const SizedBox(height: 24),
                userAsync.when(
                  loading: () => const Center(child: CircularProgressIndicator(color: AppTheme.primary)),
                  error: (_, _) => _signIn(),
                  data: (user) => user == null ? _signIn() : _card(hueca, user.uid),
                ),
                const SizedBox(height: 18),
                TextButton(
                  onPressed: () => context.go('/home'),
                  child: const Text('Conocer más huecas en HueQuito'),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _message(String text) => Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Text(text, textAlign: TextAlign.center, style: const TextStyle(fontSize: 16)),
        ),
      );

  Widget _header(Hueca hueca) {
    final reward = rewardOf(hueca);
    final target = (hueca.loyaltyCard['maxStamps'] ?? hueca.loyaltyCard['targetStamps'] ?? 5) as num;
    return Column(
      children: [
        const Text('Tarjeta de sellos', style: TextStyle(fontSize: 14, color: AppTheme.textMedium)),
        const SizedBox(height: 4),
        Text(
          hueca.name,
          textAlign: TextAlign.center,
          style: const TextStyle(fontSize: 24, fontWeight: FontWeight.bold, color: AppTheme.textDark),
        ),
        const SizedBox(height: 10),
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
          decoration: BoxDecoration(
            color: AppTheme.primary.withValues(alpha: 0.08),
            borderRadius: BorderRadius.circular(14),
          ),
          child: Row(
            children: [
              const Icon(Icons.card_giftcard, color: AppTheme.primary),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  reward.isEmpty
                      ? 'Junta ${target.toInt()} sellos y gana un premio.'
                      : 'Junta ${target.toInt()} sellos y gana: $reward.',
                  style: const TextStyle(fontSize: 15, height: 1.3),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _signIn() {
    final next = Uri.encodeComponent(_back);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Entra con tu cuenta para guardar tu tarjeta en la Billetera de Google. '
          'Así tus sellos quedan guardados aunque cambies de celular.',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 14.5, height: 1.4),
        ),
        const SizedBox(height: 18),
        FilledButton.icon(
          key: const Key('join_google'),
          onPressed: _signingIn ? null : _google,
          style: FilledButton.styleFrom(
            backgroundColor: AppTheme.primary,
            padding: const EdgeInsets.symmetric(vertical: 14),
          ),
          icon: _signingIn
              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
              : const Icon(Icons.login),
          label: const Text('Continuar con Google', style: TextStyle(fontSize: 16)),
        ),
        const SizedBox(height: 8),
        OutlinedButton(
          onPressed: () => context.push('/login?next=$next'),
          child: const Text('Entrar con correo'),
        ),
        TextButton(
          onPressed: () => context.push('/register?next=$next'),
          child: const Text('Crear una cuenta con correo'),
        ),
        if (_error != null)
          Text(_error!, textAlign: TextAlign.center, style: const TextStyle(color: Colors.redAccent)),
      ],
    );
  }

  Widget _card(Hueca hueca, String uid) {
    if (_codeFor != uid) {
      _codeFor = uid;
      _code = LoyaltyService.memberCode(uid);
    }
    return Column(
      children: [
        if (WalletButton.available) ...[
          const Text(
            'Toca el botón para guardar tu tarjeta. Desde ahí la muestras en el local para sumar sellos y canjear tu premio.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 14.5, height: 1.4),
          ),
          const SizedBox(height: 16),
          WalletButton(key: const Key('join_wallet_button'), huecaId: hueca.id),
        ] else
          const Text(
            'En iPhone la Billetera de Google no está disponible. Guarda esta página o descarga HueQuito, '
            'y muestra este código en el local.',
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 14.5, height: 1.4),
          ),
        const SizedBox(height: 22),
        FutureBuilder<MemberCode>(
          future: _code,
          builder: (context, snap) {
            final code = snap.data;
            if (code == null) {
              return snap.hasError
                  ? const Text('No se pudo cargar tu código. Recarga la página.')
                  : const CircularProgressIndicator(color: AppTheme.primary);
            }
            return Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(color: Colors.black12),
              ),
              child: Column(
                children: [
                  const Text('Tu código en el local', style: TextStyle(color: AppTheme.textMedium)),
                  const SizedBox(height: 8),
                  QrImageView(
                    key: const Key('join_member_qr'),
                    data: code.qrValue,
                    size: 170,
                    backgroundColor: Colors.white,
                    eyeStyle: const QrEyeStyle(eyeShape: QrEyeShape.square, color: AppTheme.textDark),
                    dataModuleStyle: const QrDataModuleStyle(dataModuleShape: QrDataModuleShape.square, color: AppTheme.textDark),
                  ),
                  const SizedBox(height: 6),
                  Text(code.display,
                      style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800, letterSpacing: 2, color: AppTheme.textDark)),
                ],
              ),
            );
          },
        ),
      ],
    );
  }
}
