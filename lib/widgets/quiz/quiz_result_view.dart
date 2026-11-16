import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hue_quito/models/gastronomic_profile.dart';
import 'package:hue_quito/models/quito_zones.dart';
import 'package:hue_quito/models/user_food_profile.dart';
import 'package:hue_quito/providers/data_provider.dart';
import 'package:hue_quito/repositories/hueca_repository.dart';
import 'package:hue_quito/services/hueca_recommender.dart';
import 'package:hue_quito/theme/theme.dart';
import 'package:share_plus/share_plus.dart';

/// Textos de los atributos del perfil, compartidos entre el resultado y el home.
class FoodProfileLabels {
  FoodProfileLabels._();

  static const _ambiente = {
    'mercado': ['🏪 Mercado', '🏪 Market'],
    'barrio': ['🏠 De barrio', '🏠 Neighborhood'],
    'al_paso': ['🚶 Al paso', '🚶 Grab-and-go'],
    'cafeteria': ['☕ Cafetería', '☕ Café'],
  };

  static const _horario = {
    'desayuno': ['☀️ Desayuno', '☀️ Breakfast'],
    'almuerzo': ['🕛 Almuerzo', '🕛 Lunch'],
    'tarde': ['🍰 Media tarde', '🍰 Afternoon'],
    'noche': ['🌙 Noche', '🌙 Late night'],
  };

  static const _presupuesto = {
    1: ['💵 Económico', '💵 Budget'],
    2: ['💵💵 Normal', '💵💵 Mid-range'],
    3: ['💎 Darse un gusto', '💎 Treat yourself'],
  };

  /// Chips del perfil: 🌶️ Picante 2/3 · 🏪 Mercado · ☀️ Desayuno · 💵 Económico
  static List<String> chips(UserFoodProfile p, bool isEn) {
    final i = isEn ? 1 : 0;
    return [
      if (p.picante != null)
        p.picante == 0
            ? (isEn ? '🙂 No heat' : '🙂 Sin ají')
            : (isEn ? '🌶️ Spicy ${p.picante}/3' : '🌶️ Picante ${p.picante}/3'),
      if (_ambiente[p.ambiente] != null) _ambiente[p.ambiente]![i],
      if (_horario[p.horario] != null) _horario[p.horario]![i],
      if (_presupuesto[p.presupuesto] != null) _presupuesto[p.presupuesto]![i],
    ];
  }

  /// Plato estrella: el que puso el admin o, si no hay, el plato principal de la hueca.
  static String? starDish(Hueca h, bool isEn) {
    if (h.platosEstrella.isNotEmpty) return h.platosEstrella.first;
    return starDishName(h, isEn);
  }

  /// Nombre del plato principal en el idioma pedido. Acepta {es, en}, texto + nameEn y el
  /// formato viejo guardado como texto "{es: ..., en: ...}".
  static String? starDishName(Hueca h, bool isEn) {
    final name = h.mainDish['name'];
    if (name is Map) {
      final v = name[isEn ? 'en' : 'es'] ?? name['es'] ?? name.values.firstOrNull;
      return v?.toString();
    }
    if (isEn && (h.mainDish['nameEn']?.toString().isNotEmpty ?? false)) return h.mainDish['nameEn'].toString();
    final s = name?.toString();
    if (s == null || s.isEmpty) return null;
    final key = isEn ? 'en:' : 'es:';
    for (final k in [key, 'es:']) {
      if (s.contains(k)) return s.split(k)[1].split(RegExp(r',\s*(es|en):|}'))[0].trim();
    }
    return s;
  }

  static String sectorName(String sector, bool isEn) =>
      isEn ? (quitoZoneById(sector)?.nameEn ?? sector) : sector;
}

/// Pantalla de resultado del quiz: perfil, porcentajes, atributos y top 5 de huecas.
class QuizResultView extends ConsumerWidget {
  final UserFoodProfile profile;
  final bool isEn;
  final bool isDark;
  final bool isLoggedIn;
  final VoidCallback onRetake;

  const QuizResultView({
    super.key,
    required this.profile,
    required this.isEn,
    required this.isDark,
    required this.isLoggedIn,
    required this.onRetake,
  });

  Color get _text => isDark ? Colors.white : const Color(0xFF0F172A);
  Color get _soft => isDark ? Colors.white70 : const Color(0xFF475569);
  Color get _cardBg => isDark ? const Color(0xFF1E293B) : Colors.white;
  Color get _border => isDark ? Colors.white12 : const Color(0xFFE2E8F0);

