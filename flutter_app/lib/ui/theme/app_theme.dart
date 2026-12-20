import 'dart:ui';

import 'package:flutter/material.dart';

/// Curated high-contrast accent palettes that pair cleanly with both Light & Dark zinc surfaces.
enum AccentPreset {
  emerald(
    id: 'emerald',
    label: 'Emerald',
    color: Color(0xFF10B981),
    lightText: Color(0xFF047857),
  ),
  ocean(
    id: 'ocean',
    label: 'Ocean',
    color: Color(0xFF0EA5E9),
    lightText: Color(0xFF0369A1),
  ),
  violet(
    id: 'violet',
    label: 'Violet',
    color: Color(0xFF8B5CF6),
    lightText: Color(0xFF6D28D9),
  ),
  teal(
    id: 'teal',
    label: 'Teal',
    color: Color(0xFF14B8A6),
    lightText: Color(0xFF0F766E),
  ),
  amber(
    id: 'amber',
    label: 'Amber',
    color: Color(0xFFF59E0B),
    lightText: Color(0xFFB45309),
  ),
  rose(
    id: 'rose',
    label: 'Rose',
    color: Color(0xFFF43F5E),
    lightText: Color(0xFFBE123C),
  );

  final String id;
  final String label;
  final Color color;
  final Color lightText;

  const AccentPreset({
    required this.id,
    required this.label,
    required this.color,
    required this.lightText,
  });

  static AccentPreset fromId(String? id) {
    for (final p in AccentPreset.values) {
      if (p.id == id) return p;
    }
    return AccentPreset.emerald;
  }
}

/// Monochrome zinc + switchable accent glassy palette inspired by the P2P Room web app.
/// Explicit foreground/background tokens across every Material 3 widget ensure
/// crisp, high-contrast legibility in both Light and Dark modes.
class AppTheme {
  static const Color bgLight = Color(0xFFF3F4F6);
  static const Color cardLight = Colors.white;
  static const Color inputLight = Color(0xFFF4F4F5);
  static const Color borderLight = Color(0xFFE4E4E7);

  static const Color bgDark = Color(0xFF07080A);
  static const Color cardDark = Color(0xFF101216);
  static const Color inputDark = Color(0xFF15181E);
  static const Color borderDark = Color(0xFF23262E);

  static AccentPreset activeAccent = AccentPreset.emerald;

  static Color get accent => activeAccent.color;
  static Color accentText(bool isDark) =>
      isDark ? activeAccent.color : activeAccent.lightText;

  static const Color danger = Color(0xFFDC2626);
  static const Color info = Color(0xFF3B82F6);

  // Consistent, accessible per-peer palette for group chats, DM pills & call avatars.
  static const List<Color> _peerPaletteDark = [
    Color(0xFF34D399), // Emerald
    Color(0xFF38BDF8), // Sky Blue
    Color(0xFFA78BFA), // Violet
    Color(0xFFFBBF24), // Amber
    Color(0xFFFB7185), // Rose
    Color(0xFF2DD4BF), // Teal
  ];

  static const List<Color> _peerPaletteLight = [
    Color(0xFF047857), // Emerald dark
    Color(0xFF0369A1), // Sky dark
    Color(0xFF6D28D9), // Violet dark
    Color(0xFFB45309), // Amber dark
    Color(0xFFBE123C), // Rose dark
    Color(0xFF0F766E), // Teal dark
  ];

  /// Returns a stable distinct color for a given peer ID (with crisp contrast for light/dark).
  static Color peerColor(String seed, {required bool isDark}) {
    var hash = 2166136261;
    for (var i = 0; i < seed.length; i++) {
      hash ^= seed.codeUnitAt(i);
      hash = (hash * 16777619) & 0x7fffffff;
    }
    final palette = isDark ? _peerPaletteDark : _peerPaletteLight;
    return palette[hash % palette.length];
  }

