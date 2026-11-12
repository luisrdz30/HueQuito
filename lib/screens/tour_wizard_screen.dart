import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:hue_quito/theme/theme.dart';
import 'package:hue_quito/providers/data_provider.dart';
import 'package:hue_quito/providers/settings_provider.dart';
import 'package:hue_quito/repositories/hueca_repository.dart';
import 'package:hue_quito/repositories/route_repository.dart';
import 'package:hue_quito/utils/tour_distance_helper.dart';
import 'package:hue_quito/utils/back_navigation.dart';

class TourWizardScreen extends ConsumerStatefulWidget {
  const TourWizardScreen({super.key});

  @override
  ConsumerState<TourWizardScreen> createState() => _TourWizardScreenState();
}

class _TourWizardScreenState extends ConsumerState<TourWizardScreen> {
  // Paso 0 = armar rápido, 1..N = elegir cada parada a mano, N+1 = resumen
  int _currentStep = 0;
  int _totalStops = 3;
  final List<Hueca> _selectedHuecas = [];
  TourCravingType _selectedCraving = TourCravingType.any;
  late TextEditingController _titleController;
  bool _isSaving = false;

  // "Ármalo por mí": la app arma todo el tour y se llega directo al resumen
  bool _autoMode = true;
  String? _zone; // null = todo Quito
  final List<TourCravingType> _autoCravings = [];
  bool _titleEdited = false;

  @override
  void initState() {
    super.initState();
    _titleController = TextEditingController(text: 'Mi Tour Gastronómico');
  }

  @override
  void dispose() {
    _titleController.dispose();
    super.dispose();
  }

  void _refreshTitle() {
    if (_titleEdited || _selectedHuecas.isEmpty) return;
    final first = _selectedHuecas.first.name;
    final last = _selectedHuecas.last.name;
    _titleController.text = 'Tour: $first a $last';
  }

