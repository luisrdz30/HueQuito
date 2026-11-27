import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:hue_quito/providers/data_provider.dart';
import 'package:hue_quito/services/loyalty_service.dart';
import 'package:hue_quito/theme/theme.dart';
import 'package:hue_quito/utils/back_navigation.dart';
import 'package:hue_quito/widgets/camera_error_view.dart';

/// El negocio escanea el QR del comensal (el de "Mi QR" o el de su tarjeta de Google
/// Wallet) y le da sellos. El servidor valida al personal, al cliente y la espera entre sellos.
class CustomerStampScreen extends ConsumerStatefulWidget {
  final int initialStamps;

  /// true: en vez de dar sellos, canjea el premio del cliente.
  final bool redeemMode;

  const CustomerStampScreen({super.key, this.initialStamps = 1, this.redeemMode = false});

  @override
  ConsumerState<CustomerStampScreen> createState() => _CustomerStampScreenState();
}

class _CustomerStampScreenState extends ConsumerState<CustomerStampScreen> {
  late int _stamps = widget.initialStamps.clamp(1, 10);
  bool _sending = false;
  CustomerStampResult? _result;
  RewardRedemptionResult? _redeemed;
  String? _error;
  String? _lastCode;
  late bool _redeemMode = widget.redeemMode;
  int _cameraAttempt = 0;

  void _reset() => setState(() {
        _sending = false;
        _result = null;
        _redeemed = null;
        _error = null;
      });

  void _onDetect(BarcodeCapture capture) {
    if (_sending || _result != null || _redeemed != null || _error != null) return;
    for (final b in capture.barcodes) {
      final raw = b.rawValue ?? b.displayValue;
      if (raw != null && raw.trim().isNotEmpty) {
        _give(raw);
        return;
      }
    }
  }

  Future<void> _give(String raw) async {
    if (_sending) return;
    final text = raw.trim();
    final typedCode = RegExp(r'^[A-Za-z0-9]{5}-?[A-Za-z0-9]{5}$').hasMatch(text);
    if (!MemberCode.looksLikeMemberQr(text) && !typedCode) {
      setState(() => _error = 'Este no es el QR de un cliente. Pídele que abra "Mi QR" en HueQuito o su tarjeta en Google Wallet.');
      return;
    }
    _lastCode = text;
    if (_redeemMode) return _redeem(text);
    setState(() => _sending = true);
    try {
      final hueca = await ref.read(myHuecaProvider.future);
      if (hueca == null) throw StateError('sin hueca');
      final result = await LoyaltyService.stampCustomer(huecaId: hueca.id, code: text, stamps: _stamps);
      if (!mounted) return;
      setState(() {
        _sending = false;
        _result = result;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _sending = false;
        _error = e is StateError ? 'No encontramos tu hueca.' : LoyaltyService.stampCustomerErrorMessage(e);
      });
    }
  }

  Future<void> _redeem(String code) async {
    setState(() {
      _sending = true;
      _result = null;
      _error = null;
    });
    try {
      final hueca = await ref.read(myHuecaProvider.future);
      if (hueca == null) throw StateError('sin hueca');
      final r = await LoyaltyService.redeemCustomerReward(huecaId: hueca.id, code: code);
      if (!mounted) return;
      setState(() {
        _sending = false;
        _redeemMode = true;
        _redeemed = r;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _sending = false;
        _redeemMode = true;
        _error = e is StateError ? 'No encontramos tu hueca.' : LoyaltyService.stampCustomerErrorMessage(e);
      });
    }
  }

  Future<void> _typeCode() async {
    final code = await showDialog<String>(context: context, builder: (_) => _TypeCodeDialog(action: _redeemMode ? 'Canjear premio' : 'Dar sellos'));
    if (code != null && code.trim().isNotEmpty) _give(code);
  }

  @override
  Widget build(BuildContext context) {
    final idle = _result == null && _redeemed == null && _error == null;
    return Scaffold(
      appBar: AppBar(
        title: Text(_redeemMode ? 'Canjear premio' : 'Dar sellos a un cliente'),
        actions: [
          if (idle)
            IconButton(
              key: const Key('type_code_button'),
              icon: const Icon(Icons.keyboard),
              tooltip: 'Escribir el código',
              onPressed: _sending ? null : _typeCode,
            ),
        ],
        leading: IconButton(
          icon: const Icon(Icons.arrow_back),
          tooltip: 'Volver',
          onPressed: () => goBack(context, fallback: '/business/qr'),
        ),
      ),
      body: idle
          ? _scanner()
          : SafeArea(
              child: _redeemed != null
                  ? _redeemSuccess(_redeemed!)
                  : _result != null
                      ? _success(_result!)
                      : _failure(_error!),
            ),
    );
  }

