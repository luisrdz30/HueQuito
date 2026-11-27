import 'dart:convert';
import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:hue_quito/theme/theme.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:hue_quito/providers/data_provider.dart';
import 'package:hue_quito/providers/settings_provider.dart';
import 'package:hue_quito/repositories/user_repository.dart';
import 'package:hue_quito/repositories/hueca_repository.dart';
import 'package:hue_quito/repositories/subscription_repository.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hue_quito/services/loyalty_service.dart';
import 'package:hue_quito/widgets/member_qr_view.dart';
import 'package:hue_quito/widgets/camera_error_view.dart';

class ScanScreen extends ConsumerStatefulWidget {
  final Map<String, dynamic>? initialScannedDataForTesting;
  const ScanScreen({super.key, this.initialScannedDataForTesting});

  @override
  ConsumerState<ScanScreen> createState() => _ScanScreenState();
}

class _ScanScreenState extends ConsumerState<ScanScreen> {
  final MobileScannerController _controller = MobileScannerController();
  Map<String, dynamic>? _scannedData;
  bool _isProcessing = false;
  String? _lastScannedCode;
  DateTime? _cooldownUntil;
  /// "Mi QR" (la hueca escanea al comensal) o la cámara (el comensal escanea a la hueca)
  late bool _showMyQr;

  void _onDetect(BarcodeCapture capture) {
    if (_isProcessing || _scannedData != null) return;
    
    final List<Barcode> barcodes = capture.barcodes;
    String? rawCode;
    for (final b in barcodes) {
      final val = b.rawValue ?? b.displayValue;
      if (val != null && val.trim().isNotEmpty) {
        rawCode = val.trim();
        break;
      }
    }
    if (rawCode == null || rawCode.isEmpty) return;

    // Evitar que el mismo código se vuelva a escanear inmediatamente al cerrarse o canjearse
    if (_lastScannedCode == rawCode && _cooldownUntil != null && DateTime.now().isBefore(_cooldownUntil!)) {
      return;
    }

    final lang = ref.read(settingsProvider).language;
    final isEn = lang == 'en';

    Map<String, dynamic>? parsed;
    try {
      final decoded = jsonDecode(rawCode);
      if (decoded is Map<String, dynamic>) {
        parsed = decoded;
      }
    } catch (_) {}

    // Si no es JSON estructurado, verificar si coincide con el secreto de algún cromo en la base de datos
    if (parsed == null) {
      final huecasList = ref.read(huecasProvider).value ?? [];
      Hueca? matchedHueca;
      String matchedBranchId = 'matriz';
      String matchedBranchName = isEn ? 'Main Branch' : 'Matriz Principal';
      String matchedStickerName = isEn ? 'Secret Sticker' : 'Sticker Secreto';
      String matchedStickerImage = '';

      for (final h in huecasList) {
        final s = h.secretSticker;
        final sSecret = s['qrSecret']?.toString().trim() ?? '';
        final sCode = s['code']?.toString().trim() ?? '';
        final sId = s['id']?.toString().trim() ?? '';

        if ((sSecret.isNotEmpty && sSecret == rawCode) ||
            (sCode.isNotEmpty && sCode == rawCode) ||
            (sId.isNotEmpty && sId == rawCode)) {
          matchedHueca = h;
          if (s['name'] is Map) {
            final n = (s['name'][lang] ?? s['name']['es'] ?? '').toString().trim();
            if (n.isNotEmpty) matchedStickerName = n; // las huecas nuevas traen el nombre vacío
          } else if (s['name'] != null && s['name'].toString().trim().isNotEmpty) {
            matchedStickerName = s['name'].toString();
          }
          final sImg = s['image'] ?? s['imageUrl'];
          if (sImg is Map) {
            matchedStickerImage = sImg['es']?.toString() ?? sImg.values.firstOrNull?.toString() ?? '';
          } else if (sImg != null && sImg.toString().trim().isNotEmpty) {
            matchedStickerImage = sImg.toString().trim();
          }
          break;
        }

        for (final b in h.branches) {
          final bs = b.secretSticker;
          if (bs != null) {
            final bsSecret = bs['qrSecret']?.toString().trim() ?? '';
            final bsCode = bs['code']?.toString().trim() ?? '';
            final bsId = bs['id']?.toString().trim() ?? '';
            if ((bsSecret.isNotEmpty && bsSecret == rawCode) ||
                (bsCode.isNotEmpty && bsCode == rawCode) ||
                (bsId.isNotEmpty && bsId == rawCode)) {
              matchedHueca = h;
              matchedBranchId = b.id;
              matchedBranchName = b.name;
              if (bs['name'] is Map) {
                final n = (bs['name'][lang] ?? bs['name']['es'] ?? '').toString().trim();
                if (n.isNotEmpty) matchedStickerName = n; // las huecas nuevas traen el nombre vacío
              } else if (bs['name'] != null && bs['name'].toString().trim().isNotEmpty) {
                matchedStickerName = bs['name'].toString();
              }
              final bsImg = bs['image'] ?? bs['imageUrl'];
              if (bsImg is Map) {
                matchedStickerImage = bsImg['es']?.toString() ?? bsImg.values.firstOrNull?.toString() ?? '';
              } else if (bsImg != null && bsImg.toString().trim().isNotEmpty) {
                matchedStickerImage = bsImg.toString().trim();
              }
              break;
            }
          }
        }
        if (matchedHueca != null) break;
      }

      if (matchedHueca != null) {
        parsed = {
          'type': 'secret_sticker',
          'business_id': matchedHueca.id,
          'branch_id': matchedBranchId,
          'branch_name': matchedBranchName,
          'sticker_name': matchedStickerName,
          'sticker_image': matchedStickerImage,
          'secret': rawCode,
        };
      } else {
        parsed = {'type': 'unknown', 'raw': rawCode};
      }
    }

    final parsedType = parsed['type']?.toString();
    if ((parsedType == 'secret_sticker' || parsedType == 'cromo') && !_isValidStickerSecret(parsed)) {
      parsed = {'type': 'unknown', 'raw': rawCode};
    }

    setState(() {
      _lastScannedCode = rawCode;
      _scannedData = parsed;
      _isProcessing = false;
    });
  }