  void _generateTour(bool isEn) {
    final all = ref.read(huecasProvider).value ?? const <Hueca>[];
    final tour = TourDistanceHelper.buildAutoTour(
      huecas: all,
      stops: _totalStops,
      sector: _zone,
      cravings: _autoCravings,
    );
    if (tour.length < 2) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        content: Text(isEn
            ? 'There are not enough huecas yet to build a tour.'
            : 'Todavía no hay suficientes huecas para armar un tour.'),
      ));
      return;
    }
    setState(() {
      _autoMode = true;
      _selectedHuecas
        ..clear()
        ..addAll(tour);
      _totalStops = tour.length;
      _refreshTitle();
      _currentStep = _totalStops + 1;
    });
  }

  void _startManual() {
    setState(() {
      _autoMode = false;
      _selectedHuecas.clear();
      _selectedCraving = TourCravingType.any;
      _currentStep = 1;
    });
  }

  void _onHuecaSelected(Hueca hueca) {
    final step = _currentStep;
    setState(() {
      if (_selectedHuecas.length >= step) {
        if (_selectedHuecas[step - 1].id != hueca.id) {
          _selectedHuecas[step - 1] = hueca;
          // Si cambió una parada anterior, las siguientes se vuelven a elegir
          _selectedHuecas.removeRange(step, _selectedHuecas.length);
        }
      } else {
        _selectedHuecas.add(hueca);
      }
    });
    // Pasa sola a la siguiente parada; la pausa deja ver el visto en la tarjeta
    Future.delayed(const Duration(milliseconds: 250), () {
      if (mounted && _currentStep == step) _advanceToNextStop();
    });
  }

  void _advanceToNextStop() {
    if (_selectedHuecas.length < _currentStep) return;

    if (_currentStep < _totalStops) {
      setState(() {
        _currentStep++;
        _selectedCraving = TourCravingType.any;
      });
    } else {
      setState(() {
        _refreshTitle();
        _currentStep = _totalStops + 1;
      });
    }
  }

  void _goBack() {
    if (_currentStep > _totalStops && _autoMode) {
      setState(() => _currentStep = 0);
    } else if (_currentStep > 0) {
      setState(() => _currentStep--);
    } else {
      goBack(context, fallback: '/rutas');
    }
  }

  void _moveStop(int index, int delta) {
    final target = index + delta;
    if (target < 0 || target >= _selectedHuecas.length) return;
    setState(() {
      final h = _selectedHuecas.removeAt(index);
      _selectedHuecas.insert(target, h);
      _refreshTitle();
    });
  }

  Future<void> _changeStop(int index, bool isEn) async {
    final all = ref.read(huecasProvider).value ?? const <Hueca>[];
    final current = _selectedHuecas[index];
    final others = all
        .where((h) => h.isActive && h.id != current.id && !_selectedHuecas.any((s) => s.id == h.id))
        .toList();
    final List<HuecaDistanceItem> items;
    if (index > 0) {
      items = TourDistanceHelper.sortHuecasByProximity(huecas: others, fromHueca: _selectedHuecas[index - 1]);
    } else {
      others.sort((a, b) => b.rating.compareTo(a.rating));
      items = others
          .map((h) => HuecaDistanceItem(hueca: h, distanceKm: 0, drivingMinutes: 0, isClose: false))
          .toList();
    }

    final picked = await showModalBottomSheet<Hueca>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => DraggableScrollableSheet(
        expand: false,
        initialChildSize: 0.7,
        maxChildSize: 0.92,
        builder: (ctx, scroll) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
              child: Text(
                isEn ? 'Change stop ${index + 1}' : 'Cambiar la parada ${index + 1}',
                style: const TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text(
                index > 0
                    ? (isEn
                        ? 'Closest to ${_selectedHuecas[index - 1].name} first.'
                        : 'Primero las más cerca de ${_selectedHuecas[index - 1].name}.')
                    : (isEn ? 'Best rated first.' : 'Primero las mejor calificadas.'),
                style: TextStyle(fontSize: 13, color: Colors.grey[600]),
              ),
            ),
            Expanded(
              child: items.isEmpty
                  ? Center(child: Text(isEn ? 'No other huecas available.' : 'No hay otras huecas.'))
                  : ListView.builder(
                      controller: scroll,
                      itemCount: items.length,
                      itemBuilder: (ctx, i) {
                        final item = items[i];
                        final h = item.hueca;
                        final dist = index > 0 ? ' · ${TourDistanceHelper.formatDistance(item.distanceKm)}' : '';
                        return ListTile(
                          leading: ClipRRect(
                            borderRadius: BorderRadius.circular(10),
                            child: h.images.isNotEmpty
                                ? Image.network(
                                    webHtmlElementStrategy: WebHtmlElementStrategy.fallback,
                                    h.images.first,
                                    width: 48,
                                    height: 48,
                                    fit: BoxFit.cover,
                                    errorBuilder: (_, _, _) =>
                                        Container(width: 48, height: 48, color: Colors.grey[300], child: const Icon(Icons.restaurant)),
                                  )
                                : Container(width: 48, height: 48, color: Colors.grey[300], child: const Icon(Icons.restaurant)),
                          ),
                          title: Text(h.name, maxLines: 1, overflow: TextOverflow.ellipsis),
                          subtitle: Text('${h.sector} · ★ ${h.rating.toStringAsFixed(1)}$dist'),
                          onTap: () => Navigator.pop(ctx, h),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
    if (picked == null || !mounted) return;
    setState(() {
      _selectedHuecas[index] = picked;
      _refreshTitle();
    });
  }

  Future<void> _saveTour({bool startNavigation = false}) async {
    if (_selectedHuecas.length < 2) return;
    setState(() => _isSaving = true);

    try {
      final user = ref.read(currentUserProvider).value;
      final uid = user?.uid ?? 'guest';
      final lang = ref.read(settingsProvider).language;
      final isEn = lang == 'en';

      final metrics = TourDistanceHelper.calculateMetrics(_selectedHuecas);
      final tourId = 'custom_tour_${DateTime.now().millisecondsSinceEpoch}';

      final title = _titleController.text.trim().isNotEmpty
          ? _titleController.text.trim()
          : (isEn ? 'My Custom Tour' : 'Mi Tour Personalizado');

      final stopsData = <Map<String, dynamic>>[];
      final sectors = <String>{};

      for (int i = 0; i < _selectedHuecas.length; i++) {
        final h = _selectedHuecas[i];
        if (h.sector.isNotEmpty) sectors.add(h.sector);

        final dishName = () {
          if (h.mainDish['name'] is Map) {
            final m = h.mainDish['name'] as Map;
            return (m['es'] ?? m['en'] ?? '').toString();
          }
          return h.mainDish['name']?.toString() ?? '';
        }();

        stopsData.add({
          'order': i + 1,
          'huecaId': h.id,
          'description': {
            'es': dishName.isNotEmpty ? 'Especialidad: $dishName' : 'Parada #${i + 1}',
            'en': dishName.isNotEmpty ? 'Specialty: $dishName' : 'Stop #${i + 1}',
          },
          'dishes': dishName.isNotEmpty ? [dishName] : [],
        });
      }

      final customTour = RouteModel(
        id: tourId,
        name: {'es': title, 'en': title},
        narrative: {
          'es': 'Tour personalizado creado por el usuario con ${_selectedHuecas.length} paradas gastronómicas.',
          'en': 'Custom food tour created by user with ${_selectedHuecas.length} delicious stops.',
        },
        bannerImageUrl: _selectedHuecas.first.images.isNotEmpty
            ? _selectedHuecas.first.images.first
            : 'https://images.unsplash.com/photo-1555396273-367ea4eb4db5?auto=format&fit=crop&w=800&q=80',
        tags: ['Personalizado', ...sectors],
        metrics: {
          'distance': TourDistanceHelper.formatDistance(metrics.totalDistanceKm),
          'estimatedTime': TourDistanceHelper.formatDuration(metrics.totalDurationMinutes, isEn: isEn),
        },
        recommendedSchedule: {
          'time': {'es': 'A tu propio ritmo', 'en': 'At your own pace'},
          'note': {'es': 'Tour personalizado', 'en': 'Custom tour'},
        },
        stops: stopsData,
        creatorId: uid,
        isCustom: true,
        createdAt: DateTime.now(),
      );

      final routeRepo = ref.read(routeRepositoryProvider);
      await routeRepo.saveUserTour(customTour, userId: uid);
      // Los tours del invitado se leen una sola vez: hay que recargar la lista
      ref.invalidate(userToursStreamProvider);

      if (!mounted) return;

      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Row(
            children: [
              const Icon(Icons.check_circle, color: Colors.white),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  isEn ? 'Tour saved successfully to your profile!' : '¡Tour guardado con éxito en tu perfil!',
                ),
              ),
            ],
          ),
          backgroundColor: AppTheme.primary,
          behavior: SnackBarBehavior.floating,
        ),
      );

      if (startNavigation) {
        // Open navigation immediately
        context.pushReplacement('/route_navigation', extra: {
          'route': customTour,
          'stops': _selectedHuecas,
        });
      } else {
        context.pop();
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text('Error al guardar el tour: $e'),
            backgroundColor: Colors.red,
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _isSaving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final lang = ref.watch(settingsProvider).language;
    final isEn = lang == 'en';
    final isDark = Theme.of(context).brightness == Brightness.dark;

    return WillPopScope(
      onWillPop: () async {
        if (_currentStep > 0) {
          _goBack();
          return false;
        }
        return true;
      },
      child: Scaffold(
        backgroundColor: Theme.of(context).scaffoldBackgroundColor,
        appBar: AppBar(
          backgroundColor: Theme.of(context).scaffoldBackgroundColor,
          elevation: 0,
          leading: IconButton(
            icon: Icon(Icons.arrow_back, color: Theme.of(context).colorScheme.onSurface),
            onPressed: _goBack,
          ),
          title: Text(
            _currentStep == 0
                ? (isEn ? 'Plan Tour' : 'Diseña tu Tour')
                : (_currentStep <= _totalStops
                    ? (isEn ? 'Stop $_currentStep of $_totalStops' : 'Parada $_currentStep de $_totalStops')
                    : (isEn ? 'Tour Summary' : 'Resumen del Tour')),
            style: TextStyle(
              fontSize: 18,
              fontWeight: FontWeight.bold,
              color: Theme.of(context).colorScheme.onSurface,
            ),
          ),
          bottom: PreferredSize(
            preferredSize: const Size.fromHeight(6),
            child: LinearProgressIndicator(
              value: (_currentStep) / (_totalStops + 1),
              backgroundColor: isDark ? Colors.grey[800] : Colors.grey[200],
              valueColor: const AlwaysStoppedAnimation<Color>(AppTheme.primary),
            ),
          ),
        ),
        body: _buildCurrentStep(isEn, isDark),
      ),
    );
  }

  Widget _buildCurrentStep(bool isEn, bool isDark) {
    if (_currentStep == 0) {
      return _buildQuickSetupStep(isEn, isDark);
    } else if (_currentStep <= _totalStops) {
      return _buildStopSelectionStep(isEn, isDark);
    } else {
      return _buildSummaryStep(isEn, isDark);
    }
  }

  // ==========================================
  // PASO 0: ÁRMALO POR MÍ
  // ==========================================
  Widget _buildQuickSetupStep(bool isEn, bool isDark) {
    final huecasAsync = ref.watch(huecasProvider);
    final huecas = huecasAsync.value ?? const <Hueca>[];
    final zones = huecas
        .where((h) => h.isActive && h.sector.trim().isNotEmpty)
        .map((h) => h.sector.trim())
        .toSet()
        .toList()
      ..sort();
    final muted = isDark ? Colors.white70 : AppTheme.textMedium;

    Widget sectionTitle(String text) => Padding(
          padding: const EdgeInsets.only(top: 22, bottom: 10),
          child: Text(text, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.bold)),
        );

    Widget chip(String label, bool selected, VoidCallback onTap) => FilterChip(
          label: Text(label),
          selected: selected,
          showCheckmark: false,
          onSelected: (_) => onTap(),
          selectedColor: AppTheme.primary.withValues(alpha: 0.18),
          backgroundColor: isDark ? Colors.grey[800] : Colors.grey[100],
          labelStyle: TextStyle(
            fontSize: 13,
            fontWeight: selected ? FontWeight.bold : FontWeight.normal,
            color: selected ? AppTheme.primary : muted,
          ),
          side: BorderSide(color: selected ? AppTheme.primary : Colors.transparent),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
        );

    final stopOptions = [
      (2, isEn ? '2 stops' : '2 paradas', isEn ? '~1-2 h' : '~1 a 2 h'),
      (3, isEn ? '3 stops' : '3 paradas', isEn ? '~2-3 h' : '~2 a 3 h'),
      (4, isEn ? '4 stops' : '4 paradas', isEn ? 'All day' : 'Todo el día'),
    ];

    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 16),
            children: [
              Text(
                isEn
                    ? 'Tell us a little and we build the tour for you. You can change any stop afterwards.'
                    : 'Cuéntanos un poco y armamos el tour por ti. Después puedes cambiar cualquier parada.',
                style: TextStyle(fontSize: 14, height: 1.35, color: muted),
              ),
              sectionTitle(isEn ? 'How many stops?' : '¿Cuántas paradas?'),
              Row(
                children: [
                  for (final o in stopOptions)
                    Expanded(
                      child: Padding(
                        padding: EdgeInsets.only(right: o.$1 == 4 ? 0 : 8),
                        child: InkWell(
                          borderRadius: BorderRadius.circular(16),
                          onTap: () => setState(() => _totalStops = o.$1),
                          child: Container(
                            padding: const EdgeInsets.symmetric(vertical: 12),
                            decoration: BoxDecoration(
                              color: _totalStops == o.$1
                                  ? AppTheme.primary.withValues(alpha: 0.12)
                                  : (isDark ? const Color(0xFF1E293B) : Colors.white),
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                color: _totalStops == o.$1
                                    ? AppTheme.primary
                                    : (isDark ? Colors.grey[800]! : Colors.grey[300]!),
                                width: _totalStops == o.$1 ? 2 : 1,
                              ),
                            ),
                            child: Column(
                              children: [
                                Text(o.$2, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
                                const SizedBox(height: 2),
                                Text(o.$3, style: TextStyle(fontSize: 11, color: muted)),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ),
                ],
              ),
              sectionTitle(isEn ? 'Which area?' : '¿Por qué zona?'),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  chip(isEn ? 'All of Quito' : 'Todo Quito', _zone == null, () => setState(() => _zone = null)),
                  for (final z in zones) chip(z, _zone == z, () => setState(() => _zone = z)),
                ],
              ),
              sectionTitle(isEn ? 'What are you craving? (optional)' : '¿Qué se te antoja? (opcional)'),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final opt in _getCravingOptions(isEn).where((o) => o.type != TourCravingType.any))
                    chip(
                      _autoCravings.contains(opt.type)
                          ? '${_autoCravings.indexOf(opt.type) + 1}. ${opt.label}'
                          : opt.label,
                      _autoCravings.contains(opt.type),
                      () => setState(() {
                        if (!_autoCravings.remove(opt.type)) _autoCravings.add(opt.type);
                      }),
                    ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                isEn
                    ? 'If you pick several, the stops follow the order you tapped them.'
                    : 'Si eliges varios, las paradas van en el orden en que los tocaste.',
                style: TextStyle(fontSize: 12, color: muted),
              ),
            ],
          ),
        ),
        Container(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF1E293B) : Colors.white,
            boxShadow: [
              BoxShadow(color: Colors.black.withValues(alpha: 0.08), blurRadius: 10, offset: const Offset(0, -2)),
            ],
          ),
          child: SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                SizedBox(
                  width: double.infinity,
                  child: ElevatedButton.icon(
                    style: ElevatedButton.styleFrom(
                      backgroundColor: AppTheme.primary,
                      foregroundColor: Colors.white,
                      padding: const EdgeInsets.symmetric(vertical: 14),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
                    ),
                    onPressed: huecasAsync.hasValue ? () => _generateTour(isEn) : null,
                    icon: const Icon(Icons.auto_awesome, size: 20),
                    label: Text(
                      isEn ? 'Build my tour' : 'Armar mi tour',
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                    ),
                  ),
                ),
                TextButton(
                  onPressed: _startManual,
                  child: Text(isEn ? 'I prefer to pick each stop' : 'Prefiero elegir cada parada'),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  // ==========================================
  // STEP 1..N: DYNAMIC STOP SELECTION
  // ==========================================
  Widget _buildStopSelectionStep(bool isEn, bool isDark) {
    final huecasAsync = ref.watch(huecasProvider);
    final Hueca? previousHueca = _currentStep > 1 && _selectedHuecas.isNotEmpty
        ? _selectedHuecas[_currentStep - 2]
        : null;

    final currentSelectedHueca = _selectedHuecas.length >= _currentStep
        ? _selectedHuecas[_currentStep - 1]
        : null;

    return Column(
      children: [
        // Question Header Card
        Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 16),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF1E293B) : Colors.white,
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.04),
                blurRadius: 6,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                      color: AppTheme.primary.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(
                      isEn ? 'STOP $_currentStep OF $_totalStops' : 'PARADA $_currentStep DE $_totalStops',
                      style: const TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.bold,
                        color: AppTheme.primary,
                        letterSpacing: 1.1,
                      ),
                    ),
                  ),
                  if (previousHueca != null) ...[
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        isEn ? 'From: ${previousHueca.name}' : 'Desde: ${previousHueca.name}',
                        style: TextStyle(
                          fontSize: 11,
                          color: isDark ? Colors.white70 : AppTheme.textMedium,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                  ],
                ],
              ),
              const SizedBox(height: 8),
              Text(
                _getQuestionTitle(previousHueca, isEn),
                style: const TextStyle(
                  fontSize: 17,
                  fontWeight: FontWeight.bold,
                  height: 1.25,
                ),
              ),
              const SizedBox(height: 12),

              // Craving chips selector
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(
                  children: _getCravingOptions(isEn).map((opt) {
                    final isSelected = _selectedCraving == opt.type;
                    return Padding(
                      padding: const EdgeInsets.only(right: 8),
                      child: ChoiceChip(
                        label: Text(opt.label),
                        selected: isSelected,
                        onSelected: (selected) {
                          if (selected) {
                            setState(() => _selectedCraving = opt.type);
                          }
                        },
                        selectedColor: AppTheme.primary.withValues(alpha: 0.2),
                        backgroundColor: isDark ? Colors.grey[800] : Colors.grey[100],
                        labelStyle: TextStyle(
                          fontSize: 12,
                          fontWeight: isSelected ? FontWeight.bold : FontWeight.normal,
                          color: isSelected
                              ? AppTheme.primary
                              : (isDark ? Colors.white70 : AppTheme.textMedium),
                        ),
                        side: BorderSide(
                          color: isSelected ? AppTheme.primary : Colors.transparent,
                        ),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                      ),
                    );
                  }).toList(),
                ),
              ),
            ],
          ),
        ),

        // List of candidate huecas
        Expanded(
          child: huecasAsync.when(
            data: (allHuecas) {
              // 1. Filter by craving
              List<Hueca> candidates = allHuecas.where((h) {
                if (!h.isActive) return false;
                // Do not re-pick huecas already selected in previous steps
                if (_selectedHuecas.take(_currentStep - 1).any((sh) => sh.id == h.id)) {
                  return false;
                }
                return TourDistanceHelper.matchesCraving(h, _selectedCraving);
              }).toList();

              // Fallback if matching category is empty
              final bool usedFallback = candidates.isEmpty;
              if (usedFallback) {
                candidates = allHuecas.where((h) =>
                    h.isActive &&
                    !_selectedHuecas.take(_currentStep - 1).any((sh) => sh.id == h.id)
                ).toList();
              }

              // 2. Sort by proximity if from previousHueca exists
              List<HuecaDistanceItem> items = [];
              if (previousHueca != null) {
                items = TourDistanceHelper.sortHuecasByProximity(
                  huecas: candidates,
                  fromHueca: previousHueca,
                );
              } else {
                // First stop: sort by rating / reviewCount
                candidates.sort((a, b) => b.rating.compareTo(a.rating));
                items = candidates.map((h) => HuecaDistanceItem(
                  hueca: h,
                  distanceKm: 0.0,
                  drivingMinutes: 0,
                  isClose: false,
                )).toList();
              }

              if (items.isEmpty) {
                return Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24.0),
                    child: Text(
                      isEn
                          ? 'No matching huecas found. Try choosing another craving category above.'
                          : 'No se encontraron huecas con este antojo. Intenta seleccionar otra categoría arriba.',
                      textAlign: TextAlign.center,
                    ),
                  ),
                );
              }

              return ListView.builder(
                padding: const EdgeInsets.only(left: 16, right: 16, top: 12, bottom: 24),
                itemCount: items.length + (previousHueca != null ? 1 : 0),
                itemBuilder: (context, index) {
                  // If second stop onwards, show an informative hint banner at index 0
                  if (previousHueca != null && index == 0) {
                    return Container(
                      margin: const EdgeInsets.only(bottom: 12),
                      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                      decoration: BoxDecoration(
                        color: const Color(0xFF10B981).withValues(alpha: 0.1),
                        borderRadius: BorderRadius.circular(14),
                        border: Border.all(color: const Color(0xFF10B981).withValues(alpha: 0.3)),
                      ),
                      child: Row(
                        children: [
                          const Icon(Icons.near_me_rounded, color: Color(0xFF10B981), size: 18),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              isEn
                                  ? 'Spots are ordered by proximity from ${previousHueca.name}. Closest first, but all spots remain available below!'
                                  : 'Huecas ordenadas por cercanía desde ${previousHueca.name}. ¡Las más cercanas primero, y todas las opciones disponibles abajo!',
                              style: const TextStyle(
                                fontSize: 11,
                                fontWeight: FontWeight.w600,
                                color: Color(0xFF047857),
                              ),
                            ),
                          ),
                        ],
                      ),
                    );
                  }

                  final item = items[previousHueca != null ? index - 1 : index];
                  final isSelected = currentSelectedHueca?.id == item.hueca.id;

                  return _buildHuecaCard(
                    context,
                    item: item,
                    isSelected: isSelected,
                    showDistance: previousHueca != null,
                    isEn: isEn,
                    isDark: isDark,
                    onTap: () => _onHuecaSelected(item.hueca),
                  );
                },
              );
            },
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => Center(child: Text('Error: $e')),
          ),
        ),
      ],
    );
  }

  Widget _buildHuecaCard(
    BuildContext context, {
    required HuecaDistanceItem item,
    required bool isSelected,
    required bool showDistance,
    required bool isEn,
    required bool isDark,
    required VoidCallback onTap,
  }) {
    final hueca = item.hueca;
    final dishName = () {
      if (hueca.mainDish['name'] is Map) {
        final m = hueca.mainDish['name'] as Map;
        return (m['es'] ?? m['en'] ?? '').toString();
      }
      return hueca.mainDish['name']?.toString() ?? '';
    }();

    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      decoration: BoxDecoration(
        color: isDark ? const Color(0xFF1E293B) : Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(
          color: isSelected
              ? AppTheme.primary
              : (isDark ? Colors.grey[800]! : Colors.grey[200]!),
          width: isSelected ? 2.2 : 1.0,
        ),
        boxShadow: [
          BoxShadow(
            color: isSelected
                ? AppTheme.primary.withValues(alpha: 0.12)
                : Colors.black.withValues(alpha: 0.04),
            blurRadius: 8,
            offset: const Offset(0, 3),
          ),
        ],
      ),
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // Thumbnail
                ClipRRect(
                  borderRadius: BorderRadius.circular(14),
                  child: hueca.images.isNotEmpty
                      ? Image.network(webHtmlElementStrategy: WebHtmlElementStrategy.fallback, 
                          hueca.images.first,
                          width: 80,
                          height: 80,
                          fit: BoxFit.cover,
                          errorBuilder: (_, _, _) => Container(
                            width: 80,
                            height: 80,
                            color: Colors.grey[300],
                            child: const Icon(Icons.restaurant, color: Colors.grey),
                          ),
                        )
                      : Container(
                          width: 80,
                          height: 80,
                          color: Colors.grey[300],
                          child: const Icon(Icons.restaurant, color: Colors.grey),
                        ),
                ),
                const SizedBox(width: 14),

                // Details
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      // Proximity Badge (Rule: Closest at top with green badge, distant below)
                      if (showDistance) ...[
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                              decoration: BoxDecoration(
                                color: item.isClose
                                    ? const Color(0xFF10B981).withValues(alpha: 0.15)
                                    : (isDark ? Colors.grey[800] : Colors.grey[200]),
                                borderRadius: BorderRadius.circular(8),
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Icon(
                                    Icons.directions_car_rounded,
                                    size: 12,
                                    color: item.isClose
                                        ? const Color(0xFF059669)
                                        : (isDark ? Colors.white70 : AppTheme.textMedium),
                                  ),
                                  const SizedBox(width: 4),
                                  Text(
                                    isEn
                                        ? '${TourDistanceHelper.formatDistance(item.distanceKm)} from the last stop'
                                        : 'A ${TourDistanceHelper.formatDistance(item.distanceKm)} de la anterior',
                                    style: TextStyle(
                                      fontSize: 10,
                                      fontWeight: FontWeight.bold,
                                      color: item.isClose
                                          ? const Color(0xFF059669)
                                          : (isDark ? Colors.white70 : AppTheme.textMedium),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                            if (item.isClose) ...[
                              Container(
                                padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                                decoration: BoxDecoration(
                                  color: const Color(0xFF10B981),
                                  borderRadius: BorderRadius.circular(6),
                                ),
                                child: Text(
                                  isEn ? 'Very close' : 'Muy cerca',
                                  style: const TextStyle(
                                    fontSize: 9,
                                    fontWeight: FontWeight.bold,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                        const SizedBox(height: 4),
                      ],

                      Text(
                        hueca.name,
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.bold,
                        ),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                      const SizedBox(height: 2),
                      Row(
                        children: [
                          Icon(Icons.location_on, size: 12, color: Colors.grey[500]),
                          const SizedBox(width: 2),
                          Text(
                            hueca.sector,
                            style: TextStyle(fontSize: 11, color: Colors.grey[600]),
                          ),
                          const SizedBox(width: 10),
                          const Icon(Icons.star, size: 12, color: Colors.amber),
                          const SizedBox(width: 2),
                          Text(
                            hueca.rating.toStringAsFixed(1),
                            style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
                          ),
                        ],
                      ),
                      if (dishName.isNotEmpty) ...[
                        const SizedBox(height: 4),
                        Text(
                          '🍴 $dishName',
                          style: TextStyle(
                            fontSize: 11,
                            color: isDark ? Colors.white70 : AppTheme.textMedium,
                          ),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                      ],
                    ],
                  ),
                ),

                // Checkbox / Select indicator
                Padding(
                  padding: const EdgeInsets.only(top: 8, left: 6),
                  child: Container(
                    width: 28,
                    height: 28,
                    decoration: BoxDecoration(
                      color: isSelected ? AppTheme.primary : Colors.transparent,
                      shape: BoxShape.circle,
                      border: Border.all(
                        color: isSelected ? AppTheme.primary : Colors.grey[400]!,
                        width: 1.5,
                      ),
                    ),
                    child: isSelected
                        ? const Icon(Icons.check, size: 18, color: Colors.white)
                        : null,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  // ==========================================
  // FINAL STEP: SUMMARY & SAVE
  // ==========================================
  Widget _buildSummaryStep(bool isEn, bool isDark) {
    final metrics = TourDistanceHelper.calculateMetrics(_selectedHuecas);

    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
        // Success Celebration Header
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [
                AppTheme.primary,
                AppTheme.primary.withValues(alpha: 0.85),
              ],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(24),
            boxShadow: [
              BoxShadow(
                color: AppTheme.primary.withValues(alpha: 0.3),
                blurRadius: 12,
                offset: const Offset(0, 4),
              ),
            ],
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.2),
                      shape: BoxShape.circle,
                    ),
                    child: const Icon(Icons.celebration, color: Colors.white, size: 24),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Text(
                      isEn ? 'Your custom tour is ready!' : '¡Tu tour gastronómico está listo!',
                      style: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.bold,
                        color: Colors.white,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                isEn
                    ? 'Check the stops. Tap Change to swap one, or use the arrows to reorder them.'
                    : 'Revisa las paradas. Toca Cambiar para elegir otra hueca o usa las flechas para moverlas.',
                style: const TextStyle(color: Colors.white, fontSize: 12, height: 1.3),
              ),
            ],
          ),
        ),
        const SizedBox(height: 20),

        // Tour Title Editable Field
        Text(
          isEn ? 'Tour Name' : 'Nombre de tu Tour',
          style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _titleController,
          onChanged: (_) => _titleEdited = true,
          decoration: InputDecoration(
            prefixIcon: const Icon(Icons.edit, color: AppTheme.primary, size: 20),
            filled: true,
            fillColor: isDark ? const Color(0xFF1E293B) : Colors.white,
            contentPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
              borderSide: BorderSide(color: isDark ? Colors.grey[700]! : Colors.grey[300]!),
            ),
            enabledBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
              borderSide: BorderSide(color: isDark ? Colors.grey[800]! : Colors.grey[250] ?? Colors.grey[300]!),
            ),
            focusedBorder: OutlineInputBorder(
              borderRadius: BorderRadius.circular(16),
              borderSide: const BorderSide(color: AppTheme.primary, width: 2),
            ),
          ),
        ),
        const SizedBox(height: 20),

        // Metrics Row
        Container(
          padding: const EdgeInsets.symmetric(vertical: 16),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF1E293B) : Colors.white,
            borderRadius: BorderRadius.circular(20),
            boxShadow: [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.04),
                blurRadius: 8,
                offset: const Offset(0, 2),
              ),
            ],
          ),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              _buildSummaryMetric(
                icon: Icons.storefront_rounded,
                value: '${_selectedHuecas.length} huecas',
                label: isEn ? 'Stops' : 'Paradas',
              ),
              Container(width: 1, height: 35, color: isDark ? Colors.grey[800] : Colors.grey[300]),
              _buildSummaryMetric(
                icon: Icons.straighten_rounded,
                value: TourDistanceHelper.formatDistance(metrics.totalDistanceKm),
                label: isEn ? 'Total Distance' : 'Distancia total',
              ),
              Container(width: 1, height: 35, color: isDark ? Colors.grey[800] : Colors.grey[300]),
              _buildSummaryMetric(
                icon: Icons.directions_car_rounded,
                value: '~${metrics.totalDurationMinutes} min',
                label: isEn ? 'Driving time' : 'Tiempo en auto',
              ),
            ],
          ),
        ),
        const SizedBox(height: 24),

        // Route Timeline of stops
        Text(
          isEn ? 'STOPS ITINERARY' : 'ITINERARIO DE PARADAS',
          style: const TextStyle(
            fontSize: 11,
            fontWeight: FontWeight.bold,
            color: Colors.grey,
            letterSpacing: 1.2,
          ),
        ),
        const SizedBox(height: 14),

        ...List.generate(_selectedHuecas.length, (index) {
          final hueca = _selectedHuecas[index];
          final isLast = index == _selectedHuecas.length - 1;
          final leg = index < metrics.legs.length ? metrics.legs[index] : null;

          return Column(
            children: [
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: isDark ? const Color(0xFF1E293B) : Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  boxShadow: [
                    BoxShadow(
                      color: Colors.black.withValues(alpha: 0.03),
                      blurRadius: 6,
                      offset: const Offset(0, 2),
                    ),
                  ],
                ),
                child: Row(
                  children: [
                    Container(
                      width: 32,
                      height: 32,
                      decoration: const BoxDecoration(
                        color: AppTheme.primary,
                        shape: BoxShape.circle,
                      ),
                      child: Center(
                        child: Text(
                          '${index + 1}',
                          style: const TextStyle(
                            color: Colors.white,
                            fontWeight: FontWeight.bold,
                            fontSize: 14,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: hueca.images.isNotEmpty
                          ? Image.network(webHtmlElementStrategy: WebHtmlElementStrategy.fallback, 
                              hueca.images.first,
                              width: 44,
                              height: 44,
                              fit: BoxFit.cover,
                              errorBuilder: (_, _, _) => Container(
                                width: 44,
                                height: 44,
                                color: Colors.grey[300],
                                child: const Icon(Icons.restaurant, size: 20),
                              ),
                            )
                          : Container(
                              width: 44,
                              height: 44,
                              color: Colors.grey[300],
                              child: const Icon(Icons.restaurant, size: 20),
                            ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            hueca.name,
                            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '📍 ${hueca.sector}',
                            style: TextStyle(
                              fontSize: 11,
                              color: isDark ? Colors.white70 : AppTheme.textMedium,
                            ),
                          ),
                          const SizedBox(height: 2),
                          GestureDetector(
                            onTap: () => _changeStop(index, isEn),
                            child: Text(
                              isEn ? 'Change' : 'Cambiar',
                              style: const TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.bold,
                                color: AppTheme.primary,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        IconButton(
                          tooltip: isEn ? 'Move up' : 'Subir',
                          visualDensity: VisualDensity.compact,
                          icon: const Icon(Icons.keyboard_arrow_up_rounded),
                          onPressed: index == 0 ? null : () => _moveStop(index, -1),
                        ),
                        IconButton(
                          tooltip: isEn ? 'Move down' : 'Bajar',
                          visualDensity: VisualDensity.compact,
                          icon: const Icon(Icons.keyboard_arrow_down_rounded),
                          onPressed: isLast ? null : () => _moveStop(index, 1),
                        ),
                      ],
                    ),
                  ],
                ),
              ),

              if (!isLast && leg != null) ...[
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  child: Row(
                    children: [
                      const SizedBox(width: 28),
                      Container(width: 2, height: 26, color: AppTheme.primary.withValues(alpha: 0.4)),
                      const SizedBox(width: 16),
                      Container(
                        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                        decoration: BoxDecoration(
                          color: isDark ? Colors.grey[850] : Colors.grey[100],
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            const Icon(Icons.directions_car_rounded, size: 14, color: AppTheme.primary),
                            const SizedBox(width: 6),
                            Text(
                              '${TourDistanceHelper.formatDistance(leg.distanceKm)} • ~${leg.durationMinutes} min en auto',
                              style: const TextStyle(fontSize: 11, fontWeight: FontWeight.bold),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ] else ...[
                const SizedBox(height: 10),
              ],
            ],
          );
        }),

            ],
          ),
        ),
        // Botones siempre visibles abajo
        Container(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          decoration: BoxDecoration(
            color: isDark ? const Color(0xFF1E293B) : Colors.white,
            boxShadow: [
              BoxShadow(color: Colors.black.withValues(alpha: 0.08), blurRadius: 10, offset: const Offset(0, -2)),
            ],
          ),
          child: SafeArea(
            top: false,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
        ElevatedButton(
          style: ElevatedButton.styleFrom(
            backgroundColor: AppTheme.primary,
            foregroundColor: Colors.white,
            padding: const EdgeInsets.symmetric(vertical: 14),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          ),
          onPressed: _isSaving ? null : () => _saveTour(startNavigation: false),
          child: _isSaving
              ? const SizedBox(
                  height: 20,
                  width: 20,
                  child: CircularProgressIndicator(color: Colors.white, strokeWidth: 2),
                )
              : Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    const Icon(Icons.bookmark_added_rounded, size: 20),
                    const SizedBox(width: 8),
                    Text(
                      isEn ? 'Save Tour in My Profile' : 'Guardar Tour en mi Perfil',
                      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15),
                    ),
                  ],
                ),
        ),
        const SizedBox(height: 8),

        OutlinedButton(
          style: OutlinedButton.styleFrom(
            side: const BorderSide(color: AppTheme.primary, width: 1.8),
            padding: const EdgeInsets.symmetric(vertical: 14),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
          ),
          onPressed: _isSaving ? null : () => _saveTour(startNavigation: true),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              const Icon(Icons.navigation_rounded, color: AppTheme.primary, size: 20),
              const SizedBox(width: 8),
              Text(
                isEn ? 'Save & Start Navigation' : 'Guardar e Iniciar Recorrido',
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  fontSize: 15,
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
      ],
    );
  }

  Widget _buildSummaryMetric({
    required IconData icon,
    required String value,
    required String label,
  }) {
    return Column(
      children: [
        Icon(icon, color: AppTheme.primary, size: 22),
        const SizedBox(height: 4),
        Text(value, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 14)),
        const SizedBox(height: 2),
        Text(label, style: const TextStyle(fontSize: 10, color: Colors.grey)),
      ],
    );
  }

  String _getQuestionTitle(Hueca? prev, bool isEn) {
    if (_currentStep == 1) {
      return isEn
          ? 'How do we kick off this Quito foodie tour?'
          : '¿Cómo arrancamos esta aventura gastronómica en Quito?';
    }

    final prevName = prev?.name ?? '';
    if (_currentStep == 2) {
      return isEn
          ? 'Great start at $prevName! What is the main craving now?'
          : '¡Buenazo el arranque en $prevName! ¿Con qué plato fuerte o antojo seguimos?';
    }

    if (_currentStep == _totalStops) {
      return isEn
          ? 'And what about dessert, coffee, or a late bite to wrap up?'
          : '¿Y el postrecito, café o bajón para cerrar con broche de oro?';
    }

    return isEn
        ? 'Next stop from $prevName: what are you in the mood for?'
        : 'Siguiente parada desde $prevName: ¿qué te pide el cuerpo ahora?';
  }

  List<({TourCravingType type, String label})> _getCravingOptions(bool isEn) {
    return [
      (type: TourCravingType.soup, label: isEn ? '🥣 Soups & Broths' : '🥣 Sopas y Caldos'),
      (type: TourCravingType.heavy, label: isEn ? '🍖 Traditional Mains' : '🍖 Platos Fuertes'),
      (type: TourCravingType.seafood, label: isEn ? '🐟 Seafood & Ceviche' : '🐟 Mariscos y Ceviche'),
      (type: TourCravingType.streetFood, label: isEn ? '🍔 Street Food' : '🍔 Comida Rápida'),
      (type: TourCravingType.snacks, label: isEn ? '🥟 Empanadas & Snacks' : '🥟 Picaditas'),
      (type: TourCravingType.dessert, label: isEn ? '🍨 Ice Cream & Sweets' : '🍨 Dulces y Postres'),
      (type: TourCravingType.any, label: isEn ? '🌟 All Huecas' : '🌟 Todas las Huecas'),
    ];
  }
}