  Widget _scanner() {
    return Column(
      children: [
        if (_redeemMode)
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 14, 16, 14),
            child: Text(
              'Escanea el QR del cliente (el de la app o el de su tarjeta de Google Wallet). '
              'Si ya completó su cartilla, se le descuentan los sellos y recibe su premio.',
              style: TextStyle(fontSize: 14.5, height: 1.35),
            ),
          )
        else
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
          child: Row(
            children: [
              const Expanded(
                child: Text('Sellos a dar', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
              ),
              IconButton.filledTonal(
                key: const Key('stamps_minus'),
                onPressed: _stamps > 1 ? () => setState(() => _stamps--) : null,
                icon: const Icon(Icons.remove),
              ),
              SizedBox(
                width: 48,
                child: Text('$_stamps',
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 26, fontWeight: FontWeight.bold, color: AppTheme.primary)),
              ),
              IconButton.filledTonal(
                key: const Key('stamps_plus'),
                onPressed: _stamps < 10 ? () => setState(() => _stamps++) : null,
                icon: const Icon(Icons.add),
              ),
            ],
          ),
        ),
        Expanded(
          child: Stack(
            children: [
              MobileScanner(
                key: ValueKey(_cameraAttempt),
                onDetect: _onDetect,
                errorBuilder: (context, error) => CameraErrorView(
                  error: error,
                  onRetry: () => setState(() => _cameraAttempt++),
                  alternativeLabel: 'Escribir el código del cliente',
                  onAlternative: _typeCode,
                ),
              ),
              Align(
                alignment: Alignment.bottomCenter,
                child: Container(
                  width: double.infinity,
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
                  color: Colors.black.withValues(alpha: 0.65),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        _sending
                            ? (_redeemMode ? 'Canjeando el premio...' : 'Dando los sellos...')
                            : 'Apunta al QR que te muestra el cliente',
                        textAlign: TextAlign.center,
                        style: const TextStyle(color: Colors.white, fontSize: 15, fontWeight: FontWeight.w600),
                      ),
                      TextButton.icon(
                        onPressed: _sending ? null : _typeCode,
                        icon: const Icon(Icons.keyboard, color: Colors.white70),
                        label: const Text('Escribir el código', style: TextStyle(color: Colors.white70)),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _success(CustomerStampResult r) {
    final complete = r.huecaStamps >= r.target;
    return _panel(
      Icons.check_circle,
      AppTheme.accentGreen,
      '¡Listo! +${r.stamps} ${r.stamps == 1 ? 'sello' : 'sellos'} para ${r.customerName}',
      complete
          ? 'Ya completó su cartilla (${r.huecaStamps} de ${r.target}). Puedes entregarle su premio ahora.'
          : 'Ahora lleva ${r.huecaStamps} de ${r.target} sellos.',
      extra: complete && _lastCode != null
          ? FilledButton.icon(
              key: const Key('redeem_now_button'),
              onPressed: _sending ? null : () => _redeem(_lastCode!),
              style: FilledButton.styleFrom(backgroundColor: AppTheme.accentGreen),
              icon: const Icon(Icons.card_giftcard),
              label: const Text('Canjear premio ahora'),
            )
          : null,
    );
  }

  Widget _redeemSuccess(RewardRedemptionResult r) => _panel(
        Icons.card_giftcard,
        AppTheme.accentGreen,
        '¡Premio canjeado para ${r.customerName}!',
        '${r.reward.isEmpty ? 'Entrégale su premio.' : 'Entrégale: ${r.reward}.'} '
            'Le quedan ${r.remaining} de ${r.target} sellos.',
        againLabel: 'Canjear otro premio',
      );

  Widget _failure(String message) => _panel(
        Icons.error_outline,
        Colors.redAccent,
        _redeemMode ? 'No se canjeó el premio' : 'No se dieron los sellos',
        message,
      );

  Widget _panel(IconData icon, Color color, String title, String text, {Widget? extra, String? againLabel}) {
    return Center(
      child: SingleChildScrollView(
        padding: const EdgeInsets.all(28),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, color: color, size: 72),
            const SizedBox(height: 14),
            Text(title, textAlign: TextAlign.center, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.bold)),
            const SizedBox(height: 8),
            Text(text, textAlign: TextAlign.center, style: const TextStyle(fontSize: 15, height: 1.35)),
            const SizedBox(height: 24),
            if (extra != null) ...[extra, const SizedBox(height: 10)],
            ElevatedButton.icon(
              onPressed: () {
                _reset();
                setState(() => _redeemMode = widget.redeemMode);
              },
              icon: const Icon(Icons.qr_code_scanner),
              label: Text(againLabel ?? 'Escanear otro cliente'),
            ),
          ],
        ),
      ),
    );
  }
}

/// Para cuando la cámara no lee el QR: el código va escrito debajo.
class _TypeCodeDialog extends StatefulWidget {
  final String action;

  const _TypeCodeDialog({required this.action});

  @override
  State<_TypeCodeDialog> createState() => _TypeCodeDialogState();
}

class _TypeCodeDialogState extends State<_TypeCodeDialog> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('Escribir el código'),
      content: TextField(
        controller: _controller,
        autofocus: true,
        textCapitalization: TextCapitalization.characters,
        decoration: const InputDecoration(hintText: 'Ej.: ABCDE-23456', helperText: 'Está debajo del QR del cliente'),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const Text('Cancelar')),
        FilledButton(onPressed: () => Navigator.pop(context, _controller.text), child: Text(widget.action)),
      ],
    );
  }
}