  /// El cromo solo vale si su secreto es el de esa hueca o sucursal (antes bastaba con
  /// el ID público de la hueca o cualquier texto con "sticker"/"cromo").
  bool _isValidStickerSecret(Map<String, dynamic> data) {
    final huecaId = data['business_id']?.toString().trim() ?? '';
    final secret = data['secret']?.toString().trim() ?? '';
    if (huecaId.isEmpty || secret.isEmpty) return false;

    final hueca = (ref.read(huecasProvider).value ?? []).where((h) => h.id == huecaId).firstOrNull;
    // Sin la lista de huecas (p. ej. sin conexión) no se puede verificar: no se bloquea
    if (hueca == null) return (ref.read(huecasProvider).value ?? []).isEmpty;
    // Una hueca que no autorizó el premio de zona no está en el álbum: su cromo no cuenta
    if (!hueca.joinsZoneAlbum) return false;

    final branchId = data['branch_id']?.toString().trim() ?? 'matriz';
    final branch = hueca.branches.where((b) => b.id == branchId).firstOrNull;
    final sticker = (branch?.secretSticker?.isNotEmpty ?? false) ? branch!.secretSticker! : hueca.secretSticker;

    final valid = <String>{
      for (final key in ['qrSecret', 'code', 'id'])
        if ((sticker[key]?.toString().trim() ?? '').isNotEmpty) sticker[key].toString().trim(),
    };
    // QR impresos sin secreto guardado usan este valor por defecto (qr_secret_sticker_screen)
    if (valid.isEmpty) valid.add('STICKER_$huecaId');
    return valid.contains(secret);
  }

  Future<void> _saveScannedData() async {
    if (_isProcessing || _scannedData == null) return;
    final lang = ref.read(settingsProvider).language;
    final isEn = lang == 'en';
    
    setState(() => _isProcessing = true);

    BuildContext? dialogCtx;
    bool isDialogActive = true;

    showDialog(
      context: context,
      barrierDismissible: false,
      useRootNavigator: true,
      builder: (ctx) {
        dialogCtx = ctx;
        return PopScope(
          canPop: false,
          child: Dialog(
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
            backgroundColor: Theme.of(context).cardColor,
            elevation: 8,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 28),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: AppTheme.primary.withValues(alpha: 0.12),
                      shape: BoxShape.circle,
                    ),
                    child: const SizedBox(
                      width: 44,
                      height: 44,
                      child: CircularProgressIndicator(
                        strokeWidth: 3.5,
                        valueColor: AlwaysStoppedAnimation<Color>(AppTheme.primary),
                      ),
                    ),
                  ),
                  const SizedBox(height: 20),
                  Text(
                    _scannedData!['type'] == 'points'
                        ? (isEn ? 'Validating your stamps...' : '¡Validando tus sellos!')
                        : (isEn ? 'Registering secret sticker...' : '¡Registrando tu cromo!'),
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    _scannedData!['type'] == 'points'
                        ? (isEn
                            ? 'Adding stamps to your card securely.\nPlease wait a moment...'
                            : 'Agregando los sellos a tu cartilla.\nPor favor espera un momento sin salir...')
                        : (isEn
                            ? 'Adding sticker to your collection.\nPlease wait a moment...'
                            : 'Agregando el cromo a tu colección.\nPor favor espera un momento sin salir...'),
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      fontSize: 13,
                      color: Theme.of(context).brightness == Brightness.dark ? Colors.white70 : AppTheme.textMedium,
                      height: 1.4,
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    ).then((_) {
      isDialogActive = false;
      dialogCtx = null;
    });

    void closeLoadingDialog() {
      if (!isDialogActive) return;
      isDialogActive = false;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (dialogCtx != null && Navigator.of(dialogCtx!).canPop()) {
          Navigator.of(dialogCtx!).pop();
        } else if (mounted && Navigator.of(context, rootNavigator: true).canPop()) {
          Navigator.of(context, rootNavigator: true).pop();
        }
      });
    }

