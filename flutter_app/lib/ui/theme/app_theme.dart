import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';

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

/// Modern minimalistic zinc + switchable accent glassy palette.
/// Headings (h1–h4): Plus Jakarta Sans
/// Body & UI text: DM Sans
/// Codes, passphrases, timers & numbers: JetBrains Mono (tabular figures)
class AppTheme {
  static const Color bgLight = Color(0xFFF7F7F8);
  static const Color cardLight = Colors.white;
  static const Color inputLight = Color(0xFFF4F4F5);
  static const Color borderLight = Color(0xFFE4E4E7);

  static const Color bgDark = Color(0xFF090A0D);
  static const Color cardDark = Color(0xFF111318);
  static const Color inputDark = Color(0xFF161920);
  static const Color borderDark = Color(0xFF23262F);

  static const double radiusControl = 12.0; // Inputs & buttons
  static const double radiusCard = 16.0; // Cards & chat bubbles
  static const double radiusModal = 24.0; // Centered modals & sheets

  static const Curve snappyCurve = Cubic(0.16, 1.0, 0.3, 1.0);
  static const Duration snappyDuration = Duration(milliseconds: 190);

  /// Respects OS "Remove animations" / prefers-reduced-motion.
  static Duration motionDuration(
    BuildContext context, [
    Duration normal = snappyDuration,
  ]) {
    final disable = MediaQuery.maybeOf(context)?.disableAnimations ?? false;
    return disable ? Duration.zero : normal;
  }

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

  /// Headings (h1–h4): Plus Jakarta Sans
  static TextStyle headingStyle(
    BuildContext context, {
    double fontSize = 18,
    FontWeight fontWeight = FontWeight.w700,
    double letterSpacing = -0.35,
    double? height,
    Color? color,
  }) {
    return GoogleFonts.plusJakartaSans(
      fontSize: fontSize,
      fontWeight: fontWeight,
      letterSpacing: letterSpacing,
      height: height,
      color: color ?? Theme.of(context).colorScheme.onSurface,
    );
  }

  /// Body & UI text helper: DM Sans
  static TextStyle uiStyle(
    BuildContext context, {
    double fontSize = 13.5,
    FontWeight fontWeight = FontWeight.w500,
    double? height,
    Color? color,
    TextDecoration? decoration,
  }) {
    return GoogleFonts.dmSans(
      fontSize: fontSize,
      fontWeight: fontWeight,
      height: height,
      color: color ?? Theme.of(context).colorScheme.onSurface,
      decoration: decoration,
    );
  }

