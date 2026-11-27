import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:hue_quito/theme/theme.dart';

/// Lo que se ve en lugar de la cámara cuando no se pudo abrir: explica cómo darle
/// permiso y ofrece otra salida (mostrar el QR o escribir el código).
class CameraErrorView extends StatelessWidget {
  final MobileScannerException error;
  final bool isEn;
  final VoidCallback onRetry;
  final String? alternativeLabel;
  final IconData alternativeIcon;
  final VoidCallback? onAlternative;

  const CameraErrorView({
    super.key,
    required this.error,
    required this.onRetry,
    this.isEn = false,
    this.alternativeLabel,
    this.alternativeIcon = Icons.keyboard,
    this.onAlternative,
  });

  static String title(MobileScannerErrorCode code, bool isEn) {
    if (code == MobileScannerErrorCode.permissionDenied) {
      return isEn ? 'Camera access is blocked' : 'La cámara no tiene permiso';
    }
    return isEn ? 'The camera could not open' : 'No se pudo abrir la cámara';
  }

  static String help(MobileScannerErrorCode code, bool isEn) {
    if (code == MobileScannerErrorCode.permissionDenied) {
      if (kIsWeb) {
        return isEn
            ? 'In Chrome, tap the icon to the left of the address, open Permissions, allow the Camera and try again.'
            : 'En Chrome, toca el ícono a la izquierda de la dirección, entra a Permisos, permite la Cámara y vuelve a intentar.';
      }
      return isEn
          ? 'Open your phone settings, go to Apps > HueQuito > Permissions and allow the Camera.'
          : 'Abre los ajustes del celular, entra a Aplicaciones > HueQuito > Permisos y permite la Cámara.';
    }
    return isEn
        ? 'Close other apps that may be using it and try again.'
        : 'Cierra otras apps que la estén usando y vuelve a intentar.';
  }

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: Colors.black,
      child: Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.no_photography_outlined, color: Colors.white70, size: 56),
              const SizedBox(height: 14),
              Text(
                title(error.errorCode, isEn),
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white, fontSize: 19, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              Text(
                help(error.errorCode, isEn),
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white70, fontSize: 14, height: 1.4),
              ),
              const SizedBox(height: 20),
              FilledButton.icon(
                key: const Key('camera_retry'),
                onPressed: onRetry,
                style: FilledButton.styleFrom(backgroundColor: AppTheme.primary, foregroundColor: Colors.white),
                icon: const Icon(Icons.refresh),
                label: Text(isEn ? 'Try again' : 'Volver a intentar'),
              ),
              if (alternativeLabel != null && onAlternative != null) ...[
                const SizedBox(height: 6),
                TextButton.icon(
                  onPressed: onAlternative,
                  icon: Icon(alternativeIcon, color: Colors.white),
                  label: Text(alternativeLabel!, style: const TextStyle(color: Colors.white)),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