    try {
      // Validar si la hueca está confirmada por administración y activa
      final targetHuecaId = _scannedData!['business_id']?.toString() ?? '';
      if (targetHuecaId.isNotEmpty) {
        final huecasList = ref.read(huecasProvider).value ?? [];
        final matchedHueca = huecasList.where((h) => h.id == targetHuecaId).firstOrNull;
        if (matchedHueca != null && (!matchedHueca.isSectorConfirmed || !matchedHueca.isActive)) {
          closeLoadingDialog();
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(SnackBar(
              content: Text(isEn
                  ? 'This spot is pending admin confirmation. Stamps cannot be recorded yet.'
                  : 'Esta hueca está pendiente de confirmación por administración. Los sellos no están habilitados aún.'),
              backgroundColor: Colors.amber.shade900,
            ));
          }
          _resetScanner();
          return;
        }
      }

      StampRedemption? redemption;

      // Validación de QR de UN SOLO USO para sellos/puntos
      if (_scannedData!['type'] == 'points') {
        // Hueca suspendida por falta de pago: no puede entregar sellos
        if (targetHuecaId.isNotEmpty &&
            await ref.read(subscriptionRepositoryProvider).isHuecaSuspended(targetHuecaId)) {
          closeLoadingDialog();
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(SnackBar(
              content: Text(isEn
                  ? 'This spot cannot give stamps right now (subscription pending).'
                  : 'Esta hueca no puede entregar sellos por ahora (suscripción pendiente de pago).'),
              backgroundColor: Colors.amber.shade900,
            ));
          }
          _resetScanner();
          return;
        }

