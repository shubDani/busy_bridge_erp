import 'package:flutter/material.dart';

/// High-performance modern Apple Glass container/card:
/// Luminous hardware-accelerated frosted acrylic gradient with specular white border.
class AppleGlassCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry? padding;
  final EdgeInsetsGeometry? margin;
  final BorderRadius? borderRadius;
  final Color? tintColor;
  final VoidCallback? onTap;
  final bool isAlert;
  final Border? customBorder;

  const AppleGlassCard({
    super.key,
    required this.child,
    this.padding,
    this.margin,
    this.borderRadius,
    this.tintColor,
    this.onTap,
    this.isAlert = false,
    this.customBorder,
    double blurSigma = 0.0, // Retained for API compatibility
  });

  @override
  Widget build(BuildContext context) {
    final radius = borderRadius ?? BorderRadius.circular(16);

    Widget content = child;
    if (padding != null) {
      content = Padding(padding: padding!, child: content);
    }

    final decoration = BoxDecoration(
      gradient: LinearGradient(
        begin: Alignment.topLeft,
        end: Alignment.bottomRight,
        colors: isAlert
            ? const [
                Color(0xFFFFECEB),
                Color(0xFFFFDCDA),
              ]
            : [
                (tintColor ?? Colors.white).withValues(alpha: 0.92),
                (tintColor ?? Colors.white).withValues(alpha: 0.76),
              ],
      ),
      borderRadius: radius,
      border: customBorder ??
          Border.all(
            color: isAlert
                ? const Color(0xFFFF3B30).withValues(alpha: 0.5)
                : Colors.white.withValues(alpha: 0.90),
            width: 1.0,
          ),
      boxShadow: [
        BoxShadow(
          color: const Color(0xFF007AFF).withValues(alpha: 0.05),
          blurRadius: 14,
          offset: const Offset(0, 4),
        ),
        BoxShadow(
          color: Colors.black.withValues(alpha: 0.025),
          blurRadius: 4,
          offset: const Offset(0, 1),
        ),
      ],
    );

    final cardBody = Container(
      decoration: decoration,
      child: content,
    );

    return RepaintBoundary(
      child: _wrapInteraction(cardBody, radius),
    );
  }

  Widget _wrapInteraction(Widget body, BorderRadius radius) {
    Widget result = body;
    if (onTap != null) {
      result = Material(
        color: Colors.transparent,
        borderRadius: radius,
        child: InkWell(
          onTap: onTap,
          borderRadius: radius,
          child: body,
        ),
      );
    }
    if (margin != null) {
      result = Padding(padding: margin!, child: result);
    }
    return result;
  }
}
