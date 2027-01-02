import 'package:flutter/material.dart';

import 'tokens.dart';

/// Smooth one-shot staggered entrance animation (`fade + slide-up + micro-scale`).
///
/// Stagger delay is capped at [maxStaggerIndex] so scrolling deep into long
/// grids never lags, and when system animations are disabled (or in reduced
/// motion tests) the child renders immediately at its settled state with zero
/// dangling timers.
class BestStaggeredItem extends StatefulWidget {
  const BestStaggeredItem({
    super.key,
    required this.index,
    required this.child,
    this.stepDelay = const Duration(milliseconds: 28),
    this.duration = const Duration(milliseconds: 300),
    this.slideOffset = 14,
    this.beginScale = 0.965,
    this.maxStaggerIndex = 9,
  });

  final int index;
  final Widget child;
  final Duration stepDelay;
  final Duration duration;
  final double slideOffset;
  final double beginScale;
  final int maxStaggerIndex;

  @override
  State<BestStaggeredItem> createState() => _BestStaggeredItemState();
}

class _BestStaggeredItemState extends State<BestStaggeredItem>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _anim;
  bool _started = false;

  @override
  void initState() {
    super.initState();
    final clampedIndex = widget.index.clamp(0, widget.maxStaggerIndex);
    final delayMs = widget.stepDelay.inMilliseconds * clampedIndex;
    final totalMs = delayMs + widget.duration.inMilliseconds;
    _controller = AnimationController(
      vsync: this,
      duration: Duration(milliseconds: totalMs > 0 ? totalMs : 1),
    );
    final start = totalMs > 0 ? (delayMs / totalMs).clamp(0.0, 0.85) : 0.0;
    _anim = CurvedAnimation(
      parent: _controller,
      curve: Interval(start, 1.0, curve: BestMotion.springCurve),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (BestMotionPolicy.reduced(context)) {
      _controller.value = 1;
    } else {
      _controller.forward();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _anim,
      child: widget.child,
      builder: (BuildContext context, Widget? child) {
        final t = _anim.value.clamp(0.0, 1.0);
        final scale = widget.beginScale + (1.0 - widget.beginScale) * t;
        return Opacity(
          opacity: t,
          child: Transform.translate(
            offset: Offset(0, (1.0 - t) * widget.slideOffset),
            child: Transform.scale(scale: scale, child: child),
          ),
        );
      },
    );
  }
}

/// One-shot lush elastic entrance for hero emblems (such as the empty library
/// 3D book badge). Completes cleanly so `pumpAndSettle()` never stalls.
class BestAmbientFloat extends StatefulWidget {
  const BestAmbientFloat({
    super.key,
    required this.child,
    this.duration = const Duration(milliseconds: 520),
  });

  final Widget child;
  final Duration duration;

  @override
  State<BestAmbientFloat> createState() => _BestAmbientFloatState();
}

class _BestAmbientFloatState extends State<BestAmbientFloat>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  late final Animation<double> _scale;
  late final Animation<double> _fade;
  bool _started = false;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(vsync: this, duration: widget.duration);
    _scale = Tween<double>(
      begin: 0.84,
      end: 1.0,
    ).animate(CurvedAnimation(parent: _controller, curve: Curves.easeOutBack));
    _fade = CurvedAnimation(
      parent: _controller,
      curve: const Interval(0.0, 0.7, curve: Curves.easeOut),
    );
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_started) return;
    _started = true;
    if (BestMotionPolicy.reduced(context)) {
      _controller.value = 1;
    } else {
      _controller.forward();
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      child: widget.child,
      builder: (BuildContext context, Widget? child) {
        return Opacity(
          opacity: _fade.value.clamp(0.0, 1.0),
          child: Transform.scale(scale: _scale.value, child: child),
        );
      },
    );
  }
}

/// Option descriptor for [BestSlidingPillSwitch].
class BestPillOption<T> {
  const BestPillOption({
    required this.value,
    required this.label,
    this.key,
    this.badge = 0,
  });

  final T value;
  final String label;
  final Key? key;
  final int badge;
}

/// Luxury animated pill segmented control with a glowing cobalt sliding capsule.
class BestSlidingPillSwitch<T> extends StatelessWidget {
  const BestSlidingPillSwitch({
    super.key,
    required this.options,
    required this.selected,
    required this.onSelected,
    this.height = 38,
    this.expand = false,
  });

  final List<BestPillOption<T>> options;
  final T selected;
  final ValueChanged<T> onSelected;
  final double height;
  final bool expand;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isDark = theme.brightness == Brightness.dark;
    final duration = BestMotionPolicy.of(context, BestMotion.normal);

    final row = Row(
      mainAxisSize: expand ? MainAxisSize.max : MainAxisSize.min,
      children: [
        for (final option in options)
          _buildSegment(
            context,
            theme,
            scheme,
            isDark,
            duration,
            option,
            option.value == selected,
          ),
      ],
    );

