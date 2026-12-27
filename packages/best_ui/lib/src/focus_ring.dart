import 'package:flutter/material.dart';

import 'tokens.dart';

/// Draws a visible focus ring around a control while it (or a descendant)
/// holds keyboard or D-pad focus.
///
/// The ring is painted above the child and never takes pointer events. It is
/// kept as a non-focusable ancestor node so wrapping an already focusable
/// control (InkWell, ListTile, button) never adds a second tab stop.
class BestFocusRing extends StatefulWidget {
  const BestFocusRing({
    super.key,
    required this.child,
    this.borderRadius,
    this.shape,
    this.color,
    this.width = 2.2,
    this.inset = 0,
  }) : assert(borderRadius == null || shape == null);

  final Widget child;

  /// Rounded ring radius. When null a stadium/pill ring is used.
  final BorderRadius? borderRadius;

  /// Explicit shape, e.g. [CircleBorder] for round icon buttons.
  final ShapeBorder? shape;

  /// Defaults to the scheme's primary action colour.
  final Color? color;
  final double width;

  /// Optional inset so the ring sits just inside a tight clip.
  final double inset;

  @override
  State<BestFocusRing> createState() => _BestFocusRingState();
}

class _BestFocusRingState extends State<BestFocusRing> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final color = widget.color ?? Theme.of(context).colorScheme.primary;
    final radius = widget.borderRadius ?? BorderRadius.circular(BestRadius.md);
    return Focus(
      canRequestFocus: false,
      skipTraversal: true,
      onFocusChange: (focused) {
        if (focused == _focused || !mounted) return;
        setState(() => _focused = focused);
      },
      child: Stack(
        fit: StackFit.passthrough,
        clipBehavior: Clip.none,
        children: [
          widget.child,
          if (_focused)
            Positioned.fill(
              child: IgnorePointer(
                child: Padding(
                  padding: EdgeInsets.all(widget.inset),
                  child: DecoratedBox(
                    decoration: ShapeDecoration(
                      shape:
                          widget.shape ??
                          RoundedRectangleBorder(
                            borderRadius: radius,
                            side: BorderSide(color: color, width: widget.width),
                          ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
