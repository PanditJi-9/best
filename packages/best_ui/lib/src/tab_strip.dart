import 'package:flutter/material.dart';

import 'tokens.dart';

/// A horizontally scrolling strip of tabs with a smooth spring sliding
/// underline indicator and subtle haptic feedback on tap.
///
/// Respects [BestMotionPolicy.reduced] with instant indicator cuts.
class BestTabStrip extends StatefulWidget {
  const BestTabStrip({
    super.key,
    required this.tabs,
    required this.selectedIndex,
    required this.onSelected,
    this.padding,
  });

  final List<String> tabs;
  final int selectedIndex;
  final ValueChanged<int> onSelected;
  final EdgeInsetsGeometry? padding;

  @override
  State<BestTabStrip> createState() => _BestTabStripState();
}

class _BestTabStripState extends State<BestTabStrip> {
  final GlobalKey _stackKey = GlobalKey();
  late List<GlobalKey> _tabKeys;
  double? _indicatorLeft;
  double? _indicatorWidth;

  @override
  void initState() {
    super.initState();
    _tabKeys = List<GlobalKey>.generate(widget.tabs.length, (_) => GlobalKey());
    _scheduleMeasure();
  }

  @override
  void didUpdateWidget(covariant BestTabStrip oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.tabs.length != widget.tabs.length) {
      _tabKeys = List<GlobalKey>.generate(
        widget.tabs.length,
        (_) => GlobalKey(),
      );
      _indicatorLeft = null;
      _indicatorWidth = null;
      _scheduleMeasure();
    } else if (oldWidget.selectedIndex != widget.selectedIndex) {
      _scheduleMeasure();
    }
  }

  void _scheduleMeasure() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final index = widget.selectedIndex;
      if (index < 0 || index >= _tabKeys.length) return;
      final tabContext = _tabKeys[index].currentContext;
      final stackContext = _stackKey.currentContext;
      if (tabContext == null || stackContext == null) return;
      final tabBox = tabContext.findRenderObject() as RenderBox?;
      final stackBox = stackContext.findRenderObject() as RenderBox?;
      if (tabBox == null ||
          stackBox == null ||
          !tabBox.attached ||
          !stackBox.attached) {
        return;
      }
      final offset = tabBox.localToGlobal(Offset.zero, ancestor: stackBox);
      final left = offset.dx + BestSpace.sm;
      final width = (tabBox.size.width - BestSpace.sm * 2).clamp(
        12.0,
        double.infinity,
      );
      if (_indicatorLeft != left || _indicatorWidth != width) {
        setState(() {
          _indicatorLeft = left;
          _indicatorWidth = width;
        });
      }
    });
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final duration = BestMotionPolicy.of(context, BestMotion.normal);
    final hasIndicator = _indicatorLeft != null && _indicatorWidth != null;

    return SizedBox(
      height: 40,
      child: SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        padding:
            widget.padding ??
            const EdgeInsets.symmetric(horizontal: BestSpace.lg),
        child: Stack(
          key: _stackKey,
          alignment: Alignment.center,
          children: [
            Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (var index = 0; index < widget.tabs.length; index++) ...[
                  if (index > 0) const SizedBox(width: BestSpace.sm),
                  KeyedSubtree(
                    key: _tabKeys[index],
                    child: _BestTab(
                      label: widget.tabs[index],
                      selected: index == widget.selectedIndex,
                      showFallbackUnderline:
                          !hasIndicator && index == widget.selectedIndex,
                      onTap: () {
                        BestHaptics.tab();
                        widget.onSelected(index);
                      },
                    ),
                  ),
                ],
              ],
            ),
            if (hasIndicator)
              AnimatedPositioned(
                duration: duration,
                curve: BestMotion.springCurve,
                left: _indicatorLeft!,
                bottom: 2,
                width: _indicatorWidth!,
                height: 2.5,
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: scheme.primary,
                      borderRadius: BorderRadius.circular(BestRadius.pill),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

class _BestTab extends StatelessWidget {
  const _BestTab({
    required this.label,
    required this.selected,
    required this.showFallbackUnderline,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final bool showFallbackUnderline;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final bg = selected
        ? scheme.primary.withValues(alpha: 0.12)
        : Colors.transparent;
    final fg = selected ? scheme.primary : scheme.onSurfaceVariant;

    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(BestRadius.pill),
      child: InkWell(
        borderRadius: BorderRadius.circular(BestRadius.pill),
        onTap: onTap,
        child: Stack(
          alignment: Alignment.bottomCenter,
          children: [
            Container(
              constraints: const BoxConstraints(
                minWidth: BestLayout.minTouch,
                minHeight: 36,
              ),
              alignment: Alignment.center,
              padding: const EdgeInsets.symmetric(
                horizontal: BestSpace.md,
                vertical: BestSpace.sm,
              ),
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: fg,
                  fontSize: 13,
                  fontWeight: selected ? FontWeight.w600 : FontWeight.w400,
                  fontFamily: BestFontFamily.heading,
                  letterSpacing: 0,
                ),
              ),
            ),
            if (showFallbackUnderline)
              Positioned(
                left: BestSpace.sm,
                right: BestSpace.sm,
                bottom: 2,
                height: 2.5,
                child: IgnorePointer(
                  child: DecoratedBox(
                    decoration: BoxDecoration(
                      color: scheme.primary,
                      borderRadius: BorderRadius.circular(BestRadius.pill),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
