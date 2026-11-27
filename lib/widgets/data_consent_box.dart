import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:hue_quito/models/data_consent.dart';
import 'package:hue_quito/theme/theme.dart';

/// Casilla de autorización de datos personales, sin marcar por defecto, con el detalle de
/// cómo se tratan los datos y el enlace a la política de privacidad.
class DataConsentBox extends StatelessWidget {
  final bool value;
  final bool isEn;
  final ValueChanged<bool> onChanged;

  /// Texto y detalle de la casilla. Por defecto, los del formulario de solicitud de hueca.
  final String? text;
  final List<(String, String)>? details;

  const DataConsentBox({
    super.key,
    required this.value,
    required this.isEn,
    required this.onChanged,
    this.text,
    this.details,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final muted = isDark ? Colors.grey.shade400 : Colors.grey.shade700;
    return Container(
      key: const Key('data_consent_box'),
      padding: const EdgeInsets.fromLTRB(8, 10, 14, 8),
      decoration: BoxDecoration(
        color: isDark ? Colors.white.withValues(alpha: 0.04) : Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: value ? AppTheme.primary : Colors.grey.withValues(alpha: 0.35)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            borderRadius: BorderRadius.circular(12),
            onTap: () => onChanged(!value),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Checkbox(
                  key: const Key('data_consent_checkbox'),
                  value: value,
                  activeColor: AppTheme.primary,
                  onChanged: (v) => onChanged(v ?? false),
                ),
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Text(text ?? dataConsentText(isEn: isEn), style: const TextStyle(fontSize: 13.5, height: 1.4)),
                  ),
                ),
              ],
            ),
          ),
          Theme(
            data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
            child: ExpansionTile(
              tilePadding: const EdgeInsets.only(left: 12),
              childrenPadding: const EdgeInsets.fromLTRB(12, 0, 0, 8),
              expandedCrossAxisAlignment: CrossAxisAlignment.start,
              title: Text(
                isEn ? 'How we handle your data' : 'Cómo tratamos tus datos',
                style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: AppTheme.primary),
              ),
              children: [
                for (final (label, detail) in details ?? dataConsentDetails(isEn: isEn))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 6),
                    child: Text.rich(
                      TextSpan(children: [
                        TextSpan(text: '$label: ', style: const TextStyle(fontWeight: FontWeight.w600)),
                        TextSpan(text: detail),
                      ]),
                      style: TextStyle(fontSize: 12.5, height: 1.35, color: muted),
                    ),
                  ),
              ],
            ),
          ),
          TextButton.icon(
            onPressed: () => launchUrl(Uri.parse(privacyPolicyUrl), mode: LaunchMode.externalApplication),
            icon: const Icon(Icons.open_in_new, size: 16),
            label: Text(isEn ? 'Read the full privacy policy' : 'Leer la política de privacidad completa'),
          ),
        ],
      ),
    );
  }
}