    return Container(
      height: height,
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(
        color: isDark
            ? scheme.surfaceContainerLow
            : scheme.surfaceContainerHigh.withValues(alpha: 0.8),
        borderRadius: BorderRadius.circular(BestRadius.pill),
        border: Border.all(
          color: isDark
              ? Colors.white.withValues(alpha: 0.08)
              : scheme.outlineVariant,
          width: 0.9,
        ),
      ),
      child: row,
    );
  }

  Widget _buildSegment(
    BuildContext context,
    ThemeData theme,
    ColorScheme scheme,
    bool isDark,
    Duration duration,
    BestPillOption<T> option,
    bool isSelected,
  ) {
    final pill = Semantics(
      button: true,
      selected: isSelected,
      child: InkWell(
        key: option.key,
        onTap: () {
          if (!isSelected) {
            BestHaptics.tab();
            onSelected(option.value);
          }
        },
        borderRadius: BorderRadius.circular(BestRadius.pill),
        child: AnimatedContainer(
          duration: duration,
          curve: BestMotion.springCurve,
          alignment: Alignment.center,
          padding: const EdgeInsets.symmetric(horizontal: 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(BestRadius.pill),
            gradient: isSelected
                ? LinearGradient(
                    begin: Alignment.topCenter,
                    end: Alignment.bottomCenter,
                    colors: [
                      Color.lerp(scheme.primary, Colors.white, 0.08) ??
                          scheme.primary,
                      scheme.primary,
                    ],
                  )
                : null,
            boxShadow: isSelected
                ? [
                    BoxShadow(
                      color: scheme.primary.withValues(
                        alpha: isDark ? 0.42 : 0.28,
                      ),
                      blurRadius: 12,
                      offset: const Offset(0, 3),
                    ),
                  ]
                : null,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Flexible(
                child: Text(
                  option.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelMedium?.copyWith(
                    fontSize: 12.5,
                    fontWeight: isSelected ? FontWeight.w800 : FontWeight.w600,
                    color: isSelected
                        ? scheme.onPrimary
                        : scheme.onSurfaceVariant,
                  ),
                ),
              ),
              if (option.badge > 0) ...[
                const SizedBox(width: 6),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 6,
                    vertical: 1,
                  ),
                  decoration: BoxDecoration(
                    color: isSelected
                        ? scheme.onPrimary.withValues(alpha: 0.22)
                        : scheme.primary.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(BestRadius.pill),
                  ),
                  child: Text(
                    option.badge > 99 ? '99+' : '${option.badge}',
                    style: theme.textTheme.labelSmall?.copyWith(
                      fontSize: 10,
                      fontWeight: FontWeight.w800,
                      color: isSelected ? scheme.onPrimary : scheme.primary,
                      fontFeatures: BestType.tabularFigures,
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    );
    return expand ? Expanded(child: pill) : pill;
  }
}

/// Full-width flagship primary CTA button with vertical cobalt gradient,
/// subtle top specular highlight, soft outer glow, and spring press feedback.
class BestGlowButton extends StatelessWidget {
  const BestGlowButton({
    super.key,
    required this.onPressed,
    required this.icon,
    required this.label,
    this.subtitle,
    this.height = 52,
    this.radius = BestRadius.lg,
  });

  final VoidCallback? onPressed;
  final IconData icon;
  final String label;
  final String? subtitle;
  final double height;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final enabled = onPressed != null;
    final isDark = theme.brightness == Brightness.dark;
    final topColor =
        Color.lerp(scheme.primary, Colors.white, 0.12) ?? scheme.primary;
    final bottomColor =
        Color.lerp(scheme.primary, Colors.black, 0.12) ?? scheme.primary;

    return Semantics(
      button: true,
      enabled: enabled,
      label: subtitle == null ? label : '$label, $subtitle',
      child: AnimatedOpacity(
        duration: BestMotion.fast,
        opacity: enabled ? 1.0 : 0.45,
        child: Container(
          width: double.infinity,
          constraints: BoxConstraints(minHeight: height),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(radius),
            gradient: LinearGradient(
              begin: Alignment.topCenter,
              end: Alignment.bottomCenter,
              colors: [topColor, bottomColor],
            ),
            border: Border.all(
              color: Colors.white.withValues(alpha: 0.20),
              width: 0.85,
            ),
            boxShadow: enabled
                ? [
                    BoxShadow(
                      color: scheme.primary.withValues(
                        alpha: isDark ? 0.36 : 0.24,
                      ),
                      blurRadius: 18,
                      spreadRadius: -2,
                      offset: const Offset(0, 7),
                    ),
                  ]
                : null,
          ),
          child: FilledButton(
            onPressed: onPressed,
            style: FilledButton.styleFrom(
              backgroundColor: Colors.transparent,
              disabledBackgroundColor: Colors.transparent,
              shadowColor: Colors.transparent,
              surfaceTintColor: Colors.transparent,
              foregroundColor: scheme.onPrimary,
              disabledForegroundColor: scheme.onPrimary,
              minimumSize: Size(double.infinity, height),
              padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(radius),
              ),
            ),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 20, color: scheme.onPrimary),
                const SizedBox(width: 10),
                Flexible(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.center,
                    children: [
                      Text(
                        label,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.titleSmall?.copyWith(
                          color: scheme.onPrimary,
                          fontWeight: FontWeight.w800,
                          fontSize: 14.5,
                          height: 1.15,
                        ),
                      ),
                      if (subtitle != null && subtitle!.isNotEmpty) ...[
                        const SizedBox(height: 2),
                        Text(
                          subtitle!,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelSmall?.copyWith(
                            color: scheme.onPrimary.withValues(alpha: 0.86),
                            fontWeight: FontWeight.w600,
                            fontSize: 11.5,
                            height: 1.15,
                          ),
                        ),
                      ],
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
}
