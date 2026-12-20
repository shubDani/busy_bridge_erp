import 'package:flutter/material.dart';

/// Official branding widget for BusyBridge ERP.
class AppBrandLogo extends StatelessWidget {
  final double size;
  final bool isHorizontal;
  final bool isDark;
  final bool showSubtitle;
  final double? fontSize;

  const AppBrandLogo({
    super.key,
    this.size = 42,
    this.isHorizontal = true,
    this.isDark = false,
    this.showSubtitle = true,
    this.fontSize,
  });

  /// Compact emblem icon badge only (for AppBars, Avatars, small spaces)
  const AppBrandLogo.emblem({
    super.key,
    this.size = 38,
  })  : isHorizontal = false,
        isDark = false,
        showSubtitle = false,
        fontSize = null;

  /// Horizontal full logo with Emblem + Brand Typography (for Desktop Sidebars and App Headers)
  const AppBrandLogo.horizontal({
    super.key,
    this.size = 40,
    this.isDark = false,
    this.showSubtitle = true,
    this.fontSize,
  }) : isHorizontal = true;

  @override
  Widget build(BuildContext context) {
    final emblem = _buildEmblem(size);
    if (!isHorizontal) {
      return emblem;
    }

    final primaryTextColor = isDark ? Colors.white : const Color(0xFF0F172A);
    final secondaryTextColor = isDark ? const Color(0xFF94A3B8) : const Color(0xFF475569);

    final double mainFontSize = fontSize ?? (size * 0.40).clamp(12.0, 18.0);
    final double subFontSize = (mainFontSize * 0.48).clamp(8.0, 10.5);

    return FittedBox(
      fit: BoxFit.scaleDown,
      alignment: Alignment.centerLeft,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          emblem,
          const SizedBox(width: 10),
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    'BUSY',
                    style: TextStyle(
                      color: primaryTextColor,
                      fontSize: mainFontSize,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 0.8,
                      height: 1.1,
                    ),
                  ),
                  Text(
                    'BRIDGE',
                    style: TextStyle(
                      color: const Color(0xFF2563EB),
                      fontSize: mainFontSize,
                      fontWeight: FontWeight.w900,
                      letterSpacing: 0.8,
                      height: 1.1,
                    ),
                  ),
                ],
              ),
              if (showSubtitle) ...[
                const SizedBox(height: 2),
                Text(
                  'ENTERPRISE ERP',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: secondaryTextColor,
                    fontSize: subFontSize,
                    fontWeight: FontWeight.w700,
                    letterSpacing: 0.8,
                  ),
                ),
              ],
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildEmblem(double s) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(s * 0.24),
      child: Image.asset(
        'assets/images/logo_emblem.png',
        width: s,
        height: s,
        fit: BoxFit.cover,
        errorBuilder: (ctx, err, stack) => _buildFallbackVectorEmblem(s),
      ),
    );
  }


  Widget _buildFallbackVectorEmblem(double s) {
    return Container(
      width: s,
      height: s,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(s * 0.28),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [
            Color(0xFF2563EB),
            Color(0xFF1D4ED8),
            Color(0xFF1E3A8A),
          ],
        ),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFF2563EB).withValues(alpha: 0.32),
            blurRadius: s * 0.25,
            offset: Offset(0, s * 0.1),
          ),
        ],
      ),
      child: Center(
        child: Icon(
          Icons.hub_rounded,
          size: s * 0.58,
          color: Colors.white,
        ),
      ),
    );
  }
}
