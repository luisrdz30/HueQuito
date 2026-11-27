import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:hue_quito/models/quito_zones.dart';
import 'package:hue_quito/providers/data_provider.dart';
import 'package:hue_quito/repositories/hueca_repository.dart';
import 'package:hue_quito/repositories/user_repository.dart';
import 'package:hue_quito/services/loyalty_service.dart';
import 'package:hue_quito/theme/theme.dart';

/// Zona de la hueca tal como la usa el álbum de cromos.
String zoneOfHueca(Hueca h) => normalizeQuitoZone(h.sector) ?? normalizeQuitoZone(h.address) ?? 'Centro';

/// Texto que acepta el dueño. Es el mismo que guarda la función autorizarPremioZona.
String zoneRewardConsentText(Hueca h) =>
    'Yo, como responsable de ${h.name.isEmpty ? 'mi hueca' : h.name}, autorizo que mi hueca participe en el '
    'álbum de cromos de la zona ${zoneOfHueca(h)}. Si un comensal completa todos los cromos de esa zona, puede '
    'elegir cualquiera de las huecas participantes para recibir ${UserRepository.zonePrizeStamps} sellos de premio; '
    'si elige mi hueca, los sellos se suman a su tarjeta de mi local y le entregaré el premio de la tarjeta cuando '
    'la complete.';

/// Autorización del premio de zona, arriba del sticker secreto en el perfil del negocio.
/// Sin ella la hueca sale en la app, pero no en el álbum por zona, y su sticker queda desactivado.
class ZoneRewardConsentCard extends ConsumerStatefulWidget {
  final Hueca hueca;
  final bool isOwner;

  const ZoneRewardConsentCard({super.key, required this.hueca, required this.isOwner});

  @override
  ConsumerState<ZoneRewardConsentCard> createState() => _ZoneRewardConsentCardState();
}

class _ZoneRewardConsentCardState extends ConsumerState<ZoneRewardConsentCard> {
  bool _saving = false;
  bool? _local;

  Future<void> _change(bool accepted) async {
    if (!accepted) {
      final ok = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('¿Salir del álbum de cromos?'),
          content: Text(
            'Tu hueca seguirá en HueQuito, pero dejará de salir en el álbum de cromos de ${zoneOfHueca(widget.hueca)} '
            'y su sticker secreto quedará desactivado. Puedes volver a autorizarlo cuando quieras.',
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
            FilledButton(onPressed: () => Navigator.pop(ctx, true), child: const Text('Salir del álbum')),
          ],
        ),
      );
      if (ok != true) return;
    }
    setState(() => _saving = true);
    try {
      await LoyaltyService.setZoneRewardConsent(huecaId: widget.hueca.id, accepted: accepted);
      _local = accepted;
      ref.invalidate(myHuecaProvider);
      ref.invalidate(huecasProvider);
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(
          content: Text(accepted
              ? 'Listo. Tu hueca ya está en el álbum de cromos de ${zoneOfHueca(widget.hueca)}.'
              : 'Tu hueca salió del álbum de cromos.'),
        ));
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(const SnackBar(
          content: Text('No se pudo guardar la autorización. Revisa tu conexión e inténtalo de nuevo.'),
          backgroundColor: Colors.redAccent,
        ));
      }
    }
    if (mounted) setState(() => _saving = false);
  }

  @override
  Widget build(BuildContext context) {
    final h = widget.hueca;
    final accepted = _local ?? h.joinsZoneAlbum;
    final legacy = accepted && !h.zoneRewardConsentSigned && _local == null;
    final color = accepted ? Colors.green.shade700 : Colors.orange.shade800;
    return Container(
      key: const Key('zone_reward_consent'),
      padding: const EdgeInsets.fromLTRB(12, 14, 12, 10),
      decoration: BoxDecoration(
        color: AppTheme.primary.withValues(alpha: 0.05),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppTheme.primary.withValues(alpha: 0.25)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.emoji_events_outlined, color: AppTheme.primary),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'Premio por completar la zona ${zoneOfHueca(h)}',
                  style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _saving
                  ? const Padding(
                      padding: EdgeInsets.all(12),
                      child: SizedBox(width: 22, height: 22, child: CircularProgressIndicator(strokeWidth: 2.5)),
                    )
                  : Checkbox(
                      key: const Key('zone_reward_checkbox'),
                      value: accepted,
                      activeColor: AppTheme.primary,
                      onChanged: widget.isOwner ? (v) => _change(v ?? false) : null,
                    ),
              Expanded(
                child: GestureDetector(
                  onTap: widget.isOwner && !_saving ? () => _change(!accepted) : null,
                  child: Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Text(zoneRewardConsentText(h), style: const TextStyle(fontSize: 13.5, height: 1.4)),
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(
            accepted
                ? (legacy
                    ? 'Tu hueca ya participaba en el álbum antes de esta autorización.'
                    : 'Tu hueca está en el álbum de cromos y tu sticker secreto está activo.')
                : 'Mientras no lo autorices, tu hueca sale en HueQuito, pero no en el álbum de cromos por zona, '
                    'y el sticker secreto queda desactivado.',
            style: TextStyle(fontSize: 12.5, color: color, fontWeight: FontWeight.w600),
          ),
          if (!widget.isOwner)
            const Padding(
              padding: EdgeInsets.only(top: 4),
              child: Text(
                'Solo el dueño de la hueca puede cambiar esta autorización.',
                style: TextStyle(fontSize: 12, color: AppTheme.textMedium),
              ),
            ),
        ],
      ),
    );
  }
}