  /// Codes, passphrases, timers, & numbers: JetBrains Mono with tabular figures
  static TextStyle monoStyle(
    BuildContext context, {
    double fontSize = 12,
    FontWeight fontWeight = FontWeight.w500,
    Color? color,
    double? letterSpacing,
  }) {
    return GoogleFonts.jetBrainsMono(
      fontSize: fontSize,
      fontWeight: fontWeight,
      letterSpacing: letterSpacing,
      color: color ?? Theme.of(context).colorScheme.onSurface,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
  }

  static TextTheme _buildTextTheme({
    required Brightness brightness,
    required Color fg,
    required Color muted,
  }) {
    final base = brightness == Brightness.dark
        ? ThemeData.dark().textTheme
        : ThemeData.light().textTheme;
    final dmBase = GoogleFonts.dmSansTextTheme(base);

    return dmBase.copyWith(
      displayLarge: GoogleFonts.plusJakartaSans(
        fontSize: 40,
        fontWeight: FontWeight.w800,
        letterSpacing: -1.2,
        height: 1.08,
        color: fg,
      ),
      displayMedium: GoogleFonts.plusJakartaSans(
        fontSize: 34,
        fontWeight: FontWeight.w700,
        letterSpacing: -1.0,
        height: 1.1,
        color: fg,
      ),
      displaySmall: GoogleFonts.plusJakartaSans(
        fontSize: 28,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.8,
        height: 1.12,
        color: fg,
      ),
      headlineLarge: GoogleFonts.plusJakartaSans(
        fontSize: 30,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.9,
        height: 1.1,
        color: fg,
      ),
      headlineMedium: GoogleFonts.plusJakartaSans(
        fontSize: 26,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.75,
        height: 1.14,
        color: fg,
      ),
      headlineSmall: GoogleFonts.plusJakartaSans(
        fontSize: 21,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.5,
        height: 1.2,
        color: fg,
      ),
      titleLarge: GoogleFonts.plusJakartaSans(
        fontSize: 18.5,
        fontWeight: FontWeight.w700,
        letterSpacing: -0.4,
        color: fg,
      ),
      titleMedium: GoogleFonts.plusJakartaSans(
        fontSize: 15.5,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.25,
        color: fg,
      ),
      titleSmall: GoogleFonts.plusJakartaSans(
        fontSize: 13.5,
        fontWeight: FontWeight.w600,
        letterSpacing: -0.15,
        color: fg,
      ),
      bodyLarge: GoogleFonts.dmSans(
        fontSize: 15,
        color: fg,
        height: 1.45,
      ),
      bodyMedium: GoogleFonts.dmSans(
        fontSize: 14,
        color: fg,
        height: 1.45,
      ),
      bodySmall: GoogleFonts.dmSans(
        fontSize: 12,
        color: muted,
        height: 1.38,
      ),
      labelLarge: GoogleFonts.dmSans(
        fontSize: 13.5,
        fontWeight: FontWeight.w600,
        color: fg,
      ),
      labelMedium: GoogleFonts.dmSans(
        fontSize: 12,
        fontWeight: FontWeight.w600,
        color: fg,
      ),
      labelSmall: GoogleFonts.dmSans(
        fontSize: 11,
        fontWeight: FontWeight.w500,
        color: muted,
      ),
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
      textTheme: _buildTextTheme(
        brightness: Brightness.light,
        fg: fg,
        muted: muted,
      ),
      iconTheme: const IconThemeData(color: fg),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: fg,
          textStyle: GoogleFonts.dmSans(
            fontWeight: FontWeight.w600,
            fontSize: 13,
          ),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        height: 64,
        backgroundColor: Colors.white.withValues(alpha: 0.86),
        indicatorColor: accent.withValues(alpha: 0.14),
        surfaceTintColor: Colors.transparent,
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return GoogleFonts.dmSans(
            fontSize: 11,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            color: selected ? fg : muted,
          );
        }),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return IconThemeData(
            size: 20,
            color: selected ? fg : muted,
          );
        }),
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: Colors.white.withValues(alpha: 0.84),
        foregroundColor: fg,
        iconTheme: const IconThemeData(color: fg),
        actionsIconTheme: const IconThemeData(color: fg),
        titleTextStyle: GoogleFonts.plusJakartaSans(
          color: fg,
          fontSize: 15.5,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.3,
        ),
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
      ),
      cardTheme: CardThemeData(
        color: Colors.white.withValues(alpha: 0.94),
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: borderLight.withValues(alpha: 0.9)),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: Colors.white.withValues(alpha: 0.98),
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(radiusModal)),
        ),
      ),
      scrollbarTheme: ScrollbarThemeData(
        thickness: const WidgetStatePropertyAll(3.5),
        radius: const Radius.circular(99),
        thumbColor: WidgetStatePropertyAll(fg.withValues(alpha: 0.18)),
        trackColor: const WidgetStatePropertyAll(Colors.transparent),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: cardLight,
        surfaceTintColor: Colors.transparent,
        titleTextStyle: GoogleFonts.plusJakartaSans(
          color: fg,
          fontSize: 18,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.3,
        ),
        contentTextStyle: GoogleFonts.dmSans(
          color: muted,
          fontSize: 14,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radiusModal),
          side: const BorderSide(color: borderLight),
        ),
      ),
      dropdownMenuTheme: DropdownMenuThemeData(
        textStyle: GoogleFonts.dmSans(color: fg, fontSize: 13.5),
        menuStyle: const MenuStyle(
          backgroundColor: WidgetStatePropertyAll(cardLight),
          surfaceTintColor: WidgetStatePropertyAll(Colors.transparent),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: Colors.white.withValues(alpha: 0.94),
        hintStyle: GoogleFonts.dmSans(
          color: const Color(0xFF71717A),
          fontSize: 13.5,
        ),
        labelStyle: GoogleFonts.dmSans(color: muted, fontSize: 13),
        floatingLabelStyle: GoogleFonts.dmSans(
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
          return GoogleFonts.dmSans(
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
            return Colors.white.withValues(alpha: 0.9);
          }),
          foregroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.selected)) return chipSelectedFg;
            if (states.contains(WidgetState.disabled)) return muted;
            return fg;
          }),
          side: const WidgetStatePropertyAll(BorderSide(color: borderLight)),
          textStyle: WidgetStatePropertyAll(
            GoogleFonts.dmSans(fontSize: 12.5, fontWeight: FontWeight.w600),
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
          textStyle: GoogleFonts.dmSans(
            fontWeight: FontWeight.w600,
            fontSize: 13.5,
          ),
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: fg,
          disabledForegroundColor: const Color(0xFF9CA3AF),
          backgroundColor: Colors.white.withValues(alpha: 0.85),
          side: const BorderSide(color: borderLight),
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
          textStyle: GoogleFonts.dmSans(
            fontWeight: FontWeight.w600,
            fontSize: 13,
          ),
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
    const tonalBg = Color(0xFF1A1D25);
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
      textTheme: _buildTextTheme(
        brightness: Brightness.dark,
        fg: fg,
        muted: muted,
      ),
      iconTheme: const IconThemeData(color: fg),
      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: fg,
          textStyle: GoogleFonts.dmSans(
            fontWeight: FontWeight.w600,
            fontSize: 13,
          ),
        ),
      ),
      navigationBarTheme: NavigationBarThemeData(
        height: 64,
        backgroundColor: cardDark.withValues(alpha: 0.86),
        indicatorColor: accent.withValues(alpha: 0.16),
        surfaceTintColor: Colors.transparent,
        labelTextStyle: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return GoogleFonts.dmSans(
            fontSize: 11,
            fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
            color: selected ? fg : muted,
          );
        }),
        iconTheme: WidgetStateProperty.resolveWith((states) {
          final selected = states.contains(WidgetState.selected);
          return IconThemeData(
            size: 20,
            color: selected ? fg : muted,
          );
        }),
      ),
      appBarTheme: AppBarTheme(
        backgroundColor: cardDark.withValues(alpha: 0.80),
        foregroundColor: fg,
        iconTheme: const IconThemeData(color: fg),
        actionsIconTheme: const IconThemeData(color: fg),
        titleTextStyle: GoogleFonts.plusJakartaSans(
          color: fg,
          fontSize: 15.5,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.3,
        ),
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
      ),
      cardTheme: CardThemeData(
        color: cardDark.withValues(alpha: 0.88),
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: Colors.white.withValues(alpha: 0.08)),
        ),
      ),
      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: cardDark.withValues(alpha: 0.96),
        surfaceTintColor: Colors.transparent,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(radiusModal)),
        ),
      ),
      scrollbarTheme: ScrollbarThemeData(
        thickness: const WidgetStatePropertyAll(3.5),
        radius: const Radius.circular(99),
        thumbColor: WidgetStatePropertyAll(fg.withValues(alpha: 0.22)),
        trackColor: const WidgetStatePropertyAll(Colors.transparent),
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: cardDark,
        surfaceTintColor: Colors.transparent,
        titleTextStyle: GoogleFonts.plusJakartaSans(
          color: fg,
          fontSize: 18,
          fontWeight: FontWeight.w700,
          letterSpacing: -0.3,
        ),
        contentTextStyle: GoogleFonts.dmSans(
          color: muted,
          fontSize: 14,
        ),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(radiusModal),
          side: BorderSide(color: Colors.white.withValues(alpha: 0.10)),
        ),
      ),
      dropdownMenuTheme: DropdownMenuThemeData(
        textStyle: GoogleFonts.dmSans(color: fg, fontSize: 13.5),
        menuStyle: const MenuStyle(
          backgroundColor: WidgetStatePropertyAll(cardDark),
          surfaceTintColor: WidgetStatePropertyAll(Colors.transparent),
        ),
      ),
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: inputDark.withValues(alpha: 0.9),
        hintStyle: GoogleFonts.dmSans(
          color: const Color(0xFF71717A),
          fontSize: 13.5,
        ),
        labelStyle: GoogleFonts.dmSans(color: muted, fontSize: 13),
        floatingLabelStyle: GoogleFonts.dmSans(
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
          return GoogleFonts.dmSans(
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
            return inputDark.withValues(alpha: 0.9);
          }),
          foregroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.selected)) return chipSelectedFg;
            if (states.contains(WidgetState.disabled)) return muted;
            return fg;
          }),
          side: WidgetStatePropertyAll(
            BorderSide(color: Colors.white.withValues(alpha: 0.12)),
          ),
          textStyle: WidgetStatePropertyAll(
            GoogleFonts.dmSans(fontSize: 12.5, fontWeight: FontWeight.w600),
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
          textStyle: GoogleFonts.dmSans(
            fontWeight: FontWeight.w600,
            fontSize: 13.5,
          ),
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
          textStyle: GoogleFonts.dmSans(
            fontWeight: FontWeight.w600,
            fontSize: 13,
          ),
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

/// Minimal neutral ambient backdrop keeping surfaces ultra-clean without heavy glow noise.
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
          radius: 1.4,
          colors: isDark
              ? [
                  AppTheme.accent.withValues(alpha: 0.07),
                  const Color(0xFF0A0C10),
                  AppTheme.bgDark,
                ]
              : [
                  AppTheme.accent.withValues(alpha: 0.06),
                  const Color(0xFFF3F4F6),
                  AppTheme.bgLight,
                ],
          stops: const [0.0, 0.45, 1.0],
        ),
      ),
      child: child,
    );
  }
}

