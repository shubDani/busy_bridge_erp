import 'package:flutter/material.dart';

/// Centralized responsive design breakpoints and layout builder.
///
/// Breakpoints:
/// - Mobile: < 650 px (Phones)
/// - Tablet: 650 px .. 1024 px (Tablets / Foldables)
/// - Desktop: >= 1024 px (Laptops / PCs)
class ResponsiveLayout extends StatelessWidget {
  final Widget mobile;
  final Widget? tablet;
  final Widget desktop;

  const ResponsiveLayout({
    super.key,
    required this.mobile,
    this.tablet,
    required this.desktop,
  });

  /// True if device width is less than 650px (Phone).
  static bool isMobile(BuildContext context) =>
      MediaQuery.sizeOf(context).width < 650;

  /// True if device width is between 650px and 1024px (Tablet).
  static bool isTablet(BuildContext context) {
    final width = MediaQuery.sizeOf(context).width;
    return width >= 650 && width < 1024;
  }

  /// True if device width is at least 1024px (Desktop/PC).
  static bool isDesktop(BuildContext context) =>
      MediaQuery.sizeOf(context).width >= 1024;

  /// True if width is less than 1024px (Mobile or Tablet).
  static bool isSmallScreen(BuildContext context) =>
      MediaQuery.sizeOf(context).width < 1024;

  /// Helper to pick a value based on the current screen size.
  static T value<T>(
    BuildContext context, {
    required T mobile,
    T? tablet,
    required T desktop,
  }) {
    final width = MediaQuery.sizeOf(context).width;
    if (width >= 1024) return desktop;
    if (width >= 650) return tablet ?? mobile;
    return mobile;
  }

  /// Helper to constrain dialog widths to avoid overflow on mobile.
  static double dialogWidth(BuildContext context, {double maxWidth = 550}) {
    final screenWidth = MediaQuery.sizeOf(context).width;
    return screenWidth < (maxWidth + 32) ? (screenWidth * 0.92) : maxWidth;
  }

  /// Helper to constrain dialog heights to avoid vertical clipping.
  static double dialogHeight(BuildContext context, {double maxHeight = 600}) {
    final screenHeight = MediaQuery.sizeOf(context).height;
    return screenHeight < (maxHeight + 64) ? (screenHeight * 0.8) : maxHeight;
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        if (constraints.maxWidth >= 1024) {
          return desktop;
        } else if (constraints.maxWidth >= 650) {
          return tablet ?? mobile;
        } else {
          return mobile;
        }
      },
    );
  }
}