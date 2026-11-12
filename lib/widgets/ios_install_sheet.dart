import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:hue_quito/theme/theme.dart';
import 'package:hue_quito/utils/web_install_info.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _kNoMostrar = 'ios_install_guide_hidden';
bool _yaSeMostroEnEstaVisita = false;

/// En un iPhone que abre la web sin haberla agregado al inicio, explica cómo instalarla y
/// activar las alertas. Sale una vez por visita, hasta que el usuario elige no verla más.
Future<void> maybeShowIosInstallGuide(BuildContext context, {required bool isEs}) async {
  if (!kIsWeb || _yaSeMostroEnEstaVisita || !isIosBrowserNotInstalled()) return;
  try {
    final prefs = await SharedPreferences.getInstance();
    if (prefs.getBool(_kNoMostrar) ?? false) return;
  } catch (_) {}
  if (!context.mounted) return;
  _yaSeMostroEnEstaVisita = true;
  await showIosInstallGuide(context, isEs: isEs, allowHide: true);
}

/// Muestra la guía de instalación en iPhone.
Future<void> showIosInstallGuide(BuildContext context, {required bool isEs, bool allowHide = false}) {
  final safari = isIosSafari();
  final pasos = <(IconData, String)>[
    if (!safari)
      (Icons.public, isEs ? 'Para recibir avisos, abre esta página en Safari.' : 'To get notices, open this page in Safari.'),
    (
      Icons.ios_share,
      isEs
          ? 'Toca Compartir: el cuadrito con la flecha hacia arriba, en la barra de abajo.'
          : 'Tap Share: the square with an arrow pointing up, in the bottom bar.'
    ),
    (
      Icons.add_box_outlined,
      isEs ? 'Baja un poco y elige "Agregar a inicio".' : 'Scroll down a bit and choose "Add to Home Screen".'
    ),
    (
      Icons.touch_app_outlined,
      isEs ? 'Abre HueQuito desde el ícono nuevo de tu pantalla.' : 'Open HueQuito from the new icon on your screen.'
    ),
    (
      Icons.notifications_active_outlined,
      isEs
          ? 'Entra a tu hueca favorita, toca Alertas y elige Permitir.'
          : 'Open your favorite hueca, tap Alerts and choose Allow.'
    ),
  ];

  return showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
    builder: (ctx) => SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(24, 0, 24, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              isEs ? 'Instala HueQuito en tu iPhone' : 'Install HueQuito on your iPhone',
              style: const TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 6),
            Text(
              isEs
                  ? 'Así la abres como una app y te llegan los avisos de tus huecas: menú del día, promociones y novedades.'
                  : 'Open it like an app and get notices from your huecas: daily menu, deals and news.',
              style: TextStyle(fontSize: 14, color: Colors.grey[700], height: 1.3),
            ),
            const SizedBox(height: 16),
            for (var i = 0; i < pasos.length; i++)
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    CircleAvatar(
                      radius: 16,
                      backgroundColor: AppTheme.primary.withValues(alpha: 0.12),
                      child: Icon(pasos[i].$1, size: 18, color: AppTheme.primary),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Text('${i + 1}. ${pasos[i].$2}', style: const TextStyle(fontSize: 15, height: 1.3)),
                      ),
                    ),
                  ],
                ),
              ),
            const SizedBox(height: 8),
            SizedBox(
              width: double.infinity,
              child: ElevatedButton(
                onPressed: () => Navigator.pop(ctx),
                child: Text(isEs ? 'Entendido' : 'Got it'),
              ),
            ),
            if (allowHide)
              Center(
                child: TextButton(
                  onPressed: () async {
                    try {
                      final prefs = await SharedPreferences.getInstance();
                      await prefs.setBool(_kNoMostrar, true);
                    } catch (_) {}
                    if (ctx.mounted) Navigator.pop(ctx);
                  },
                  child: Text(isEs ? 'No volver a mostrar' : "Don't show again", style: const TextStyle(color: Colors.grey)),
                ),
              ),
          ],
        ),
      ),
    ),
  );
}
