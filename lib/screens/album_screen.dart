import 'package:hue_quito/models/quito_zones.dart';
import 'package:hue_quito/widgets/brand_logo.dart';
import 'package:hue_quito/providers/settings_provider.dart';
import 'package:hue_quito/repositories/user_repository.dart';
import 'package:hue_quito/repositories/hueca_repository.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hue_quito/services/loyalty_service.dart';
import 'package:hue_quito/theme/theme.dart';
import 'package:hue_quito/providers/data_provider.dart';
import 'package:hue_quito/screens/reward_qr_screen.dart';
import 'package:hue_quito/utils/auth_utils.dart';
import 'package:hue_quito/widgets/wallet_button.dart';

class AlbumScreen extends ConsumerStatefulWidget {
  /// Hueca que se abre y se muestra al entrar (desde el historial de Mi QR).
  final String? focusHuecaId;

  /// Cambia en cada toque del historial, para volver a enfocar aunque sea la misma hueca.
  final String? focusNonce;

  const AlbumScreen({super.key, this.focusHuecaId, this.focusNonce});

  @override
  ConsumerState<AlbumScreen> createState() => _AlbumScreenState();
}

class _AlbumScreenState extends ConsumerState<AlbumScreen> {
  int _selectedTab = 0; // 0 for Huecas, 1 for Sectores
  Map<String, dynamic>? _guestGamification;
  final Set<String> _expandedHuecaIds = {};
  final Map<String, GlobalKey> _cardKeys = {};
  String? _pendingScrollId;
  String? _highlightId;

  GlobalKey _cardKey(String huecaId) => _cardKeys.putIfAbsent(huecaId, () => GlobalKey());

  /// Abre la tarjeta de esa hueca, la trae a la vista y la resalta unos segundos.
  void _focusHueca(String huecaId, {bool rebuild = true}) {
    void apply() {
      _selectedTab = 0;
      _expandedHuecaIds.add(huecaId);
      _pendingScrollId = huecaId;
      _highlightId = huecaId;
    }

    rebuild ? setState(apply) : apply();
    Future.delayed(const Duration(seconds: 3), () {
      if (mounted && _highlightId == huecaId) setState(() => _highlightId = null);
    });
  }

  void _scrollToPending() {
    final id = _pendingScrollId;
    final target = id == null ? null : _cardKeys[id]?.currentContext;
    if (target == null) return;
    _pendingScrollId = null;
    Scrollable.ensureVisible(target, duration: const Duration(milliseconds: 450), curve: Curves.easeOutCubic, alignment: 0.05);
  }

  @override
  void didUpdateWidget(covariant AlbumScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    final id = widget.focusHuecaId;
    if (id != null && id.isNotEmpty &&
        (id != oldWidget.focusHuecaId || widget.focusNonce != oldWidget.focusNonce)) {
      _focusHueca(id);
    }
  }