        final token = _scannedData!['token']?.toString();
        if (token == null || token.isEmpty) {
          closeLoadingDialog();
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(SnackBar(
              content: Text(isEn
                  ? 'Invalid QR code. Please request a new code from the store.'
                  : 'Código QR no válido. Solicita al negocio generar uno nuevo.'),
              backgroundColor: Colors.red.shade700,
            ));
          }
          _resetScanner();
          return;
        }

        // El servidor valida el QR, lo marca como usado y entrega los sellos.
        final currentUser = await ref.read(userRepositoryProvider).getCurrentUser();
        try {
          redemption = await LoyaltyService.redeemQr(token: token, signedIn: currentUser != null);
        } catch (e) {
          closeLoadingDialog();
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(SnackBar(
              content: Text(LoyaltyService.redeemErrorMessage(e, isEn: isEn)),
              backgroundColor: Colors.red.shade700,
              duration: const Duration(seconds: 4),
            ));
          }
          _resetScanner();
          return;
        }
      }

      final userRepo = ref.read(userRepositoryProvider);
      final user = await userRepo.getCurrentUser();
      if (user == null) {
        // Modo Invitado: Guardar localmente en el dispositivo
        final guestGamification = await UserRepository.getGuestGamification();

        if (redemption != null) {
          final huecaId = redemption.huecaId;
          final stamps = redemption.points;
          final branchName = redemption.branchName;

          // Solo para mostrarlos en el teléfono: al iniciar sesión, el servidor pasa los suyos a la cuenta
          final huecaStampsMap = Map<String, dynamic>.from(guestGamification['huecaStamps'] ?? {});
          final currentStamps = (huecaStampsMap[huecaId] as num?)?.toInt() ?? 0;
          final currentPoints = (guestGamification['points'] as num?)?.toInt() ?? 0;
          final currentTotal = (guestGamification['totalStamps'] as num?)?.toInt() ?? 0;

          huecaStampsMap[huecaId] = currentStamps + stamps;
          guestGamification['huecaStamps'] = huecaStampsMap;
          guestGamification['points'] = currentPoints + (stamps * 10);
          guestGamification['totalStamps'] = currentTotal + stamps;

          await UserRepository.saveGuestGamification(guestGamification);

          ref.invalidate(currentUserProvider);
          ref.invalidate(huecasProvider);

          closeLoadingDialog();
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(SnackBar(
              content: Text(isEn
                  ? 'Stamp from $branchName saved on your device! (Log in to sync with the cloud)'
                  : '¡Sello de $branchName guardado en tu celular! (Inicia sesión para sincronizarlo a la nube)'),
              backgroundColor: Colors.green,
              duration: const Duration(seconds: 4),
            ));
          }
        } else if (_scannedData!['type'] == 'secret_sticker' || _scannedData!['type'] == 'cromo') {
          final huecaId = _scannedData!['business_id'] ?? '';
          final branchId = _scannedData!['branch_id'] ?? 'matriz';
          final branchName = _scannedData!['branch_name'] ?? (isEn ? 'Main Branch' : 'Matriz Principal');
          final stickerName = _scannedData!['sticker_name'] ?? _scannedData!['cromo_id'] ?? (isEn ? 'Secret Sticker' : 'Sticker Secreto');

          final stickerKey = '${huecaId}_$branchId';
          final secret = _scannedData!['secret']?.toString().trim() ?? '';
          final currentPoints = (guestGamification['points'] as num?)?.toInt() ?? 0;
          List<dynamic> collected = List.from(guestGamification['collectedStickers'] ?? []);
          bool isNew = !collected.contains(stickerKey) && (huecaId.isEmpty || !collected.contains(huecaId));
          if (isNew) {
            guestGamification['points'] = currentPoints + 50;
          }
          if (!collected.contains(stickerKey)) collected.add(stickerKey);
          if (huecaId.isNotEmpty && !collected.contains(huecaId)) collected.add(huecaId);
          if (secret.isNotEmpty && !collected.contains(secret)) collected.add(secret);
          guestGamification['collectedStickers'] = collected;

          await UserRepository.saveGuestGamification(guestGamification);

          if (huecaId.isNotEmpty) {
            try {
              await FirebaseFirestore.instance.collection('huecas').doc(huecaId).collection('sticker_history').add({
                'userId': 'guest_local',
                'branchId': branchId,
                'branchName': branchName,
                'stickerName': stickerName,
                'date': FieldValue.serverTimestamp(),
              });
            } catch (_) {}
          }

          ref.invalidate(currentUserProvider);
          ref.invalidate(huecasProvider);

          closeLoadingDialog();
          if (mounted) {
            ScaffoldMessenger.of(context).showSnackBar(SnackBar(
              content: Text(isNew
                  ? (isEn
                      ? 'New secret sticker "$stickerName" saved on device! (+50 pts)'
                      : '¡Nuevo sticker secreto "$stickerName" guardado en tu celular! (+50 pts)')
                  : (isEn
                      ? 'Sticker "$stickerName" already recorded!'
                      : '¡Sticker "$stickerName" ya registrado!')),
              backgroundColor: Colors.green,
              duration: const Duration(seconds: 4),
            ));
          }
        }
        _resetScanner();
        return;
      }

      if (redemption != null) {
        final branchName = redemption.branchName;

        // Refrescar estado Riverpod de inmediato para Mi Álbum y Perfil
        ref.invalidate(currentUserProvider);
        ref.invalidate(huecasProvider);
        ref.invalidate(allHuecasStreamProvider);
        
        closeLoadingDialog();
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(isEn
                ? 'Stamp from $branchName saved successfully!'
                : '¡Sello de $branchName guardado exitosamente!'),
            backgroundColor: Colors.green,
          ));
        }
      } else if (_scannedData!['type'] == 'secret_sticker' || _scannedData!['type'] == 'cromo') {
        final huecaId = _scannedData!['business_id'] ?? '';
        final branchId = _scannedData!['branch_id'] ?? 'matriz';
        final branchName = _scannedData!['branch_name'] ?? (isEn ? 'Main Branch' : 'Matriz Principal');
        final stickerName = _scannedData!['sticker_name'] ?? _scannedData!['cromo_id'] ?? (isEn ? 'Secret Sticker' : 'Sticker Secreto');
        
        final stickerKey = '${huecaId}_$branchId';
        final secret = _scannedData!['secret']?.toString().trim() ?? '';

        List<dynamic> collected = List.from(user.gamification['collectedStickers'] ?? []);
        bool isNew = !collected.contains(stickerKey) && (huecaId.isEmpty || !collected.contains(huecaId));
        if (!collected.contains(stickerKey)) collected.add(stickerKey);
        if (huecaId.isNotEmpty && !collected.contains(huecaId)) collected.add(huecaId);
        if (secret.isNotEmpty && !collected.contains(secret)) collected.add(secret);

        await FirebaseFirestore.instance.collection('users').doc(user.uid).update({
          'gamification.collectedStickers': collected,
          if (isNew) 'gamification.points': FieldValue.increment(50), // +50 bonus points
        });
        
        if (huecaId.isNotEmpty) {
          await FirebaseFirestore.instance.collection('huecas').doc(huecaId).collection('sticker_history').add({
            'userId': user.uid,
            'branchId': branchId,
            'branchName': branchName,
            'stickerName': stickerName,
            'date': FieldValue.serverTimestamp(),
          });
        }

        // Refrescar estado Riverpod de inmediato
        ref.invalidate(currentUserProvider);
        ref.invalidate(huecasProvider);
        ref.invalidate(allHuecasStreamProvider);
        
        closeLoadingDialog();
        if (mounted) {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(
            content: Text(isNew 
                ? (isEn
                    ? 'New secret sticker "$stickerName" collected! (+50 pts)'
                    : '¡Nuevo sticker secreto "$stickerName" coleccionado! (+50 pts)')
                : (isEn
                    ? 'Sticker "$stickerName" recorded!'
                    : '¡Sticker "$stickerName" registrado!')),
            backgroundColor: Colors.green,
          ));
        }
      }
    } catch (e) {
      closeLoadingDialog();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(isEn ? 'Error saving: $e' : 'Error al guardar: $e')),
        );
      }
    }
    
    _resetScanner(6);
  }

  void _resetScanner([int cooldownSeconds = 4]) {
    if (mounted) {
      setState(() {
        if (_lastScannedCode != null) {
          _cooldownUntil = DateTime.now().add(Duration(seconds: cooldownSeconds));
        }
        _scannedData = null;
        _isProcessing = false;
      });
    }
  }

  @override
  void initState() {
    super.initState();
    _isProcessing = false;
    _scannedData = widget.initialScannedDataForTesting;
    _showMyQr = widget.initialScannedDataForTesting == null;
  }

  /// Selector de arriba: "Mi QR" o "Escanear". La cámara solo se prende en "Escanear".
  Widget _modeToggle(bool isEn, {required bool overCamera}) {
    Widget option(String label, IconData icon, bool selected, VoidCallback onTap, Key key) {
      return Expanded(
        child: GestureDetector(
          key: key,
          onTap: onTap,
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 180),
            padding: const EdgeInsets.symmetric(vertical: 10),
            decoration: BoxDecoration(
              color: selected ? AppTheme.primary : Colors.transparent,
              borderRadius: BorderRadius.circular(22),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, size: 18, color: selected ? Colors.white : (overCamera ? Colors.white70 : AppTheme.textMedium)),
                const SizedBox(width: 6),
                Text(
                  label,
                  style: TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 13,
                    color: selected ? Colors.white : (overCamera ? Colors.white70 : AppTheme.textMedium),
                  ),
                ),
              ],
            ),
          ),
        ),
      );
    }

    return Container(
      padding: const EdgeInsets.all(4),
      decoration: BoxDecoration(
        color: overCamera ? Colors.black54 : AppTheme.chulpiCream,
        borderRadius: BorderRadius.circular(26),
      ),
      child: Row(
        children: [
          option(isEn ? 'My QR' : 'Mi QR', Icons.qr_code_2, _showMyQr,
              () => setState(() => _showMyQr = true), const Key('scan_mode_my_qr')),
          option(isEn ? 'Scan' : 'Escanear', Icons.qr_code_scanner, !_showMyQr,
              () => setState(() => _showMyQr = false), const Key('scan_mode_scan')),
        ],
      ),
    );
  }

  /// Después de dar el permiso, vuelve a pedir la cámara.
  Future<void> _retryCamera() async {
    try {
      await _controller.stop();
      await _controller.start();
    } catch (_) {
      // El error queda en el estado del controlador y se vuelve a mostrar el aviso
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final lang = ref.watch(settingsProvider).language;
    final isEn = lang == 'en';

    if (_showMyQr) {
      return Scaffold(
        body: SafeArea(
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 12, 20, 12),
                child: _modeToggle(isEn, overCamera: false),
              ),
              Expanded(child: MemberQrView(onScanInstead: () => setState(() => _showMyQr = false))),
            ],
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        children: [
          // Camera feed
          Positioned.fill(
            child: MobileScanner(
              controller: _controller,
              onDetect: _onDetect,
              errorBuilder: (context, error) => CameraErrorView(
                error: error,
                isEn: isEn,
                onRetry: _retryCamera,
                alternativeLabel: isEn ? 'Show my QR instead' : 'Mejor muestra tu QR',
                alternativeIcon: Icons.qr_code_2,
                onAlternative: () => setState(() => _showMyQr = true),
              ),
            ),
          ),
          
          // Scrims (no van sobre el aviso de cámara sin abrir)
          Positioned.fill(
            child: IgnorePointer(
              child: ValueListenableBuilder<MobileScannerState>(
                valueListenable: _controller,
                builder: (context, camera, child) => camera.error != null ? const SizedBox.shrink() : child!,
                child: Container(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.topCenter,
                  end: Alignment.bottomCenter,
                  colors: [
                    Colors.black.withValues(alpha: 0.6),
                    Colors.transparent,
                    Colors.black.withValues(alpha: 0.8),
                  ],
                ),
              ),
            ),
              ),
            ),
          ),

          // Header controls
          Positioned(
            top: 50, left: 16, right: 16,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Expanded(child: _modeToggle(isEn, overCamera: true)),
                const SizedBox(width: 12),
                Row(
                  children: [
                    GestureDetector(
                      onTap: () => _controller.toggleTorch(),
                      child: Container(
                        padding: const EdgeInsets.all(8),
                        decoration: const BoxDecoration(color: Colors.black45, shape: BoxShape.circle),
                        child: const Icon(Icons.flash_on, color: Colors.white, size: 20),
                      ),
                    ),
                    const SizedBox(width: 8),
                    GestureDetector(
                      onTap: () => _controller.switchCamera(),
                      child: Container(
                        padding: const EdgeInsets.all(8),
                        decoration: const BoxDecoration(color: Colors.black45, shape: BoxShape.circle),
                        child: const Icon(Icons.flip_camera_ios, color: Colors.white, size: 20),
                      ),
                    ),
                  ],
                )
              ],
            ),
          ),
          
          // Guía de escaneo: se oculta si la cámara no abrió
          if (_scannedData == null)
            Positioned.fill(
              child: IgnorePointer(
                child: ValueListenableBuilder<MobileScannerState>(
                  valueListenable: _controller,
                  builder: (context, camera, _) => camera.error != null
                      ? const SizedBox.shrink()
                      : Stack(children: [
          if (_scannedData == null)
            Align(
              alignment: const Alignment(0, 0.62),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                decoration: BoxDecoration(color: Colors.black54, borderRadius: BorderRadius.circular(20)),
                child: Text(
                  isEn ? 'Point at the stall QR' : 'Apunta al QR del puesto',
                  style: const TextStyle(color: Colors.white, fontWeight: FontWeight.bold, fontSize: 13),
                ),
              ),
            ),

          // Viewfinder reticle (only when not scanned)
          if (_scannedData == null)
            Center(
              child: Container(
                width: 250, height: 250,
                decoration: BoxDecoration(
                  border: Border.all(color: AppTheme.primary, width: 2),
                  borderRadius: BorderRadius.circular(16),
                ),
                child: Stack(
                  children: [
                    Center(
                      child: Container(
                        width: 50, height: 50,
                        decoration: BoxDecoration(
                          border: Border.all(color: AppTheme.primary.withValues(alpha: 0.5), width: 1),
                          shape: BoxShape.circle,
                        ),
                      ),
                    ),
                    Center(
                      child: Icon(
                        Icons.center_focus_strong,
                        color: AppTheme.primary.withValues(alpha: 0.5),
                        size: 40,
                      ),
                    ),
                    // Laser (visual only)
                    Positioned(
                      top: 120, left: 10, right: 10,
                      child: Container(
                        height: 2,
                        decoration: BoxDecoration(
                          color: AppTheme.primary,
                          boxShadow: const [BoxShadow(color: AppTheme.primary, blurRadius: 10)],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
                        ]),
                ),
              ),
            ),

          // Detection Result Sheet
          if (_scannedData != null) ...[
            // Fondo oscuro interactivo: al tocar fuera de la tarjeta, se cierra la ventana
            Positioned.fill(
              child: GestureDetector(
                key: const Key('scan_backdrop_dismiss'),
                behavior: HitTestBehavior.opaque,
                onTap: _isProcessing ? null : () => _resetScanner(),
                child: Container(
                  color: Colors.black.withValues(alpha: 0.5),
                ),
              ),
            ),

            // Tarjeta de confirmación
            Positioned(
              bottom: 16, left: 16, right: 16,
              child: GestureDetector(
                onTap: () {}, // Evita que toques dentro de la tarjeta la cierren
                child: Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    color: Theme.of(context).cardColor,
                    borderRadius: BorderRadius.circular(16),
                    boxShadow: [
                      BoxShadow(
                        color: Colors.black.withValues(alpha: 0.25),
                        blurRadius: 16,
                        offset: const Offset(0, 4),
                      ),
                    ],
                  ),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        mainAxisAlignment: MainAxisAlignment.spaceBetween,
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          Expanded(
                            child: Wrap(
                              crossAxisAlignment: WrapCrossAlignment.center,
                              spacing: 8,
                              runSpacing: 4,
                              children: [
                                Container(
                                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                                  decoration: BoxDecoration(
                                    color: AppTheme.tertiary.withValues(alpha: 0.1),
                                    borderRadius: BorderRadius.circular(12),
                                  ),
                                  child: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      const Icon(Icons.circle, color: AppTheme.tertiary, size: 8),
                                      const SizedBox(width: 4),
                                      Text(
                                        isEn ? 'QR CONFIRMED' : 'QR CONFIRMADO',
                                        style: const TextStyle(color: AppTheme.tertiary, fontSize: 10, fontWeight: FontWeight.bold),
                                      ),
                                    ],
                                  ),
                                ),
                                Row(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    const Icon(Icons.location_on, color: AppTheme.secondary, size: 12),
                                    const SizedBox(width: 4),
                                    Text(
                                      isEn ? 'GPS validated' : 'GPS validado',
                                      style: TextStyle(
                                        color: (Theme.of(context).brightness == Brightness.dark ? Colors.white70 : AppTheme.textMedium),
                                        fontSize: 10,
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          IconButton(
                            key: const Key('scan_close_button'),
                            icon: const Icon(Icons.close),
                            color: Theme.of(context).brightness == Brightness.dark ? Colors.white70 : Colors.black87,
                            iconSize: 20,
                            padding: EdgeInsets.zero,
                            constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                            tooltip: isEn ? 'Close' : 'Cerrar',
                            onPressed: _isProcessing ? null : () => _resetScanner(),
                          ),
                        ],
                      ),
                    const SizedBox(height: 12),
                    
                    // Specific UI depending on QR payload
                    if (_scannedData!['type'] == 'points') ...[
                      Row(
                        children: [
                          Container(
                            width: 48, height: 48,
                            decoration: BoxDecoration(
                              color: AppTheme.primary.withValues(alpha: 0.1),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: const Icon(Icons.restaurant, color: AppTheme.primary),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  _scannedData!['branch_name'] != null
                                      ? '${isEn ? "Spot" : "Local"}: ${_scannedData!['branch_name']}'
                                      : 'ID: ${_scannedData!['business_id']}',
                                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                                ),
                                Text(
                                  isEn ? 'Dining recorded' : 'Consumo registrado',
                                  style: TextStyle(
                                    color: (Theme.of(context).brightness == Brightness.dark ? Colors.white70 : AppTheme.textMedium),
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            ),
                          )
                        ],
                      ),
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: (Theme.of(context).brightness == Brightness.dark ? Colors.grey[850] : Colors.grey[100]),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Row(
                          children: [
                            Container(
                              padding: const EdgeInsets.all(8),
                              decoration: BoxDecoration(
                                color: AppTheme.secondary.withValues(alpha: 0.1),
                                shape: BoxShape.circle,
                              ),
                              child: const Icon(Icons.stars, color: AppTheme.secondary, size: 20),
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    isEn
                                        ? '+${_scannedData!['points']} Points'
                                        : '+${_scannedData!['points']} Puntos',
                                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                                  ),
                                  Text(
                                    isEn
                                        ? 'Added to your Gastronomic Passport'
                                        : 'Añadidos a tu Pasaporte Gastronómico',
                                    style: TextStyle(
                                      color: (Theme.of(context).brightness == Brightness.dark ? Colors.white70 : AppTheme.textMedium),
                                      fontSize: 10,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ] else if (_scannedData!['type'] == 'cromo' || _scannedData!['type'] == 'secret_sticker') ...[
                      Row(
                        children: [
                          Container(
                            width: 48, height: 48,
                            decoration: BoxDecoration(
                              color: AppTheme.secondary.withValues(alpha: 0.1),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: const Icon(Icons.military_tech, color: AppTheme.secondary),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  isEn ? 'You found a Secret Sticker!' : '¡Has encontrado un Sticker Secreto!',
                                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                                ),
                                Text(
                                  _scannedData!['branch_name'] != null
                                      ? '${isEn ? "Spot" : "Local"}: ${_scannedData!['branch_name']}'
                                      : (isEn ? 'Exclusive sticker unlocked' : 'Sticker exclusivo descubierto'),
                                  style: TextStyle(
                                    color: (Theme.of(context).brightness == Brightness.dark ? Colors.white70 : AppTheme.textMedium),
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                            ),
                          )
                        ],
                      ),
                      const SizedBox(height: 12),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: (Theme.of(context).brightness == Brightness.dark ? Colors.grey[850] : Colors.grey[100]),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Row(
                          children: [
                            if (_scannedData!['sticker_image'] != null && _scannedData!['sticker_image'].toString().isNotEmpty)
                              ClipRRect(
                                borderRadius: BorderRadius.circular(10),
                                child: Image.network(webHtmlElementStrategy: WebHtmlElementStrategy.fallback, 
                                  _scannedData!['sticker_image'].toString(),
                                  width: 44,
                                  height: 44,
                                  fit: BoxFit.cover,
                                  errorBuilder: (context, error, stackTrace) => Container(
                                    padding: const EdgeInsets.all(8),
                                    decoration: BoxDecoration(
                                      color: AppTheme.primary.withValues(alpha: 0.1),
                                      shape: BoxShape.circle,
                                    ),
                                    child: const Icon(Icons.star, color: Colors.amber, size: 22),
                                  ),
                                ),
                              )
                            else
                              Container(
                                padding: const EdgeInsets.all(8),
                                decoration: BoxDecoration(
                                  color: AppTheme.primary.withValues(alpha: 0.1),
                                  shape: BoxShape.circle,
                                ),
                                child: const Icon(Icons.card_giftcard, color: AppTheme.primary, size: 20),
                              ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${_scannedData!['sticker_name'] ?? _scannedData!['cromo_id'] ?? (isEn ? "Secret Sticker" : "Sticker Secreto")} (+50 pts)',
                                    style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                                  ),
                                  Text(
                                    isEn
                                        ? 'Will be added to your sticker album'
                                        : 'Se añadirá a tu colección de cromos',
                                    style: TextStyle(
                                      color: (Theme.of(context).brightness == Brightness.dark ? Colors.white70 : AppTheme.textMedium),
                                      fontSize: 10,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ] else ...[
                      Text(
                        isEn
                            ? 'QR code not recognized by HueQuito.'
                            : 'QR no reconocido por el sistema Hue-Quito.',
                        style: const TextStyle(color: Colors.red),
                      ),
                      Text(
                        '${isEn ? "Content" : "Contenido"}: ${_scannedData!['raw']}',
                        style: const TextStyle(fontSize: 10, color: Colors.grey),
                      ),
                    ],
                    
                    const SizedBox(height: 16),
                    SizedBox(
                      width: double.infinity,
                      child: ElevatedButton(
                        onPressed: _isProcessing ? null : _saveScannedData,
                        style: ElevatedButton.styleFrom(
                          padding: const EdgeInsets.symmetric(vertical: 14),
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            if (_isProcessing)
                              const SizedBox(
                                width: 18,
                                height: 18,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                            else ...[
                              const Icon(Icons.verified),
                              const SizedBox(width: 8),
                            ],
                            if (_isProcessing) const SizedBox(width: 10),
                            Text(
                              _isProcessing
                                  ? (isEn ? 'Validating...' : 'Validando...')
                                  : (isEn ? 'Redeem & Save' : 'Canjear y Guardar'),
                              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 8),
                    if (!_isProcessing)
                      GestureDetector(
                        onTap: _resetScanner,
                        child: Center(
                          child: Text(
                            isEn
                                ? 'Not this spot? Refocus camera'
                                : '¿No es este puesto? Volver a enfocar',
                            style: TextStyle(
                              color: (Theme.of(context).brightness == Brightness.dark ? Colors.white70 : AppTheme.textMedium),
                              fontSize: 12,
                              decoration: TextDecoration.underline,
                            ),
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ),
        ],
      ],
    ),
  );
  }
}
