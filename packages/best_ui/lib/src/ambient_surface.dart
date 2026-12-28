import 'package:flutter/material.dart';

/// Surface wrapper kept as a clean pass-through with ambient radial glows
/// disabled so dark screens stay flat, high-contrast, and free of neon blobs.
class BestAmbientSurface extends StatelessWidget {
  const BestAmbientSurface({
    super.key,
    this.intensity = 1.0,
    required this.child,
  });

  /// Retained for API compatibility with existing callers.
  final double intensity;
  final Widget child;

  @override
  Widget build(BuildContext context) => child;
}