  @override
  void initState() {
    super.initState();
    final focus = widget.focusHuecaId;
    if (focus != null && focus.isNotEmpty) _focusHueca(focus, rebuild: false);
    _loadGuestGamification();
    // Auto-sincronizar datos frescos del usuario al abrir el álbum
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) {
        ref.invalidate(currentUserProvider);
      }
    });
  }

  Future<void> _loadGuestGamification() async {
    final data = await UserRepository.getGuestGamification();
    if (mounted) {
      setState(() {
        _guestGamification = data;
      });
    }
  }

  Future<void> _handleRefresh() async {
    ref.invalidate(currentUserProvider);
    ref.invalidate(huecasProvider);
    await Future.wait([
      ref.read(currentUserProvider.future),
      ref.read(huecasProvider.future),
      _loadGuestGamification(),
    ]);
  }

  int _getUserStampsForHueca(Map<String, dynamic>? stampsMap, String huecaId) {
    if (stampsMap == null) return 0;
    final cleanId = huecaId.trim();
    if (stampsMap.containsKey(cleanId)) {
      return (stampsMap[cleanId] as num?)?.toInt() ?? 0;
    }
    if (stampsMap.containsKey(huecaId)) {
      return (stampsMap[huecaId] as num?)?.toInt() ?? 0;
    }
    for (final entry in stampsMap.entries) {
      if (entry.key.toString().trim() == cleanId) {
        return (entry.value as num?)?.toInt() ?? 0;
      }
    }
    return 0;
  }

  @override
  Widget build(BuildContext context) {
    final userAsync = ref.watch(currentUserProvider);
    final huecasAsync = ref.watch(huecasProvider);
    final lang = ref.watch(settingsProvider).language;

    return Scaffold(
      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
      appBar: AppBar(
        toolbarHeight: 70,
        title: Row(
          children: [
            const HueQuitoLogo(height: 32),
            const SizedBox(width: 12),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
              decoration: BoxDecoration(
                color: AppTheme.chulpiCream.withValues(alpha: 0.35),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppTheme.chulpiCream, width: 0.8),
              ),
              child: Text(
                lang == 'es' ? 'Mi Álbum' : 'My Album',
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  color: Theme.of(context).brightness == Brightness.dark ? Colors.white70 : AppTheme.deepEarthBrown,
                ),
              ),
            ),
          ],
        ),
      ),
      body: RefreshIndicator(
        onRefresh: _handleRefresh,
        child: userAsync.when(
        data: (user) {
          final isGuest = user == null;

          final displayUser = user ?? UserModel(
            uid: 'guest',
            email: '',
            name: lang == 'es' ? 'Invitado' : 'Guest',
            profilePicUrl: 'https://ui-avatars.com/api/?name=Invitado&background=random',
            gamification: _guestGamification ?? {
              'level': 1,
              'points': 0,
              'totalStamps': 0,
              'title': 'Explorador',
              'huecaStamps': <String, dynamic>{},
              'collectedStickers': <dynamic>[],
            },
            preferences: {},
            sectorAlbums: [],
          );

          // Filtrar y calcular sellos exclusivamente de huecas activas y confirmadas
          final allHuecas = huecasAsync.value ?? [];
          final userHuecaStamps = displayUser.gamification['huecaStamps'] is Map
              ? Map<String, dynamic>.from(displayUser.gamification['huecaStamps'])
              : null;

          int totalConfirmedStamps = 0;
          for (final h in allHuecas.where((h) => h.isActive && h.isSectorConfirmed)) {
            totalConfirmedStamps += _getUserStampsForHueca(userHuecaStamps, h.id);
          }

          final int totalStamps = huecasAsync.value != null
              ? totalConfirmedStamps
              : (displayUser.gamification['totalStamps'] ?? 0);

          return Column(
            children: [
              // User Status Section
              Container(
                margin: EdgeInsets.all(16),
                padding: EdgeInsets.all(20),
                decoration: BoxDecoration(
                  gradient: LinearGradient(colors: [AppTheme.primary, AppTheme.primary.withValues(alpha: 0.8)]),
                  borderRadius: BorderRadius.circular(16),
                  boxShadow: [BoxShadow(color: AppTheme.primary.withValues(alpha: 0.3), blurRadius: 12, offset: Offset(0, 6))],
                ),
                child: Row(
                  children: [
                    CircleAvatar(
                      radius: 30,
                      backgroundColor: Theme.of(context).scaffoldBackgroundColor,
                      // Sin foto de perfil se muestra un ícono en vez de una imagen rota
                      backgroundImage: displayUser.profilePicUrl.trim().isNotEmpty
                          ? NetworkImage(displayUser.profilePicUrl)
                          : null,
                      child: displayUser.profilePicUrl.trim().isEmpty
                          ? const Icon(Icons.person, color: AppTheme.primary, size: 30)
                          : null,
                    ),
                    SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(displayUser.name, style: TextStyle(color: Colors.white, fontSize: 18, fontWeight: FontWeight.bold)),
                          Text(displayUser.gamification['title'] ?? (lang == 'es' ? 'Novato' : 'Rookie'), style: TextStyle(color: Colors.white.withValues(alpha: 0.9), fontSize: 14)),
                          SizedBox(height: 8),
                          Row(
                            children: [
                              Icon(Icons.star, color: Colors.amber, size: 16),
                              SizedBox(width: 4),
                              Text(lang == 'es' ? '$totalStamps Sellos Totales' : '$totalStamps Total Stamps', style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold)),
                            ],
                          )
                        ],
                      ),
                    ),
                  ],
                ),
              ),

              if (isGuest)
                Container(
                  margin: const EdgeInsets.fromLTRB(16, 0, 16, 12),
                  padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                  decoration: BoxDecoration(
                    color: Colors.amber.shade50,
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: Colors.amber.shade300),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.phone_android, size: 18, color: Colors.amber.shade900),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          lang == 'es'
                              ? 'Progreso guardado en este celular. Inicia sesión para respaldar en la nube.'
                              : 'Progress saved on this device. Log in to sync to the cloud.',
                          style: TextStyle(
                            fontSize: 11.5,
                            fontWeight: FontWeight.w600,
                            color: Colors.amber.shade900,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),

              // Tabs
              Padding(
                padding: EdgeInsets.symmetric(horizontal: 16),
                child: Row(
                  children: [
                    Expanded(
                      child: GestureDetector(
                        onTap: () => setState(() => _selectedTab = 0),
                        child: Container(
                          padding: EdgeInsets.symmetric(vertical: 12),
                          decoration: BoxDecoration(
                            color: _selectedTab == 0 ? (Theme.of(context).brightness == Brightness.dark ? AppTheme.primary : Colors.white) : (Theme.of(context).brightness == Brightness.dark ? Colors.grey[800] : Colors.grey[200]),
                            borderRadius: BorderRadius.circular(12),
                            boxShadow: _selectedTab == 0 ? [BoxShadow(color: Colors.black.withValues(alpha: 0.05), blurRadius: 4)] : [],
                          ),
                          child: Center(
                            child: Text(lang == 'es' ? 'Cartillas por Hueca' : 'Cards by Spot', style: TextStyle(
                              color: _selectedTab == 0 ? (Theme.of(context).brightness == Brightness.dark ? Colors.white : AppTheme.primary) : (Theme.of(context).brightness == Brightness.dark ? Colors.white70 : AppTheme.textMedium),
                              fontWeight: FontWeight.bold,
                            )),
                          ),
                        ),
                      ),
                    ),
                    SizedBox(width: 12),
                    Expanded(
                      child: GestureDetector(
                        onTap: () => setState(() => _selectedTab = 1),
                        child: Container(
                          padding: EdgeInsets.symmetric(vertical: 12),
                          decoration: BoxDecoration(
                            color: _selectedTab == 1 ? (Theme.of(context).brightness == Brightness.dark ? AppTheme.primary : Colors.white) : (Theme.of(context).brightness == Brightness.dark ? Colors.grey[800] : Colors.grey[200]),
                            borderRadius: BorderRadius.circular(12),
                            boxShadow: _selectedTab == 1 ? [BoxShadow(color: Colors.black.withValues(alpha: 0.05), blurRadius: 4)] : [],
                          ),
                          child: Center(
                            child: Text(lang == 'es' ? 'Cromos por Sector' : 'Stickers by Sector', style: TextStyle(
                              color: _selectedTab == 1 ? (Theme.of(context).brightness == Brightness.dark ? Colors.white : AppTheme.primary) : (Theme.of(context).brightness == Brightness.dark ? Colors.white70 : AppTheme.textMedium),
                              fontWeight: FontWeight.bold,
                            )),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),

              SizedBox(height: 16),

              // Content List
              Expanded(
                child: _selectedTab == 0
                    ? _buildHuecasList(huecasAsync, displayUser, isGuest, lang)
                    : _buildSectorList(huecasAsync, displayUser, isGuest, lang),
              ),
            ],
          );
        },
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (err, stack) => Center(child: Text('Error: $err')),
      )),
    );
  }

  Widget _buildHuecasList(AsyncValue<List<Hueca>> huecasAsync, UserModel user, bool isGuest, String lang) {
    return huecasAsync.when(
      data: (huecas) {
        if (huecas.isEmpty) {
          return SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            child: Container(
              height: 300,
              alignment: Alignment.center,
              child: Text(lang == 'es' ? 'No hay huecas disponibles' : 'No huecas available'),
            ),
          );
        }

        final userStampsMap = user.gamification['huecaStamps'] is Map
            ? Map<String, dynamic>.from(user.gamification['huecaStamps'])
            : null;

        var activeHuecas = huecas.where((Hueca h) {
          // Los sellos de huecas no confirmadas o inactivas no deben salir ni contarse
          if (!h.isSectorConfirmed || !h.isActive) return false;
          return _getUserStampsForHueca(userStampsMap, h.id) > 0;
        }).toList();

        if (activeHuecas.isEmpty) {
          return LayoutBuilder(
            builder: (context, constraints) {
              return SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: constraints.maxHeight),
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 32),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            Icons.loyalty_outlined,
                            size: 64,
                            color: Theme.of(context).brightness == Brightness.dark ? Colors.white24 : Colors.grey[400],
                          ),
                          const SizedBox(height: 16),
                          Text(
                            lang == 'es' ? '¡Tu cartilla está esperando!' : 'Your card is waiting!',
                            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 8),
                          Text(
                            lang == 'es'
                                ? 'Aún no tienes sellos en ninguna hueca.\n¡Visita un local y empieza a coleccionar!'
                                : 'You have no stamps yet in any spot.\nVisit a local and start collecting!',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: Theme.of(context).brightness == Brightness.dark ? Colors.white70 : AppTheme.textMedium,
                              height: 1.4,
                              fontSize: 13,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            },
          );
        }

        if (_pendingScrollId != null) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _scrollToPending();
          });
        }

        // Todas las tarjetas se construyen para poder llevar a cualquiera desde el historial
        return SingleChildScrollView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.only(left: 16, right: 16, bottom: 80),
          child: Column(
            children: [
              for (final hueca in activeHuecas) _huecaItem(hueca, userStampsMap, user, isGuest, lang),
            ],
          ),
        );
      },
      loading: () => Center(child: CircularProgressIndicator()),
      error: (e, s) => Center(child: Text(lang == 'es' ? 'Error cargando cartillas' : 'Error loading cards')),
    );
  }

  Widget _huecaItem(Hueca hueca, Map<String, dynamic>? userStampsMap, UserModel user, bool isGuest, String lang) {
    {
            final currentStamps = _getUserStampsForHueca(userStampsMap, hueca.id);
            int targetStamps = hueca.loyaltyCard['maxStamps'] ?? hueca.loyaltyCard['targetStamps'] ?? 5;
            String reward = '';
            if (hueca.loyaltyCard['rewardText'] is Map) {
              reward = hueca.loyaltyCard['rewardText'][lang]?.toString() ?? hueca.loyaltyCard['rewardText']['es']?.toString() ?? '';
            } else if (hueca.loyaltyCard['rewardText'] != null) {
              reward = hueca.loyaltyCard['rewardText'].toString();
            } else if (hueca.loyaltyCard['reward'] != null) {
              reward = hueca.loyaltyCard['reward'].toString();
            }
            if (reward.isEmpty) {
              reward = lang == 'es' ? 'Recompensa sorpresa' : 'Surprise reward';
            }
            final stampImageUrl = hueca.loyaltyCard['stampImage']?.toString() ??
                (hueca.loyaltyCard['image']?.toString() ?? '');
            final rewardImageUrl = hueca.loyaltyCard['rewardImage']?.toString() ?? '';
            final bool isExpanded = _expandedHuecaIds.contains(hueca.id);

            return _buildHuecaCard(
              key: _cardKey(hueca.id),
              highlighted: _highlightId == hueca.id,
              lang: lang,
              hueca: hueca,
              user: user,
              currentStamps: currentStamps,
              targetStamps: targetStamps,
              reward: reward,
              stampImageUrl: stampImageUrl.isNotEmpty ? stampImageUrl : null,
              rewardImageUrl: rewardImageUrl.isNotEmpty ? rewardImageUrl : null,
              isGuest: isGuest,
              context: context,
              isExpanded: isExpanded,
              onToggleExpand: () {
                setState(() {
                  if (_expandedHuecaIds.contains(hueca.id)) {
                    _expandedHuecaIds.remove(hueca.id);
                  } else {
                    _expandedHuecaIds.add(hueca.id);
                  }
                });
              },
            );
    }
  }

  Widget _buildHuecaCard({
    Key? key,
    bool highlighted = false,
    required String lang,
    required Hueca hueca,
    required UserModel user,
    required int currentStamps,
    required int targetStamps,
    required String reward,
    String? stampImageUrl,
    String? rewardImageUrl,
    required bool isGuest,
    required BuildContext context,
    required bool isExpanded,
    required VoidCallback onToggleExpand,
  }) {
    final bool isCompleted = currentStamps >= targetStamps;
    final int cardStampsFilled = isCompleted ? targetStamps : currentStamps;
    final int extraStamps = isCompleted ? (currentStamps - targetStamps) : 0;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    // Cuando son más de 5 sellos (ej. 10), se distribuyen en 2 filas limpias
    final int columns = targetStamps <= 5
        ? targetStamps
        : ((targetStamps % 2 == 0) ? (targetStamps ~/ 2) : ((targetStamps + 1) ~/ 2));

    final double progressRatio = targetStamps > 0 ? (currentStamps / targetStamps).clamp(0.0, 1.0) : 0.0;

    return AnimatedContainer(
      key: key,
      duration: const Duration(milliseconds: 300),
      margin: const EdgeInsets.only(bottom: 14),
      decoration: BoxDecoration(
        color: Theme.of(context).cardColor,
        borderRadius: BorderRadius.circular(16),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.25 : 0.05),
            blurRadius: 10,
            offset: const Offset(0, 3),
          ),
        ],
        border: Border.all(
          color: highlighted
              ? AppTheme.primary
              : isCompleted
              ? AppTheme.accentGreen.withValues(alpha: 0.5)
              : (isExpanded
                  ? AppTheme.primary.withValues(alpha: 0.35)
                  : (isDark ? Colors.white12 : Colors.grey.shade200)),
          width: highlighted ? 2.5 : (isCompleted || isExpanded ? 1.5 : 1.0),
        ),
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onToggleExpand,
          borderRadius: BorderRadius.circular(16),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Cabecera compacta siempre visible con nombre, sector y estado
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: isCompleted
                            ? AppTheme.accentGreen.withValues(alpha: 0.15)
                            : AppTheme.primary.withValues(alpha: 0.12),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(
                        isCompleted ? Icons.check_circle : Icons.restaurant,
                        color: isCompleted ? AppTheme.accentGreen : AppTheme.primary,
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            hueca.name,
                            style: const TextStyle(
                              fontWeight: FontWeight.bold,
                              fontSize: 15.5,
                            ),
                          ),
                          if (hueca.sector.isNotEmpty) ...[
                            const SizedBox(height: 2),
                            Text(
                              hueca.sector,
                              style: TextStyle(
                                fontSize: 11.5,
                                color: isDark ? Colors.white54 : AppTheme.textMedium,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      decoration: BoxDecoration(
                        color: isCompleted ? AppTheme.accentGreen.withValues(alpha: 0.18) : AppTheme.secondary.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        isCompleted
                            ? (extraStamps > 0
                                ? (lang == 'es' ? '¡Completa! (+$extraStamps)' : 'Full! (+$extraStamps)')
                                : (lang == 'es' ? '¡Completado!' : 'Completed!'))
                            : (lang == 'es' ? '$currentStamps/$targetStamps Sellos' : '$currentStamps/$targetStamps Stamps'),
                        style: TextStyle(
                          color: isCompleted ? Colors.green[800] : AppTheme.secondary,
                          fontWeight: FontWeight.bold,
                          fontSize: 11.5,
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    Icon(
                      isExpanded ? Icons.keyboard_arrow_up_rounded : Icons.keyboard_arrow_down_rounded,
                      color: isDark ? Colors.white60 : Colors.grey[600],
                      size: 24,
                    ),
                  ],
                ),

                // Barra de progreso compacta cuando está contraído
                if (!isExpanded) ...[
                  const SizedBox(height: 10),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(6),
                    child: LinearProgressIndicator(
                      value: progressRatio,
                      minHeight: 5,
                      backgroundColor: isDark ? Colors.white12 : Colors.grey[200],
                      valueColor: AlwaysStoppedAnimation<Color>(
                        isCompleted ? AppTheme.accentGreen : AppTheme.primary,
                      ),
                    ),
                  ),
                ],

                // Contenido desplegable (Cromos en 2 filas, recompensas y botón de canje)
                if (isExpanded) ...[
                  const SizedBox(height: 14),
                  Divider(
                    height: 1,
                    color: isDark ? Colors.white12 : Colors.grey[200],
                  ),
                  const SizedBox(height: 14),

                  // Cuadrícula de sellos (organizados en 2 filas cuando son > 5)
                  GridView.builder(
                    shrinkWrap: true,
                    physics: const NeverScrollableScrollPhysics(),
                    itemCount: targetStamps,
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: columns,
                      mainAxisSpacing: 10,
                      crossAxisSpacing: 10,
                      childAspectRatio: 1.0,
                    ),
                    itemBuilder: (context, index) {
                      final bool isStamped = index < cardStampsFilled;
                      final int stampNumber = index + 1;
                      return Container(
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          color: isStamped
                              ? AppTheme.primary.withValues(alpha: 0.12)
                              : (isDark ? Colors.grey[850] : Colors.grey[100]),
                          border: Border.all(
                            color: isStamped
                                ? AppTheme.primary
                                : (isDark ? Colors.grey[700]! : Colors.grey[300]!),
                            width: isStamped ? 2.2 : 1.5,
                          ),
                          boxShadow: isStamped
                              ? [
                                  BoxShadow(
                                    color: AppTheme.primary.withValues(alpha: 0.25),
                                    blurRadius: 4,
                                    offset: const Offset(0, 2),
                                  )
                                ]
                              : null,
                        ),
                        child: Center(
                          child: isStamped
                              ? ((stampImageUrl != null && stampImageUrl.isNotEmpty)
                                  ? ClipOval(
                                      child: Image.network(webHtmlElementStrategy: WebHtmlElementStrategy.fallback, 
                                        stampImageUrl,
                                        width: 36,
                                        height: 36,
                                        fit: BoxFit.cover,
                                        errorBuilder: (_, _, _) => const Icon(
                                          Icons.check_circle,
                                          color: AppTheme.primary,
                                          size: 26,
                                        ),
                                      ),
                                    )
                                  : const Icon(
                                      Icons.check_circle,
                                      color: AppTheme.primary,
                                      size: 26,
                                    ))
                              : Text(
                                  '$stampNumber',
                                  style: TextStyle(
                                    fontSize: 13,
                                    fontWeight: FontWeight.bold,
                                    color: isDark ? Colors.grey[500] : Colors.grey[400],
                                  ),
                                ),
                        ),
                      );
                    },
                  ),

                  // Indicador de sellos guardados de más
                  if (extraStamps > 0) ...[
                    const SizedBox(height: 14),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                      decoration: BoxDecoration(
                        color: isDark ? Colors.amber.withValues(alpha: 0.12) : const Color(0xFFFFF9E6),
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: isDark ? Colors.amber.shade700 : Colors.amber.shade400,
                          width: 1.2,
                        ),
                      ),
                      child: Row(
                        children: [
                          Container(
                            padding: const EdgeInsets.all(6),
                            decoration: BoxDecoration(
                              color: Colors.amber.shade100,
                              shape: BoxShape.circle,
                            ),
                            child: Icon(Icons.archive_outlined, color: Colors.amber.shade900, size: 18),
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Row(
                                  children: [
                                    Text(
                                      lang == 'es'
                                          ? '+$extraStamps ${extraStamps == 1 ? "sello guardado" : "sellos guardados"} de más'
                                          : '+$extraStamps extra ${extraStamps == 1 ? "stamp" : "stamps"} stored',
                                      style: TextStyle(
                                        fontWeight: FontWeight.bold,
                                        fontSize: 12.5,
                                        color: isDark ? Colors.amber.shade300 : Colors.amber.shade900,
                                      ),
                                    ),
                                    const SizedBox(width: 6),
                                    Container(
                                      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
                                      decoration: BoxDecoration(
                                        color: Colors.amber.shade700,
                                        borderRadius: BorderRadius.circular(6),
                                      ),
                                      child: Text(
                                        lang == 'es' ? 'SEGURO' : 'SAFE',
                                        style: const TextStyle(color: Colors.white, fontSize: 9, fontWeight: FontWeight.bold),
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: 2),
                                Text(
                                  lang == 'es'
                                      ? 'Al reclamar tu premio, estos $extraStamps ${extraStamps == 1 ? "sello no se perderá y quedará" : "sellos no se perderán y quedarán"} en tu siguiente cartilla.'
                                      : 'Upon claiming, your $extraStamps extra ${extraStamps == 1 ? "stamp" : "stamps"} will be preserved in your next card.',
                                  style: TextStyle(
                                    fontSize: 11,
                                    color: isDark ? Colors.white70 : Colors.black87,
                                    height: 1.3,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],

                  const SizedBox(height: 14),
                  Row(
                    children: [
                      if (rewardImageUrl != null && rewardImageUrl.isNotEmpty) ...[
                        ClipRRect(
                          borderRadius: BorderRadius.circular(6),
                          child: Image.network(webHtmlElementStrategy: WebHtmlElementStrategy.fallback, 
                            rewardImageUrl,
                            width: 24,
                            height: 24,
                            fit: BoxFit.cover,
                            errorBuilder: (_, _, _) => const Icon(Icons.card_giftcard, size: 18, color: AppTheme.accentRed),
                          ),
                        ),
                        const SizedBox(width: 8),
                      ] else ...[
                        const Icon(Icons.card_giftcard, size: 18, color: AppTheme.accentRed),
                        const SizedBox(width: 8),
                      ],
                      Expanded(
                        child: Text(
                          lang == 'es' ? 'Recompensa: $reward' : 'Reward: $reward',
                          style: TextStyle(
                            color: isDark ? Colors.white70 : AppTheme.textMedium,
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ],
                  ),

                  // Botón de Reclamar Recompensa
                  if (isCompleted) ...[
                    const SizedBox(height: 14),
                    SizedBox(
                      width: double.infinity,
                      height: 44,
                      child: ElevatedButton.icon(
                        onPressed: () {
                          if (!AuthUtils.checkAuthAndPrompt(context)) return;
                          _showClaimRewardDialog(
                          hueca: hueca,
                          user: user,
                          isGuest: isGuest,
                          currentStamps: currentStamps,
                          targetStamps: targetStamps,
                          extraStamps: extraStamps,
                          reward: reward,
                          rewardImageUrl: rewardImageUrl,
                          lang: lang,
                        );
                        },
                        icon: const Icon(Icons.celebration, size: 18),
                        label: Text(
                          lang == 'es' ? 'Reclamar premio' : 'Claim reward',
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13.5),
                        ),
                        style: ElevatedButton.styleFrom(
                          backgroundColor: AppTheme.accentGreen,
                          foregroundColor: Colors.white,
                          elevation: 2,
                          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                        ),
                      ),
                    ),
                  ],

                  // La misma tarjeta, guardada en Google Wallet
                  if (!isGuest && WalletButton.available) ...[
                    const SizedBox(height: 12),
                    Center(child: WalletButton(huecaId: hueca.id, isEn: lang == 'en')),
                  ],
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// Diálogo interactivo para reclamar el premio y preservar los sellos de más
  Future<void> _showClaimRewardDialog({
    required Hueca hueca,
    required UserModel user,
    required bool isGuest,
    required int currentStamps,
    required int targetStamps,
    required int extraStamps,
    required String reward,
    String? rewardImageUrl,
    required String lang,
  }) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        title: Row(
          children: [
            const Icon(Icons.stars, color: Colors.amber, size: 28),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                lang == 'es' ? '¡Reclamar premio!' : 'Claim Reward!',
                style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
              ),
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              hueca.name,
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
            ),
            const SizedBox(height: 8),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppTheme.primary.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Row(
                children: [
                  if (rewardImageUrl != null && rewardImageUrl.isNotEmpty)
                    ClipRRect(
                      borderRadius: BorderRadius.circular(8),
                      child: Image.network(webHtmlElementStrategy: WebHtmlElementStrategy.fallback, 
                        rewardImageUrl,
                        width: 44,
                        height: 44,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) => const Icon(Icons.card_giftcard, size: 30, color: AppTheme.primary),
                      ),
                    )
                  else
                    const Icon(Icons.card_giftcard, size: 36, color: AppTheme.primary),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          lang == 'es' ? 'Premio a recibir:' : 'Reward to claim:',
                          style: const TextStyle(fontSize: 11, color: Colors.grey),
                        ),
                        Text(
                          reward,
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: Colors.green.shade50,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: Colors.green.shade300),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    lang == 'es' ? 'Detalle de sellos:' : 'Stamps breakdown:',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 12, color: Colors.green.shade900),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    lang == 'es'
                        ? '• Sellos a canjear: $targetStamps'
                        : '• Redeemed stamps: $targetStamps stamps',
                    style: TextStyle(fontSize: 11.5, color: Colors.green.shade900),
                  ),
                  Text(
                    lang == 'es'
                        ? '• Sellos que conservas: $extraStamps'
                        : '• Retained stamps: $extraStamps stamps',
                    style: TextStyle(fontWeight: FontWeight.bold, fontSize: 11.5, color: Colors.green.shade900),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            Text(
              lang == 'es'
                  ? 'Te mostraremos un QR para que el local lo escanee. Los sellos se descuentan solo cuando te entreguen el premio.'
                  : 'We\'ll show you a QR for the place to scan. Stamps are deducted only when you get your reward.',
              style: const TextStyle(fontSize: 11, color: Colors.grey),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(false),
            child: Text(lang == 'es' ? 'Cancelar' : 'Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(ctx).pop(true),
            style: ElevatedButton.styleFrom(
              backgroundColor: AppTheme.accentGreen,
              foregroundColor: Colors.white,
              shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
            ),
            child: Text(lang == 'es' ? 'Generar QR' : 'Create QR'),
          ),
        ],
      ),
    );

    if (confirmed == true && mounted) {
      // Los sellos se descuentan cuando el negocio escanea el QR y confirma la entrega
      await Navigator.of(context).push(MaterialPageRoute(
        builder: (_) => RewardQrScreen(
          hueca: hueca,
          user: user,
          reward: reward,
          targetStamps: targetStamps,
          lang: lang,
        ),
      ));
      if (mounted) ref.invalidate(currentUserProvider);
    }
  }

  bool _isHuecaStickerUnlocked(Hueca h, UserModel user, bool isGuest) {
    // Si la hueca no está confirmada o está inactiva, no debe desbloquearse ni contarse
    if (!h.isSectorConfirmed || !h.isActive) return false;
    final collected = List<String>.from(user.gamification['collectedStickers'] ?? []);
    final stickerId = h.secretSticker['id']?.toString() ?? '';
    final matrizKey = '${h.id}_matriz';
    if (collected.contains(h.id) ||
        collected.contains(matrizKey) ||
        (stickerId.isNotEmpty && collected.contains(stickerId))) {
      return true;
    }
    for (final b in h.branches) {
      if (collected.contains('${h.id}_${b.id}')) return true;
      if (b.secretSticker != null) {
        final bStickerId = b.secretSticker!['id']?.toString() ?? '';
        if (bStickerId.isNotEmpty && collected.contains(bStickerId)) return true;
      }
    }
    return false;
  }

  String _extractStickerImageUrl(dynamic rawImage) {
    if (rawImage == null) return '';
    if (rawImage is Map) {
      return rawImage['es']?.toString().trim() ??
          rawImage['en']?.toString().trim() ??
          rawImage.values.firstOrNull?.toString().trim() ??
          '';
    }
    return rawImage.toString().trim();
  }

  String _getSectorStickerName(Hueca h, String lang) {
    final s = h.secretSticker;
    if (s['name'] is Map) {
      final n = s['name'][lang]?.toString() ?? s['name']['es']?.toString();
      if (n != null && n.trim().isNotEmpty) return n.trim();
    } else if (s['name'] != null && s['name'].toString().trim().isNotEmpty) {
      return s['name'].toString().trim();
    }
    for (final b in h.branches) {
      final bs = b.secretSticker;
      if (bs != null) {
        if (bs['name'] is Map) {
          final n = bs['name'][lang]?.toString() ?? bs['name']['es']?.toString();
          if (n != null && n.trim().isNotEmpty) return n.trim();
        } else if (bs['name'] != null && bs['name'].toString().trim().isNotEmpty) {
          return bs['name'].toString().trim();
        }
      }
    }
    return lang == 'es' ? 'Cromo de ${h.name}' : '${h.name} Sticker';
  }

  String _getSectorStickerImage(Hueca h, [UserModel? user]) {
    // Si el usuario desbloqueó el cromo de una sucursal específica con su propia foto, priorizarla
    if (user != null) {
      final collected = List<String>.from(user.gamification['collectedStickers'] ?? []);
      for (final b in h.branches) {
        final bs = b.secretSticker;
        if (bs != null) {
          final bStickerId = bs['id']?.toString() ?? '';
          if (collected.contains('${h.id}_${b.id}') || (bStickerId.isNotEmpty && collected.contains(bStickerId))) {
            final bImg = _extractStickerImageUrl(bs['image'] ?? bs['imageUrl']);
            if (bImg.isNotEmpty) return bImg;
          }
        }
      }
    }

    final s = h.secretSticker;
    final img = _extractStickerImageUrl(s['image'] ?? s['imageUrl']);
    if (img.isNotEmpty) return img;

    for (final b in h.branches) {
      final bs = b.secretSticker;
      if (bs != null) {
        final bImg = _extractStickerImageUrl(bs['image'] ?? bs['imageUrl']);
        if (bImg.isNotEmpty) return bImg;
      }
    }
    return '';
  }

  Widget _buildSectorList(AsyncValue<List<Hueca>> huecasAsync, UserModel user, bool isGuest, String lang) {
    return huecasAsync.when(
      data: (huecas) {
        if (huecas.isEmpty) {
          return Center(child: Text(lang == 'es' ? 'No hay huecas disponibles' : 'No huecas available'));
        }

        // Agrupar las huecas por sector: confirmadas por el admin, activas y con el premio de
        // zona autorizado por el dueño (las demás salen en la app, pero no en el álbum)
        final Map<String, List<Hueca>> sectorsMap = {};
        for (final h in huecas) {
          if (!h.isSectorConfirmed || !h.isActive || !h.joinsZoneAlbum) continue;
          final sectorName = normalizeQuitoZone(h.sector) ?? normalizeQuitoZone(h.address) ?? 'Centro';
          sectorsMap.putIfAbsent(sectorName, () => []).add(h);
        }

        final sortedSectorNames = quitoZoneIds.where(sectorsMap.containsKey).toList();

        if (sortedSectorNames.isEmpty) {
          return LayoutBuilder(
            builder: (context, constraints) {
              return SingleChildScrollView(
                physics: const AlwaysScrollableScrollPhysics(),
                child: ConstrainedBox(
                  constraints: BoxConstraints(minHeight: constraints.maxHeight),
                  child: Center(
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 32),
                      child: Column(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Icon(
                            Icons.map_outlined,
                            size: 64,
                            color: Theme.of(context).brightness == Brightness.dark ? Colors.white24 : Colors.grey[400],
                          ),
                          const SizedBox(height: 16),
                          Text(
                            lang == 'es' ? 'Sin cromos por sector' : 'No sector stickers yet',
                            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
                            textAlign: TextAlign.center,
                          ),
                          const SizedBox(height: 8),
                          Text(
                            lang == 'es'
                                ? 'Aún no tienes cromos por sector.\n¡Explora diferentes zonas de Quito para desbloquearlos!'
                                : 'You have no stickers by sector yet.\nExplore different zones of Quito to unlock them!',
                            textAlign: TextAlign.center,
                            style: TextStyle(
                              color: Theme.of(context).brightness == Brightness.dark ? Colors.white70 : AppTheme.textMedium,
                              height: 1.4,
                              fontSize: 13,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              );
            },
          );
        }

        return ListView.builder(
          padding: const EdgeInsets.only(left: 16, right: 16, bottom: 80),
          itemCount: sortedSectorNames.length,
          itemBuilder: (context, index) {
            final sectorName = sortedSectorNames[index];
            final huecasInSector = sectorsMap[sectorName]!;
            final totalStickers = huecasInSector.length;
            final unlockedCount = huecasInSector.where((h) => _isHuecaStickerUnlocked(h, user, isGuest)).length;
            final isCompleted = unlockedCount >= totalStickers && totalStickers > 0;

            return _buildSectorCard(
              lang: lang,
              sectorName: sectorName,
              stickersCount: unlockedCount,
              totalStickers: totalStickers,
              isCompleted: isCompleted,
              huecasInSector: huecasInSector,
              user: user,
              isGuest: isGuest,
            );
          },
        );
      },
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, s) => Center(child: Text(lang == 'es' ? 'Error cargando sectores' : 'Error loading sectors')),
    );
  }

  Widget _buildSectorCard({
    required String lang,
    required String sectorName,
    required int stickersCount,
    required int totalStickers,
    required bool isCompleted,
    required List<Hueca> huecasInSector,
    required UserModel user,
    required bool isGuest,
  }) {
    double progress = totalStickers > 0 ? (stickersCount / totalStickers) : 0.0;
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return InkWell(
      borderRadius: BorderRadius.circular(16),
      onTap: () => _showSectorStickersModal(
        sectorName: sectorName,
        huecas: huecasInSector,
        user: user,
        isGuest: isGuest,
        lang: lang,
      ),
      child: Container(
        margin: const EdgeInsets.only(bottom: 16),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: Theme.of(context).cardColor,
          borderRadius: BorderRadius.circular(16),
          boxShadow: [BoxShadow(color: Colors.black.withValues(alpha: 0.05), blurRadius: 10)],
          border: isCompleted ? Border.all(color: AppTheme.accentGreen.withValues(alpha: 0.4), width: 1.5) : null,
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(8),
                      decoration: BoxDecoration(
                        color: isCompleted ? AppTheme.accentGreen.withValues(alpha: 0.12) : AppTheme.primary.withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: Icon(
                        isCompleted ? Icons.verified : Icons.map_rounded,
                        color: isCompleted ? AppTheme.accentGreen : AppTheme.primary,
                        size: 20,
                      ),
                    ),
                    const SizedBox(width: 10),
                    Text(sectorName, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16)),
                  ],
                ),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(
                    color: isCompleted ? AppTheme.accentGreen.withValues(alpha: 0.15) : (isDark ? Colors.white10 : Colors.grey.shade100),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        isCompleted
                            ? (lang == 'es' ? '¡Completo!' : 'Completed!')
                            : '$stickersCount / $totalStickers',
                        style: TextStyle(
                          color: isCompleted ? Colors.green.shade800 : (isDark ? Colors.white70 : AppTheme.textMedium),
                          fontWeight: FontWeight.bold,
                          fontSize: 12,
                        ),
                      ),
                      const SizedBox(width: 4),
                      Icon(Icons.chevron_right, size: 16, color: isDark ? Colors.white54 : Colors.grey),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  lang == 'es'
                      ? '$stickersCount de $totalStickers cromos desbloqueados'
                      : '$stickersCount of $totalStickers stickers unlocked',
                  style: TextStyle(
                    color: (isDark ? Colors.white70 : AppTheme.textMedium),
                    fontSize: 12,
                  ),
                ),
                Text(
                  '${(progress * 100).toInt()}%',
                  style: TextStyle(fontWeight: FontWeight.bold, color: isCompleted ? AppTheme.accentGreen : AppTheme.primary),
                ),
              ],
            ),
            const SizedBox(height: 8),
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: LinearProgressIndicator(
                value: progress,
                minHeight: 8,
                backgroundColor: (isDark ? Colors.grey[800] : Colors.grey[200]),
                valueColor: AlwaysStoppedAnimation<Color>(isCompleted ? AppTheme.accentGreen : AppTheme.primary),
              ),
            ),
            if (isCompleted && !isGuest) ...[
              const SizedBox(height: 12),
              _buildZonePrize(lang: lang, sectorName: sectorName, huecas: huecasInSector, user: user),
            ],
          ],
        ),
      ),
    );
  }

  /// Premio por completar la zona: botón para reclamarlo o a qué hueca se le asignó
  Widget _buildZonePrize({
    required String lang,
    required String sectorName,
    required List<Hueca> huecas,
    required UserModel user,
  }) {
    final isEs = lang == 'es';
    final prizes = user.gamification['zonePrizes'];
    final claimed = prizes is Map ? prizes[sectorName] : null;
    if (claimed is Map) {
      final hueca = huecas.where((h) => h.id == claimed['huecaId']).firstOrNull;
      return Row(
        children: [
          const Icon(Icons.card_giftcard, color: AppTheme.accentGreen, size: 18),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              isEs
                  ? 'Premio reclamado: ${UserRepository.zonePrizeStamps} sellos en ${hueca?.name ?? 'tu hueca'}'
                  : 'Prize claimed: ${UserRepository.zonePrizeStamps} stamps at ${hueca?.name ?? 'your hueca'}',
              style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
            ),
          ),
        ],
      );
    }
    return SizedBox(
      width: double.infinity,
      child: ElevatedButton.icon(
        style: ElevatedButton.styleFrom(
          backgroundColor: AppTheme.accentGreen,
          foregroundColor: Colors.white,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
        icon: const Icon(Icons.card_giftcard, size: 18),
        label: Text(isEs
            ? 'Reclamar ${UserRepository.zonePrizeStamps} sellos de premio'
            : 'Claim ${UserRepository.zonePrizeStamps} prize stamps'),
        onPressed: () => _chooseZonePrizeHueca(lang: lang, sectorName: sectorName, huecas: huecas, user: user),
      ),
    );
  }

  Future<void> _chooseZonePrizeHueca({
    required String lang,
    required String sectorName,
    required List<Hueca> huecas,
    required UserModel user,
  }) async {
    final isEs = lang == 'es';
    final hueca = await showModalBottomSheet<Hueca>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.of(ctx).size.height * 0.7),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 20, 20, 8),
                child: Text(
                  isEs
                      ? '¡Completaste $sectorName! ¿En qué hueca quieres tus ${UserRepository.zonePrizeStamps} sellos?'
                      : 'You completed $sectorName! Which hueca gets your ${UserRepository.zonePrizeStamps} stamps?',
                  style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold),
                ),
              ),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: huecas
                      .map((h) => ListTile(
                            leading: const Icon(Icons.storefront, color: AppTheme.primary),
                            title: Text(h.name),
                            trailing: const Icon(Icons.chevron_right),
                            onTap: () => Navigator.pop(ctx, h),
                          ))
                      .toList(),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    if (hueca == null || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await LoyaltyService.claimZonePrize(sector: sectorName, huecaId: hueca.id);
      ref.invalidate(currentUserProvider);
      messenger.showSnackBar(SnackBar(
        content: Text(isEs
            ? '🎉 ¡${UserRepository.zonePrizeStamps} sellos agregados a tu cartilla de ${hueca.name}!'
            : '🎉 ${UserRepository.zonePrizeStamps} stamps added to your ${hueca.name} card!'),
        backgroundColor: AppTheme.accentGreen,
      ));
    } catch (e) {
      messenger.showSnackBar(SnackBar(
        content: Text(isEs ? 'No se pudo reclamar el premio: $e' : 'Could not claim the prize: $e'),
        backgroundColor: Colors.redAccent,
      ));
    }
  }

  void _showSectorStickersModal({
    required String sectorName,
    required List<Hueca> huecas,
    required UserModel user,
    required bool isGuest,
    required String lang,
  }) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final totalStickers = huecas.length;
    final unlockedHuecas = huecas.where((h) => _isHuecaStickerUnlocked(h, user, isGuest)).toList();
    final unlockedCount = unlockedHuecas.length;

    showModalBottomSheet(
      context: context,
      isScrollControlled: true,
      backgroundColor: Colors.transparent,
      builder: (ctx) {
        return Container(
          height: MediaQuery.of(context).size.height * 0.8,
          decoration: BoxDecoration(
            color: Theme.of(context).scaffoldBackgroundColor,
            borderRadius: const BorderRadius.vertical(top: Radius.circular(24)),
          ),
          padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Center(
                child: Container(
                  width: 48,
                  height: 5,
                  decoration: BoxDecoration(
                    color: Colors.grey.shade400,
                    borderRadius: BorderRadius.circular(10),
                  ),
                ),
              ),
              const SizedBox(height: 16),
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                      color: AppTheme.primary.withValues(alpha: 0.12),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(Icons.collections_bookmark, color: AppTheme.primary, size: 24),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          lang == 'es' ? 'Cromos de $sectorName' : '$sectorName Stickers',
                          style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
                        ),
                        Text(
                          lang == 'es'
                              ? '$unlockedCount de $totalStickers cromos coleccionados'
                              : '$unlockedCount of $totalStickers collected',
                          style: TextStyle(
                            color: isDark ? Colors.white70 : AppTheme.textMedium,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),
              Expanded(
                child: GridView.builder(
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 2,
                    crossAxisSpacing: 12,
                    mainAxisSpacing: 12,
                    childAspectRatio: 0.82,
                  ),
                  itemCount: huecas.length,
                  itemBuilder: (context, index) {
                    final hueca = huecas[index];
                    final isUnlocked = _isHuecaStickerUnlocked(hueca, user, isGuest);
                    final stickerName = _getSectorStickerName(hueca, lang);
                    final stickerImg = _getSectorStickerImage(hueca, user);

                    return InkWell(
                      borderRadius: BorderRadius.circular(16),
                      onTap: () {
                        Navigator.pop(ctx);
                        context.push('/hueca_detail', extra: hueca);
                      },
                      child: Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: Theme.of(context).cardColor,
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: isUnlocked ? Colors.amber.shade400 : (isDark ? Colors.white12 : Colors.grey.shade300),
                            width: isUnlocked ? 2 : 1,
                          ),
                          boxShadow: [
                            BoxShadow(
                              color: Colors.black.withValues(alpha: isUnlocked ? 0.08 : 0.02),
                              blurRadius: 6,
                              offset: const Offset(0, 2),
                            ),
                          ],
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            Expanded(
                              child: Stack(
                                alignment: Alignment.center,
                                children: [
                                  if (isUnlocked && stickerImg.isNotEmpty)
                                    ClipRRect(
                                      borderRadius: BorderRadius.circular(12),
                                      child: Image.network(webHtmlElementStrategy: WebHtmlElementStrategy.fallback, 
                                        stickerImg,
                                        fit: BoxFit.cover,
                                        width: double.infinity,
                                        errorBuilder: (_, _, _) => Container(
                                          color: Colors.amber.shade50,
                                          child: Icon(Icons.star, color: Colors.amber.shade700, size: 40),
                                        ),
                                      ),
                                    )
                                  else
                                    Container(
                                      decoration: BoxDecoration(
                                        color: isDark ? Colors.white.withValues(alpha: 0.05) : Colors.grey.shade100,
                                        borderRadius: BorderRadius.circular(12),
                                      ),
                                      child: Center(
                                        child: Icon(
                                          isUnlocked ? Icons.star : Icons.lock_outline,
                                          size: 40,
                                          color: isUnlocked ? Colors.amber : (isDark ? Colors.white24 : Colors.grey.shade400),
                                        ),
                                      ),
                                    ),
                                  if (isUnlocked)
                                    Positioned(
                                      top: 4,
                                      right: 4,
                                      child: Container(
                                        padding: const EdgeInsets.all(3),
                                        decoration: const BoxDecoration(
                                          color: Colors.green,
                                          shape: BoxShape.circle,
                                        ),
                                        child: const Icon(Icons.check, size: 12, color: Colors.white),
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              isUnlocked ? stickerName : (lang == 'es' ? 'Cromo Misterioso' : 'Mystery Sticker'),
                              style: TextStyle(
                                fontWeight: FontWeight.bold,
                                fontSize: 12,
                                color: isUnlocked ? null : (isDark ? Colors.white54 : Colors.grey.shade600),
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                            ),
                            const SizedBox(height: 2),
                            Text(
                              isUnlocked
                                  ? hueca.name
                                  : (lang == 'es' ? 'Visita ${hueca.name}' : 'Visit ${hueca.name}'),
                              style: TextStyle(
                                fontSize: 10,
                                color: isDark ? Colors.white38 : AppTheme.textMedium,
                              ),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              textAlign: TextAlign.center,
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