  static TextStyle monoStyle(
    BuildContext context, {
    double fontSize = 12,
    FontWeight fontWeight = FontWeight.w500,
    Color? color,
  }) {
    return TextStyle(
      fontFamily: 'monospace',
      fontSize: fontSize,
      fontWeight: fontWeight,
      color: color ?? Theme.of(context).colorScheme.onSurface,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
  }

  static ThemeData light({AccentPreset? preset}) {
    if (preset != null) activeAccent = preset;
    final secondaryColor = accent;
    const fg = Color(0xFF09090B);
    const muted = Color(0xFF52525B);
    const tonalBg = Color(0xFFE4E4E7);
    const chipSelectedBg = Color(0xFF09090B);
    const chipSelectedFg = Colors.white;

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.light,
      scaffoldBackgroundColor: bgLight,
      canvasColor: cardLight,
      dividerColor: borderLight,
      colorScheme: ColorScheme.light(
        primary: fg,
        onPrimary: Colors.white,
        primaryContainer: const Color(0xFFE4E4E7),
        onPrimaryContainer: fg,
        secondary: secondaryColor,
        onSecondary: Colors.white,
        secondaryContainer: tonalBg,
        onSecondaryContainer: fg,
        surface: cardLight,
        onSurface: fg,
        onSurfaceVariant: muted,
        surfaceContainerHighest: tonalBg,
        outline: borderLight,
        error: danger,
        onError: Colors.white,
      ),
      textTheme: const TextTheme(
        headlineMedium: TextStyle(
          fontSize: 27,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.8,
          height: 1.12,
          color: fg,
        ),
        titleLarge: TextStyle(
          fontSize: 19,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.4,
          color: fg,
        ),
        titleMedium: TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.2,
          color: fg,
        ),
        titleSmall: TextStyle(
          fontSize: 13.5,
          fontWeight: FontWeight.w600,
          color: fg,
        ),
        bodyLarge: TextStyle(
          fontSize: 15,
          color: fg,
          height: 1.4,
        ),
        bodyMedium: TextStyle(
          fontSize: 14,
          color: fg,
          height: 1.4,
        ),
        bodySmall: TextStyle(
          fontSize: 12,
          color: muted,
          height: 1.35,
        ),
        labelLarge: TextStyle(
          fontSize: 13.5,
          fontWeight: FontWeight.w600,
          color: fg,
        ),
        labelMedium: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: fg,
        ),
        labelSmall: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w500,
          color: muted,
        ),
      ),
      iconTheme: const IconThemeData(color: fg),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: fg,
          textStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        height: 66,
        backgroundColor: Colors.white.withValues(alpha: 0.80),
        indicatorColor: accent.withValues(alpha: 0.16),
        surfaceTintColor: Colors.transparent,
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return TextStyle(
            fontSize: 11,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            color: selected ? fg : muted,
          );
        }),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return IconThemeData(
            size: 21,
            color: selected ? fg : muted,
          );
        }),
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.white.withValues(alpha: 0.78),
        foregroundColor: fg,
        iconTheme: const IconThemeData(color: fg),
        actionsIconTheme: const IconThemeData(color: fg),
        titleTextStyle: const TextStyle(
          color: fg,
          fontSize: 15.5,
          fontWeight: FontWeight.w700,
        ),
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
      ),
      cardTheme: CardThemeData(
        color: Colors.white.withValues(alpha: 0.86),
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: borderLight.withValues(alpha: 0.95)),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: Colors.white.withValues(alpha: 0.96),
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: cardLight,
        surfaceTintColor: Colors.transparent,
        titleTextStyle: const TextStyle(
          color: fg,
          fontSize: 18,
          fontWeight: FontWeight.w700,
        ),
        contentTextStyle: const TextStyle(
          color: muted,
          fontSize: 14,
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      ),
      dropdownMenuTheme: DropdownMenuThemeData(
        textStyle: const TextStyle(color: fg, fontSize: 13.5),
        menuStyle: MenuStyle(
          backgroundColor: const WidgetStatePropertyAll(cardLight),
          surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: Colors.white.withValues(alpha: 0.90),
        hintStyle: const TextStyle(color: Color(0xFF71717A), fontSize: 13.5),
        labelStyle: const TextStyle(color: muted, fontSize: 13),
        floatingLabelStyle: const TextStyle(
          color: fg,
          fontSize: 13,
          fontWeight: FontWeight.w600,
        ),
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: borderLight),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: borderLight),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: fg, width: 1.4),
        ),
      ),
      chipTheme: ChipThemeData(
        brightness: Brightness.light,
        color: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return chipSelectedBg;
          if (states.contains(WidgetState.disabled)) {
            return const Color(0xFFF4F4F5);
          }
          return Colors.white;
        }),
        backgroundColor: Colors.white,
        selectedColor: chipSelectedBg,
        disabledColor: const Color(0xFFF4F4F5),
        checkmarkColor: chipSelectedFg,
        side: const BorderSide(color: borderLight),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        labelStyle: WidgetStateTextStyle.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          final disabled = states.contains(WidgetState.disabled);
          return TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: disabled
                ? muted
                : (selected ? chipSelectedFg : fg),
          );
        }),
        iconTheme: const IconThemeData(color: fg, size: 17),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          backgroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.selected)) return chipSelectedBg;
            if (states.contains(WidgetState.disabled)) {
              return const Color(0xFFF4F4F5);
            }
            return Colors.white.withValues(alpha: 0.85);
          }),
          foregroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.selected)) return chipSelectedFg;
            if (states.contains(WidgetState.disabled)) return muted;
            return fg;
          }),
          side: const WidgetStatePropertyAll(BorderSide(color: borderLight)),
          textStyle: const WidgetStatePropertyAll(
            TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
          ),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: fg,
          foregroundColor: Colors.white,
          disabledBackgroundColor: const Color(0xFFE4E4E7),
          disabledForegroundColor: const Color(0xFF71717A),
          elevation: 0,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          textStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: fg,
          disabledForegroundColor: const Color(0xFF9CA3AF),
          backgroundColor: Colors.white.withValues(alpha: 0.78),
          side: const BorderSide(color: borderLight),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          textStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        ),
      ),
    );
  }

  static ThemeData dark({AccentPreset? preset}) {
    if (preset != null) activeAccent = preset;
    final secondaryColor = accent;
    const fg = Color(0xFFF4F5F7);
    const muted = Color(0xFFA1A1AA);
    const tonalBg = Color(0xFF1E222B);
    const chipSelectedBg = Color(0xFFF4F5F7);
    const chipSelectedFg = Color(0xFF09090B);

    return ThemeData(
      useMaterial3: true,
      brightness: Brightness.dark,
      scaffoldBackgroundColor: bgDark,
      canvasColor: cardDark,
      dividerColor: borderDark,
      colorScheme: ColorScheme.dark(
        primary: fg,
        onPrimary: const Color(0xFF09090B),
        primaryContainer: tonalBg,
        onPrimaryContainer: fg,
        secondary: secondaryColor,
        onSecondary: const Color(0xFF09090B),
        secondaryContainer: tonalBg,
        onSecondaryContainer: fg,
        surface: cardDark,
        onSurface: fg,
        onSurfaceVariant: muted,
        surfaceContainerHighest: tonalBg,
        outline: borderDark,
        error: danger,
        onError: Colors.white,
      ),
      textTheme: const TextTheme(
        headlineMedium: TextStyle(
          fontSize: 27,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.8,
          height: 1.12,
          color: fg,
        ),
        titleLarge: TextStyle(
          fontSize: 19,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.4,
          color: fg,
        ),
        titleMedium: TextStyle(
          fontSize: 15,
          fontWeight: FontWeight.w600,
          letterSpacing: -0.2,
          color: fg,
        ),
        titleSmall: TextStyle(
          fontSize: 13.5,
          fontWeight: FontWeight.w600,
          color: fg,
        ),
        bodyLarge: TextStyle(
          fontSize: 15,
          color: fg,
          height: 1.4,
        ),
        bodyMedium: TextStyle(
          fontSize: 14,
          color: fg,
          height: 1.4,
        ),
        bodySmall: TextStyle(
          fontSize: 12,
          color: muted,
          height: 1.35,
        ),
        labelLarge: TextStyle(
          fontSize: 13.5,
          fontWeight: FontWeight.w600,
          color: fg,
        ),
        labelMedium: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: fg,
        ),
        labelSmall: TextStyle(
          fontSize: 11,
          fontWeight: FontWeight.w500,
          color: muted,
        ),
      ),
      iconTheme: const IconThemeData(color: fg),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: fg,
          textStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        height: 66,
        backgroundColor: cardDark.withValues(alpha: 0.78),
        indicatorColor: accent.withValues(alpha: 0.18),
        surfaceTintColor: Colors.transparent,
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return TextStyle(
            fontSize: 11,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            color: selected ? fg : muted,
          );
        }),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return IconThemeData(
            size: 21,
            color: selected ? fg : muted,
          );
        }),
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: cardDark.withValues(alpha: 0.72),
        foregroundColor: fg,
        iconTheme: const IconThemeData(color: fg),
        actionsIconTheme: const IconThemeData(color: fg),
        titleTextStyle: const TextStyle(
          color: fg,
          fontSize: 15.5,
          fontWeight: FontWeight.w700,
        ),
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
      ),
      cardTheme: CardThemeData(
        color: cardDark.withValues(alpha: 0.74),
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(20),
          side: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: cardDark.withValues(alpha: 0.94),
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: cardDark,
        surfaceTintColor: Colors.transparent,
        titleTextStyle: const TextStyle(
          color: fg,
          fontSize: 18,
          fontWeight: FontWeight.w700,
        ),
        contentTextStyle: const TextStyle(
          color: muted,
          fontSize: 14,
        ),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      ),
      dropdownMenuTheme: DropdownMenuThemeData(
        textStyle: const TextStyle(color: fg, fontSize: 13.5),
        menuStyle: MenuStyle(
          backgroundColor: const WidgetStatePropertyAll(cardDark),
          surfaceTintColor: const WidgetStatePropertyAll(Colors.transparent),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: inputDark.withValues(alpha: 0.85),
        hintStyle: const TextStyle(color: Color(0xFF71717A), fontSize: 13.5),
        labelStyle: const TextStyle(color: muted, fontSize: 13),
        floatingLabelStyle: const TextStyle(
          color: fg,
          fontSize: 13,
          fontWeight: FontWeight.w600,
        ),
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 13),
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.09)),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: BorderSide(color: Colors.white.withValues(alpha: 0.09)),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: BorderRadius.circular(12),
          borderSide: const BorderSide(color: Color(0xFFD4D4D8), width: 1.4),
        ),
      ),
      chipTheme: ChipThemeData(
        brightness: Brightness.dark,
        color: WidgetStateProperty.resolveWith((states) {
          if (states.contains(WidgetState.selected)) return chipSelectedBg;
          if (states.contains(WidgetState.disabled)) {
            return const Color(0xFF181B22);
          }
          return inputDark;
        }),
        backgroundColor: inputDark,
        selectedColor: chipSelectedBg,
        disabledColor: const Color(0xFF181B22),
        checkmarkColor: chipSelectedFg,
        side: BorderSide(color: Colors.white.withValues(alpha: 0.10)),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
        labelStyle: WidgetStateTextStyle.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          final disabled = states.contains(WidgetState.disabled);
          return TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: disabled
                ? muted
                : (selected ? chipSelectedFg : fg),
          );
        }),
        iconTheme: const IconThemeData(color: fg, size: 17),
      ),
      segmentedButtonTheme: SegmentedButtonThemeData(
        style: ButtonStyle(
          backgroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.selected)) return chipSelectedBg;
            if (states.contains(WidgetState.disabled)) {
              return const Color(0xFF181B22);
            }
            return inputDark.withValues(alpha: 0.85);
          }),
          foregroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.selected)) return chipSelectedFg;
            if (states.contains(WidgetState.disabled)) return muted;
            return fg;
          }),
          side: WidgetStatePropertyAll(
            BorderSide(color: Colors.white.withValues(alpha: 0.12)),
          ),
          textStyle: const WidgetStatePropertyAll(
            TextStyle(fontSize: 12.5, fontWeight: FontWeight.w600),
          ),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
          backgroundColor: fg,
          foregroundColor: const Color(0xFF09090B),
          disabledBackgroundColor: const Color(0xFF27272A),
          disabledForegroundColor: const Color(0xFF71717A),
          elevation: 0,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          textStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: fg,
          disabledForegroundColor: const Color(0xFF52525B),
          backgroundColor: Colors.white.withValues(alpha: 0.04),
          side: BorderSide(color: Colors.white.withValues(alpha: 0.12)),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          textStyle: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
        ),
      ),
    );
  }

  static String formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    if (bytes < 1024 * 1024 * 1024) {
      return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
    }
    return '${(bytes / (1024 * 1024 * 1024)).toStringAsFixed(2)} GB';
  }
}

