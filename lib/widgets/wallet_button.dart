import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:hue_quito/services/loyalty_service.dart';

/// Botón "Agregar a Wallet" de la tarjeta de una hueca. No aparece en iPhone ni en Mac,
/// donde no hay Google Wallet.
class WalletButton extends StatefulWidget {
  final String huecaId;
  final bool isEn;

  const WalletButton({super.key, required this.huecaId, this.isEn = false});

  static bool get available =>
      defaultTargetPlatform != TargetPlatform.iOS && defaultTargetPlatform != TargetPlatform.macOS;

  @override
  State<WalletButton> createState() => _WalletButtonState();
}

class _WalletButtonState extends State<WalletButton> {
  bool _saving = false;

  Future<void> _add() async {
    setState(() => _saving = true);
    try {
      final url = await LoyaltyService.walletPassUrl(widget.huecaId);
      // En la web se abre en la misma pestaña: una ventana nueva después de esperar al servidor
      // la bloquea el navegador. En Android se abre la app de Wallet.
      if (kIsWeb) {
        await launchUrl(Uri.parse(url), webOnlyWindowName: '_self');
      } else {
        await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(LoyaltyService.walletErrorMessage(e, isEn: widget.isEn)),
          backgroundColor: Colors.red.shade700,
        ));
      }
    }
    if (mounted) setState(() => _saving = false);
  }

  /// Botón oficial de la guía de marca de Google Wallet (no se cambia su diseño ni su texto).
  @override
  Widget build(BuildContext context) {
    if (!WalletButton.available) return const SizedBox.shrink();
    final label = widget.isEn ? 'Add to Google Wallet' : 'Agregar a la Billetera de Google';
    final asset = widget.isEn ? 'assets/icons/google_wallet_en.png' : 'assets/icons/google_wallet_es.png';
    return Semantics(
      button: true,
      label: label,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          key: Key('wallet_${widget.huecaId}'),
          onTap: _saving ? null : _add,
          borderRadius: BorderRadius.circular(24),
          child: Stack(
            alignment: Alignment.center,
            children: [
              Opacity(
                opacity: _saving ? 0.6 : 1,
                child: Image.asset(asset, height: 48, semanticLabel: label, filterQuality: FilterQuality.high),
              ),
              if (_saving)
                const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white)),
            ],
          ),
        ),
      ),
    );
  }
}
