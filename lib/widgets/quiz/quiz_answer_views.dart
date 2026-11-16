import 'package:flutter/material.dart';
import 'package:hue_quito/models/gastronomic_profile.dart';
import 'package:hue_quito/services/quiz_scoring_service.dart';
import 'package:hue_quito/theme/theme.dart';

/// Muestra las opciones de una pregunta según su tipo y avisa cuando el usuario responde.
class QuizAnswerView extends StatelessWidget {
  final QuizQuestion question;
  final bool isEn;
  final bool isDark;
  final ValueChanged<QuizAnswer> onAnswer;

  const QuizAnswerView({
    super.key,
    required this.question,
    required this.isEn,
    required this.isDark,
    required this.onAnswer,
  });

  @override
  Widget build(BuildContext context) {
    final style = _QuizStyle(isDark);
    switch (question.type) {
      case QuizQuestionType.imageChoice:
        return _ImageChoiceView(question: question, isEn: isEn, style: style, onAnswer: onAnswer);
      case QuizQuestionType.slider:
        return _SliderView(key: ValueKey('slider_${question.id}'), question: question, isEn: isEn, style: style, onAnswer: onAnswer);
      case QuizQuestionType.thisOrThat:
        return _ThisOrThatView(question: question, isEn: isEn, style: style, onAnswer: onAnswer);
      case QuizQuestionType.multi:
        return _MultiView(key: ValueKey('multi_${question.id}'), question: question, isEn: isEn, style: style, onAnswer: onAnswer);
      case QuizQuestionType.single:
        return _SingleView(question: question, isEn: isEn, style: style, onAnswer: onAnswer);
    }
  }
}

class _QuizStyle {
  final bool isDark;
  _QuizStyle(this.isDark);

  Color get title => isDark ? Colors.white : const Color(0xFF0F172A);
  Color get muted => isDark ? Colors.white70 : const Color(0xFF475569);
  Color get cardBg => isDark ? Colors.white.withValues(alpha: 0.08) : Colors.white.withValues(alpha: 0.92);
  Color get cardBorder => isDark ? Colors.white12 : Colors.black.withValues(alpha: 0.07);

  BoxDecoration card({bool selected = false}) => BoxDecoration(
        color: selected ? AppTheme.primary.withValues(alpha: isDark ? 0.25 : 0.12) : cardBg,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: selected ? AppTheme.primary : cardBorder, width: selected ? 2 : 1.2),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.2 : 0.04),
            blurRadius: 8,
            offset: const Offset(0, 3),
          ),
        ],
      );
}

/// Foto de la opción si la tiene (URL o asset), si no el emoji. Si la foto falla, vuelve al emoji.
Widget quizOptionVisual(QuizOption option, {required double size, double radius = 12, Color? background}) {
  Widget emoji() => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: background ?? AppTheme.primary.withValues(alpha: 0.12),
          borderRadius: BorderRadius.circular(radius),
        ),
        alignment: Alignment.center,
        child: Text(option.emoji, style: TextStyle(fontSize: size / 2)),
      );
  final url = option.imageUrl;
  if (url == null || url.isEmpty) return emoji();
  final image = url.startsWith('assets/')
      ? Image.asset(url, width: size, height: size, fit: BoxFit.cover, errorBuilder: (_, _, _) => emoji())
      : Image.network(
          url,
          webHtmlElementStrategy: WebHtmlElementStrategy.fallback,
          width: size,
          height: size,
          fit: BoxFit.cover,
          errorBuilder: (_, _, _) => emoji(),
        );
  return ClipRRect(borderRadius: BorderRadius.circular(radius), child: image);
}

Widget _emojiBadge(QuizOption option, {double size = 44}) => quizOptionVisual(option, size: size);

Widget _primaryButton(String label, VoidCallback? onPressed) => SizedBox(
      width: double.infinity,
      child: ElevatedButton.icon(
        onPressed: onPressed,
        style: ElevatedButton.styleFrom(
          backgroundColor: AppTheme.primary,
          foregroundColor: Colors.white,
          disabledBackgroundColor: Colors.grey.withValues(alpha: 0.35),
          padding: const EdgeInsets.symmetric(vertical: 14),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        ),
        icon: const Icon(Icons.arrow_forward, size: 18),
        label: Text(label, style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 15)),
      ),
    );

// ---------------------------------------------------------------------------
// single: tarjetas con emoji y texto
// ---------------------------------------------------------------------------
class _SingleView extends StatelessWidget {
  final QuizQuestion question;
  final bool isEn;
  final _QuizStyle style;
  final ValueChanged<QuizAnswer> onAnswer;