  BoxDecoration get _card => BoxDecoration(
        color: _cardBg,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: _border),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.3 : 0.06),
            blurRadius: 16,
            offset: const Offset(0, 6),
          ),
        ],
      );

  String _shareText(GastronomicProfile main, GastronomicProfile? second, List<HuecaRecommendation> recs) {
    final name = main.name(isEn);
    final soul = second == null ? '' : (isEn ? ' with a ${second.shortEn} soul' : ' con alma de ${second.shortEs}');
    final top = recs.take(3).map((r) => '• ${r.hueca.name}').join('\n');
    final buf = StringBuffer(
      isEn
          ? 'I took the HueQuito food quiz and I\'m $name$soul ${main.emoji}'
          : 'Hice el quiz de HueQuito y me salió $name$soul ${main.emoji}',
    );
    final chips = FoodProfileLabels.chips(profile, isEn);
    if (chips.isNotEmpty) buf.write('\n${chips.join(' · ')}');
    if (top.isNotEmpty) buf.write(isEn ? '\n\nMy top huecas:\n$top' : '\n\nMis huecas para probar:\n$top');
    buf.write(isEn ? '\n\nWhat\'s yours? https://huequito-b091a.web.app' : '\n\n¿Y tú cuál eres? https://huequito-b091a.web.app');
    return buf.toString();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final main = profileById(profile.principal) ?? hueQuitoProfiles.first;
    final second = profileById(profile.secundario);
    final huecasAsync = ref.watch(huecasProvider);
    final recs = huecasAsync.value == null
        ? const <HuecaRecommendation>[]
        : HuecaRecommender.recommend(profile, huecasAsync.value!);

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _profileCard(main, second),
          const SizedBox(height: 16),
          _sharesCard(),
          const SizedBox(height: 24),
          Text(
            isEn ? 'Huecas for you' : 'Huecas para ti',
            style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800, color: _text),
          ),
          const SizedBox(height: 10),
          if (huecasAsync.isLoading && recs.isEmpty)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (recs.isEmpty)
            Text(
              isEn ? 'We couldn\'t load huecas right now.' : 'No pudimos cargar las huecas ahora.',
              style: TextStyle(color: _soft),
            )
          else
            for (var i = 0; i < recs.length; i++) _recommendationTile(context, recs[i], i + 1),
          const SizedBox(height: 20),
          _actions(context, main, second, recs),
        ],
      ),
    );
  }

  Widget _profileCard(GastronomicProfile main, GastronomicProfile? second) {
    final chips = FoodProfileLabels.chips(profile, isEn);
    final sector = profile.sector;
    return Container(
      padding: const EdgeInsets.fromLTRB(20, 24, 20, 20),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: LinearGradient(
          colors: [main.color, Color.lerp(main.color, Colors.black, 0.25)!],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        boxShadow: [
          BoxShadow(color: main.color.withValues(alpha: 0.35), blurRadius: 20, offset: const Offset(0, 8)),
        ],
      ),
      child: Column(
        children: [
          Text(
            isEn ? 'Your Quito food profile' : 'Tu perfil gastronómico',
            style: const TextStyle(color: Colors.white70, fontSize: 13, fontWeight: FontWeight.w600),
          ),
          const SizedBox(height: 8),
          Text(main.emoji, style: const TextStyle(fontSize: 64)),
          const SizedBox(height: 4),
          Text(
            main.name(isEn),
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white, fontSize: 28, fontWeight: FontWeight.w900),
          ),
          if (second != null) ...[
            const SizedBox(height: 2),
            Text(
              isEn ? 'with a ${second.shortEn} soul ${second.emoji}' : 'con alma de ${second.shortEs} ${second.emoji}',
              textAlign: TextAlign.center,
              style: const TextStyle(color: Colors.white, fontSize: 16, fontWeight: FontWeight.w700),
            ),
          ],
          const SizedBox(height: 12),
          Text(
            main.description(isEn),
            textAlign: TextAlign.center,
            style: const TextStyle(color: Colors.white, fontSize: 14, height: 1.45),
          ),
          if (chips.isNotEmpty || (sector != null && sector.isNotEmpty)) ...[
            const SizedBox(height: 16),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              alignment: WrapAlignment.center,
              children: [
                for (final c in chips) _chip(c),
                if (sector != null && sector.isNotEmpty)
                  _chip(sector == 'Todo Quito'
                      ? (isEn ? '📍 All Quito' : '📍 Todo Quito')
                      : '📍 ${FoodProfileLabels.sectorName(sector, isEn)}'),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _chip(String label) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.2),
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: Colors.white38),
        ),
        child: Text(label, style: const TextStyle(color: Colors.white, fontSize: 12.5, fontWeight: FontWeight.w700)),
      );

  Widget _sharesCard() {
    final ordered = [...hueQuitoProfiles]
      ..sort((a, b) => (profile.scores[b.id] ?? 0).compareTo(profile.scores[a.id] ?? 0));
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: _card,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            isEn ? 'Your mix' : 'Tu mezcla',
            style: TextStyle(fontSize: 15, fontWeight: FontWeight.w800, color: _text),
          ),
          const SizedBox(height: 12),
          for (final p in ordered) _shareBar(p, profile.scores[p.id] ?? 0),
        ],
      ),
    );
  }

  Widget _shareBar(GastronomicProfile p, double share) {
    final pct = (share * 100).round();
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Row(
        children: [
          SizedBox(width: 26, child: Text(p.emoji, style: const TextStyle(fontSize: 18))),
          SizedBox(
            width: 92,
            child: Text(
              p.shortName(isEn),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: _text),
            ),
          ),
          Expanded(
            child: TweenAnimationBuilder<double>(
              tween: Tween(begin: 0, end: share),
              duration: const Duration(milliseconds: 700),
              curve: Curves.easeOutCubic,
              builder: (context, v, _) => ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: LinearProgressIndicator(
                  value: v,
                  minHeight: 10,
                  color: p.color,
                  backgroundColor: p.color.withValues(alpha: 0.12),
                ),
              ),
            ),
          ),
          SizedBox(
            width: 44,
            child: Text(
              '$pct %',
              textAlign: TextAlign.right,
              style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w700, color: _soft),
            ),
          ),
        ],
      ),
    );
  }

  Widget _recommendationTile(BuildContext context, HuecaRecommendation r, int rank) {
    final h = r.hueca;
    final dish = FoodProfileLabels.starDish(h, isEn);
    final image = h.images.isNotEmpty ? h.images.first : null;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: () => context.push('/hueca_detail', extra: h),
          child: Ink(
            decoration: _card,
            padding: const EdgeInsets.all(10),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: SizedBox(
                    width: 84,
                    height: 84,
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        Container(
                          color: AppTheme.primary.withValues(alpha: 0.12),
                          alignment: Alignment.center,
                          child: Text(h.mainDish['emoji']?.toString() ?? '🍲', style: const TextStyle(fontSize: 34)),
                        ),
                        if (image != null)
                          Image.network(
                            image,
                            fit: BoxFit.cover,
                            webHtmlElementStrategy: WebHtmlElementStrategy.fallback,
                            errorBuilder: (context, error, stack) => const SizedBox.shrink(),
                          ),
                        Positioned(
                          left: 6,
                          top: 6,
                          child: Container(
                            padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                            decoration: BoxDecoration(
                              color: Colors.black.withValues(alpha: 0.6),
                              borderRadius: BorderRadius.circular(10),
                            ),
                            child: Text('#$rank',
                                style: const TextStyle(color: Colors.white, fontSize: 11, fontWeight: FontWeight.w800)),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        h.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 15.5, fontWeight: FontWeight.w800, color: _text),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        [
                          if (h.sector.isNotEmpty) '📍 ${FoodProfileLabels.sectorName(h.sector, isEn)}',
                          if (h.rating > 0) '⭐ ${h.rating.toStringAsFixed(1)}',
                        ].join('  '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 12, color: _soft),
                      ),
                      if (dish != null) ...[
                        const SizedBox(height: 2),
                        Text(
                          '🍽️ $dish',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600, color: _text),
                        ),
                      ],
                      const SizedBox(height: 6),
                      Text(
                        r.reason(isEn),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 12,
                          fontStyle: FontStyle.italic,
                          fontWeight: FontWeight.w600,
                          color: AppTheme.primary,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _actions(
    BuildContext context,
    GastronomicProfile main,
    GastronomicProfile? second,
    List<HuecaRecommendation> recs,
  ) {
    final outlined = OutlinedButton.styleFrom(
      foregroundColor: _text,
      side: BorderSide(color: _border),
      padding: const EdgeInsets.symmetric(vertical: 14),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SizedBox(
          height: 52,
          child: ElevatedButton.icon(
            onPressed: () => context.go('/mapa_interactivo'),
            icon: const Icon(Icons.map_outlined),
            label: Text(isEn ? 'See them on the map' : 'Ver en el mapa',
                style: const TextStyle(fontSize: 15, fontWeight: FontWeight.bold)),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.primary,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
            ),
          ),
        ),
        const SizedBox(height: 10),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: onRetake,
                icon: const Icon(Icons.refresh, size: 18),
                label: Text(isEn ? 'Retake quiz' : 'Repetir quiz'),
                style: outlined,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: OutlinedButton.icon(
                onPressed: () => SharePlus.instance.share(ShareParams(text: _shareText(main, second, recs))),
                icon: const Icon(Icons.share, size: 18),
                label: Text(isEn ? 'Share profile' : 'Compartir perfil'),
                style: outlined,
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        TextButton(
          onPressed: () => context.go(isLoggedIn ? '/home' : '/login'),
          child: Text(
            isLoggedIn
                ? (isEn ? 'Go to home' : 'Ir al inicio')
                : (isEn ? 'Log in to save your profile' : 'Inicia sesión para guardar tu perfil'),
            style: TextStyle(color: _soft, fontWeight: FontWeight.w600, decoration: TextDecoration.underline),
          ),
        ),
        if (!isLoggedIn)
          TextButton(
            onPressed: () => context.go('/home'),
            child: Text(
              isEn ? 'Or continue as a guest' : 'O sigue como invitado',
              style: TextStyle(color: _soft, fontSize: 13),
            ),
          ),
      ],
    );
  }
}
