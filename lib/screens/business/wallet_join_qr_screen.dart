import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:hue_quito/providers/data_provider.dart';
import 'package:hue_quito/services/loyalty_service.dart';
import 'package:hue_quito/theme/theme.dart';
import 'package:hue_quito/utils/back_navigation.dart';

/// QR fijo de la hueca para que el cliente guarde su tarjeta en Google Wallet sin instalar
/// HueQuito: lo escanea con la cámara, entra con su cuenta de Google y la agrega.
class WalletJoinQrScreen extends ConsumerWidget {
  const WalletJoinQrScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final huecaAsync = ref.watch(myHuecaProvider);
    return Scaffold(
      appBar: AppBar(
        title: const Text('Tarjeta en Google Wallet'),
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          tooltip: 'Volver',
          onPressed: () => goBack(context, fallback: '/business/qr'),
        ),
      ),
      body: huecaAsync.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, _) => const Center(child: Text('No se pudo cargar tu hueca.')),
        data: (hueca) {
          if (hueca == null) return const Center(child: Text('No encontramos tu hueca.'));
          final url = joinWalletUrl(hueca.id);
          return ListView(
            padding: const EdgeInsets.fromLTRB(24, 20, 24, 32),
            children: [
              const Text(
                'Muestra este código al cliente',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 21, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 8),
              const Text(
                'Lo escanea con la cámara de su celular, entra con su cuenta de Google y guarda la tarjeta '
                'de tu hueca en su Billetera de Google. No necesita instalar HueQuito.',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 14.5, height: 1.4),
              ),
              const SizedBox(height: 22),
              Center(
                child: Container(
                  padding: const EdgeInsets.all(18),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(24),
                    boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.12), blurRadius: 20, offset: const Offset(0, 8))],
                  ),
                  child: Column(
                    children: [
                      QrImageView(
                        key: const Key('wallet_join_qr'),
                        data: url,
                        version: QrVersions.auto,
                        size: 240,
                        backgroundColor: Colors.white,
                        eyeStyle: const QrEyeStyle(eyeShape: QrEyeShape.square, color: AppTheme.textDark),
                        dataModuleStyle: const QrDataModuleStyle(dataModuleShape: QrDataModuleShape.square, color: AppTheme.textDark),
                      ),
                      const SizedBox(height: 12),
                      Text(
                        hueca.name,
                        textAlign: TextAlign.center,
                        style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: AppTheme.textDark),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 22),
              const Text(
                'Puedes imprimirlo y dejarlo en la caja. Después, el cliente solo muestra su tarjeta del Wallet: '
                'tú la escaneas con "Dar sellos" o con "Canjear premio".',
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13.5, height: 1.4, color: AppTheme.textMedium),
              ),
              const SizedBox(height: 16),
              OutlinedButton.icon(
                onPressed: () async {
                  await Clipboard.setData(ClipboardData(text: url));
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      const SnackBar(content: Text('Enlace copiado. Puedes mandarlo por WhatsApp o redes.')),
                    );
                  }
                },
                icon: const Icon(Icons.link),
                label: const Text('Copiar enlace'),
              ),
            ],
          );
        },
      ),
    );
  }
}