  const _SingleView({required this.question, required this.isEn, required this.style, required this.onAnswer});

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        for (final option in question.options)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: InkWell(
              onTap: () => onAnswer(QuizAnswer(questionId: question.id, optionIds: [option.id])),
              borderRadius: BorderRadius.circular(16),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                decoration: style.card(),
                child: Row(
                  children: [
                    _emojiBadge(option),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Text(
                        option.text(isEn),
                        style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: style.title, height: 1.3),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Icon(Icons.chevron_right, color: AppTheme.primary.withValues(alpha: 0.7), size: 22),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// image_choice: cuadrícula 2x2 con foto (o emoji grande) y nombre del plato
// ---------------------------------------------------------------------------
class _ImageChoiceView extends StatelessWidget {
  final QuizQuestion question;
  final bool isEn;
  final _QuizStyle style;
  final ValueChanged<QuizAnswer> onAnswer;

  const _ImageChoiceView({required this.question, required this.isEn, required this.style, required this.onAnswer});

  Widget _fallback(String emoji) => Container(
        decoration: BoxDecoration(
          gradient: LinearGradient(
            colors: [AppTheme.primary.withValues(alpha: 0.35), AppTheme.primary.withValues(alpha: 0.12)],
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
          ),
        ),
        alignment: Alignment.center,
        child: Text(emoji, style: const TextStyle(fontSize: 46)),
      );

  @override
  Widget build(BuildContext context) {
    return GridView.count(
      crossAxisCount: 2,
      shrinkWrap: true,
      physics: const NeverScrollableScrollPhysics(),
      mainAxisSpacing: 12,
      crossAxisSpacing: 12,
      childAspectRatio: 0.95,
      children: [
        for (final option in question.options)
          InkWell(
            onTap: () => onAnswer(QuizAnswer(questionId: question.id, optionIds: [option.id])),
            borderRadius: BorderRadius.circular(16),
            child: Container(
              decoration: style.card(),
              clipBehavior: Clip.antiAlias,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: (option.imageUrl?.isNotEmpty ?? false)
                        ? (option.imageUrl!.startsWith('assets/')
                            ? Image.asset(option.imageUrl!,
                                fit: BoxFit.cover, errorBuilder: (_, _, _) => _fallback(option.emoji))
                            : Image.network(
                                webHtmlElementStrategy: WebHtmlElementStrategy.fallback,
                                option.imageUrl!,
                                fit: BoxFit.cover,
                                errorBuilder: (_, _, _) => _fallback(option.emoji),
                              ))
                        : _fallback(option.emoji),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
                    child: Text(
                      option.text(isEn),
                      textAlign: TextAlign.center,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: style.title),
                    ),
                  ),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// slider: 0 a 3 con emoji que cambia
// ---------------------------------------------------------------------------
class _SliderView extends StatefulWidget {
  final QuizQuestion question;
  final bool isEn;
  final _QuizStyle style;
  final ValueChanged<QuizAnswer> onAnswer;

  const _SliderView({super.key, required this.question, required this.isEn, required this.style, required this.onAnswer});

  @override
  State<_SliderView> createState() => _SliderViewState();
}

class _SliderViewState extends State<_SliderView> {
  static const _defaultEmojis = ['🙂', '🌶️', '🔥', '🌋'];
  late int _value;

  int get _min => widget.question.slider?.min ?? 0;
  int get _max => widget.question.slider?.max ?? 3;

  @override
  void initState() {
    super.initState();
    _value = _min;
  }

  QuizOption? get _option {
    final i = _value - _min;
    final options = widget.question.options;
    return (i >= 0 && i < options.length) ? options[i] : null;
  }

  @override
  Widget build(BuildContext context) {
    final i = _value - _min;
    final emoji = _option?.emoji ?? _defaultEmojis[i.clamp(0, _defaultEmojis.length - 1)];
    final label = _option?.text(widget.isEn) ?? '$_value';
    return Column(
      children: [
        Container(
          padding: const EdgeInsets.symmetric(vertical: 20, horizontal: 16),
          decoration: widget.style.card(),
          child: Column(
            children: [
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 200),
                transitionBuilder: (child, a) => ScaleTransition(scale: a, child: child),
                child: (_option?.imageUrl?.isNotEmpty ?? false)
                    ? SizedBox(
                        key: ValueKey(_option!.id),
                        child: quizOptionVisual(_option!, size: 110, radius: 16),
                      )
                    : Text(emoji, key: ValueKey(emoji), style: const TextStyle(fontSize: 64)),
              ),
              const SizedBox(height: 8),
              Text(
                label,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800, color: widget.style.title),
              ),
              const SizedBox(height: 8),
              SliderTheme(
                data: SliderTheme.of(context).copyWith(
                  activeTrackColor: AppTheme.primary,
                  thumbColor: AppTheme.primary,
                  inactiveTrackColor: AppTheme.primary.withValues(alpha: 0.2),
                  trackHeight: 6,
                ),
                child: Slider(
                  value: _value.toDouble(),
                  min: _min.toDouble(),
                  max: _max.toDouble(),
                  divisions: (_max - _min).clamp(1, 20),
                  onChanged: (v) => setState(() => _value = v.round()),
                ),
              ),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(widget.question.options.isNotEmpty ? widget.question.options.first.emoji : _defaultEmojis.first),
                    Text(widget.question.options.length > 1 ? widget.question.options.last.emoji : _defaultEmojis.last),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        _primaryButton(
          widget.isEn ? 'Next' : 'Siguiente',
          () => widget.onAnswer(QuizAnswer(questionId: widget.question.id, sliderValue: _value)),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// this_or_that: dos tarjetas grandes lado a lado
// ---------------------------------------------------------------------------
class _ThisOrThatView extends StatelessWidget {
  final QuizQuestion question;
  final bool isEn;
  final _QuizStyle style;
  final ValueChanged<QuizAnswer> onAnswer;

  const _ThisOrThatView({required this.question, required this.isEn, required this.style, required this.onAnswer});

  @override
  Widget build(BuildContext context) {
    final options = question.options.take(2).toList();
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = 0; i < options.length; i++) ...[
            if (i > 0)
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: Center(
                  child: Text(isEn ? 'or' : 'o',
                      style: TextStyle(fontWeight: FontWeight.w800, color: style.muted, fontSize: 15)),
                ),
              ),
            Expanded(
              child: InkWell(
                onTap: () => onAnswer(QuizAnswer(questionId: question.id, optionIds: [options[i].id])),
                borderRadius: BorderRadius.circular(16),
                child: Container(
                  constraints: const BoxConstraints(minHeight: 170),
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 18),
                  decoration: style.card(),
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      (options[i].imageUrl?.isNotEmpty ?? false)
                          ? quizOptionVisual(options[i], size: 104, radius: 14)
                          : Text(options[i].emoji, style: const TextStyle(fontSize: 54)),
                      const SizedBox(height: 10),
                      Text(
                        options[i].text(isEn),
                        textAlign: TextAlign.center,
                        style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800, color: style.title),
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

// ---------------------------------------------------------------------------
// multi: elegir hasta 2
// ---------------------------------------------------------------------------
class _MultiView extends StatefulWidget {
  final QuizQuestion question;
  final bool isEn;
  final _QuizStyle style;
  final ValueChanged<QuizAnswer> onAnswer;

  const _MultiView({super.key, required this.question, required this.isEn, required this.style, required this.onAnswer});

  @override
  State<_MultiView> createState() => _MultiViewState();
}

class _MultiViewState extends State<_MultiView> {
  static const int maxPicks = 2;
  final List<String> _picked = [];

  void _toggle(String id) {
    setState(() {
      if (_picked.remove(id)) return;
      if (_picked.length >= maxPicks) _picked.removeAt(0);
      _picked.add(id);
    });
  }

  @override
  Widget build(BuildContext context) {
    final style = widget.style;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Text(
            widget.isEn ? 'Pick up to 2' : 'Elige hasta 2',
            style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: style.muted),
          ),
        ),
        for (final option in widget.question.options)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: InkWell(
              onTap: () => _toggle(option.id),
              borderRadius: BorderRadius.circular(16),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
                decoration: style.card(selected: _picked.contains(option.id)),
                child: Row(
                  children: [
                    _emojiBadge(option),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Text(
                        option.text(widget.isEn),
                        style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: style.title, height: 1.3),
                      ),
                    ),
                    Icon(
                      _picked.contains(option.id) ? Icons.check_circle : Icons.circle_outlined,
                      color: _picked.contains(option.id) ? AppTheme.primary : style.muted,
                    ),
                  ],
                ),
              ),
            ),
          ),
        const SizedBox(height: 4),
        _primaryButton(
          widget.isEn ? 'Next' : 'Siguiente',
          _picked.isEmpty
              ? null
              : () => widget.onAnswer(QuizAnswer(questionId: widget.question.id, optionIds: List.of(_picked))),
        ),
      ],
    );
  }
}