/// Subtle ambient backdrop so slightly glassy cards read crisply without clutter.
class AmbientBackdrop extends StatelessWidget {
  final Widget child;
  const AmbientBackdrop({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    return DecoratedBox(
      decoration: BoxDecoration(
        color: isDark ? AppTheme.bgDark : AppTheme.bgLight,
        gradient: RadialGradient(
          center: const Alignment(-0.85, -0.95),
          radius: 1.35,
          colors: isDark
              ? [
                  AppTheme.accent.withValues(alpha: 0.10),
                  const Color(0xFF0A0D12),
                  AppTheme.bgDark,
                ]
              : [
                  AppTheme.accent.withValues(alpha: 0.09),
                  const Color(0xFFEEF1F4),
                  AppTheme.bgLight,
                ],
          stops: const [0.0, 0.45, 1.0],
        ),
      ),
      child: child,
    );
  }
}

/// Lightweight frosted glass surface matching the web HTML's subtle blur + hairline border.
class GlassSurface extends StatelessWidget {
  final Widget child;
  final BorderRadius borderRadius;
  final EdgeInsetsGeometry? padding;
  final EdgeInsetsGeometry? margin;
  final double blur;
  final Color? tint;
  final Color? borderColor;

  const GlassSurface({
    super.key,
    required this.child,
    this.borderRadius = const BorderRadius.all(Radius.circular(20)),
    this.padding,
    this.margin,
    this.blur = 12,
    this.tint,
    this.borderColor,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fill = tint ??
        (isDark
            ? AppTheme.cardDark.withValues(alpha: 0.72)
            : Colors.white.withValues(alpha: 0.84));
    final stroke = borderColor ??
        (isDark
            ? Colors.white.withValues(alpha: 0.09)
            : Colors.black.withValues(alpha: 0.08));

    return Container(
      margin: margin,
      decoration: BoxDecoration(
        borderRadius: borderRadius,
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: isDark ? 0.24 : 0.045),
            blurRadius: 18,
            offset: const Offset(0, 6),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: borderRadius,
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: blur, sigmaY: blur),
          child: Container(
            padding: padding,
            decoration: BoxDecoration(
              color: fill,
              borderRadius: borderRadius,
              border: Border.all(color: stroke),
            ),
            child: child,
          ),
        ),
      ),
    );
  }
}