/// Crisp 1px hairline-bordered surface. Applies backdrop blur only when explicitly requested
/// (for floating overlays, banners, and map pills) with zero heavy drop shadows.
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
    this.borderRadius = const BorderRadius.all(Radius.circular(16)),
    this.padding,
    this.margin,
    this.blur = 0,
    this.tint,
    this.borderColor,
  });

  @override
  Widget build(BuildContext context) {
    final isDark = Theme.of(context).brightness == Brightness.dark;
    final fill = tint ??
        (blur > 0
            ? (isDark
                ? AppTheme.cardDark.withValues(alpha: 0.80)
                : Colors.white.withValues(alpha: 0.88))
            : (isDark ? AppTheme.cardDark : AppTheme.cardLight));
    final stroke = borderColor ??
        (isDark
            ? Colors.white.withValues(alpha: 0.10)
            : AppTheme.borderLight);

    final surface = Container(
      padding: padding,
      decoration: BoxDecoration(
        color: fill,
        borderRadius: borderRadius,
        border: Border.all(color: stroke, width: 1.0),
      ),
      child: child,
    );

    if (blur <= 0) {
      return Container(margin: margin, child: surface);
    }

    return Container(
      margin: margin,
      child: ClipRRect(
        borderRadius: borderRadius,
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: blur, sigmaY: blur),
          child: surface,
        ),
      ),
    );
  }
}
