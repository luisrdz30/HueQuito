import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:hue_quito/models/data_consent.dart';
import 'package:hue_quito/providers/auth_provider.dart' hide currentUserProvider;
import 'package:hue_quito/providers/data_provider.dart';
import 'package:hue_quito/providers/settings_provider.dart';
import 'package:hue_quito/repositories/user_repository.dart';
import 'package:hue_quito/theme/theme.dart';

/// Pide la autorización de datos (LOPDP, arts. 8 y 12) a cualquier cuenta que aún no la dio:
/// las nuevas con correo o con Google, y las que existían antes de esta pantalla. Los
/// invitados no tienen cuenta y no la ven. Hasta aceptar, la app no muestra nada más.
class PrivacyConsentGate extends ConsumerWidget {
  final Widget child;

  const PrivacyConsentGate({super.key, required this.child});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final authUser = ref.watch(authStateProvider).value;
    if (authUser == null || authUser.isAnonymous) return child;
    final user = ref.watch(currentUserProvider).value;
    // Mientras carga el perfil, o si no hay perfil, se deja pasar: no se bloquea por un error de red
    if (user == null || user.uid != authUser.uid || user.hasPrivacyConsent) return child;
    return Stack(
      children: [
        child,
        Positioned.fill(child: PrivacyConsentScreen(user: user)),
      ],
    );
  }
}

class PrivacyConsentScreen extends ConsumerStatefulWidget {
  final UserModel user;

  const PrivacyConsentScreen({super.key, required this.user});

  @override
  ConsumerState<PrivacyConsentScreen> createState() => _PrivacyConsentScreenState();
}

class _PrivacyConsentScreenState extends ConsumerState<PrivacyConsentScreen> {
  bool _checked = false;
  bool _saving = false;
  String? _error;

  bool get _isEn => ref.read(settingsProvider).language == 'en';

  Future<void> _accept() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await ref.read(userRepositoryProvider).acceptPrivacyConsent(widget.user.uid, isEn: _isEn);
      ref.invalidate(currentUserProvider);
    } catch (_) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = _isEn
              ? 'We could not save your answer. Check your connection and try again.'
              : 'No se pudo guardar tu respuesta. Revisa tu conexión e inténtalo de nuevo.';
        });
      }
    }
  }

  Future<void> _decline() async {
    setState(() => _saving = true);
    await ref.read(authRepositoryProvider).signOut();
    if (FirebaseAuth.instance.currentUser == null) ref.invalidate(currentUserProvider);
    if (mounted) setState(() => _saving = false);
  }

  @override
  Widget build(BuildContext context) {
    final isEn = ref.watch(settingsProvider).language == 'en';
    final muted = Theme.of(context).brightness == Brightness.dark ? Colors.grey.shade400 : Colors.grey.shade700;
    return Scaffold(
      key: const Key('privacy_consent_screen'),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(22, 24, 22, 28),
          children: [
            const Icon(Icons.verified_user_outlined, size: 44, color: AppTheme.primary),
            const SizedBox(height: 12),
            Text(
              isEn ? 'Your data in HueQuito' : 'Tus datos en HueQuito',
              textAlign: TextAlign.center,
              style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 8),
            Text(
              isEn
                  ? 'Before using your account (${widget.user.email}), we need your authorization to handle your data, '
                      'as required by Ecuador\'s Organic Law on Personal Data Protection.'
                  : 'Antes de usar tu cuenta (${widget.user.email}), necesitamos tu autorización para tratar tus datos, '
                      'como pide la Ley Orgánica de Protección de Datos Personales.',
              textAlign: TextAlign.center,
              style: TextStyle(fontSize: 14, height: 1.4, color: muted),
            ),
            const SizedBox(height: 18),
            InkWell(
              borderRadius: BorderRadius.circular(12),
              onTap: _saving ? null : () => setState(() => _checked = !_checked),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Checkbox(
                    key: const Key('account_consent_checkbox'),
                    value: _checked,
                    activeColor: AppTheme.primary,
                    onChanged: _saving ? null : (v) => setState(() => _checked = v ?? false),
                  ),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(top: 10),
                      child: Text(accountConsentText(isEn: isEn), style: const TextStyle(fontSize: 14, height: 1.4)),
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 8),
            for (final (label, text) in accountConsentDetails(isEn: isEn))
              Padding(
                padding: const EdgeInsets.only(left: 12, bottom: 6),
                child: Text.rich(
                  TextSpan(children: [
                    TextSpan(text: '$label: ', style: const TextStyle(fontWeight: FontWeight.w600)),
                    TextSpan(text: text),
                  ]),
                  style: TextStyle(fontSize: 12.5, height: 1.35, color: muted),
                ),
              ),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                onPressed: () => launchUrl(Uri.parse(privacyPolicyUrl), mode: LaunchMode.externalApplication),
                icon: const Icon(Icons.open_in_new, size: 16),
                label: Text(isEn ? 'Read the full privacy policy' : 'Leer la política de privacidad completa'),
              ),
            ),
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(_error!, style: const TextStyle(color: Colors.redAccent)),
              ),
            const SizedBox(height: 8),
            FilledButton(
              key: const Key('account_consent_accept'),
              onPressed: _checked && !_saving ? _accept : null,
              style: FilledButton.styleFrom(
                backgroundColor: AppTheme.primary,
                padding: const EdgeInsets.symmetric(vertical: 14),
              ),
              child: _saving
                  ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2.5, color: Colors.white))
                  : Text(isEn ? 'Accept and continue' : 'Aceptar y continuar', style: const TextStyle(fontSize: 16)),
            ),
            const SizedBox(height: 6),
            TextButton(
              key: const Key('account_consent_decline'),
              onPressed: _saving ? null : _decline,
              child: Text(isEn ? 'I do not accept (sign out)' : 'No acepto (cerrar sesión)'),
            ),
          ],
        ),
      ),
    );
  }
}
