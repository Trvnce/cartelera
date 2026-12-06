import 'package:flutter/cupertino.dart' show CupertinoThemeData;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

/// Paleta del rediseño «negro OLED»: negro puro, filetes finos, texto marfil y un único
/// acento amarillo de marquesina para lo activo y lo especial. Los nombres antiguos
/// (cream, amber…) se conservan para que las pantallas secundarias hereden el cambio.
abstract final class AppColors {
  static const bg = Color(0xFF000000);
  static const surface = Color(0xFF0B0B0B);
  static const surfaceHigh = Color(0xFF151515);
  static const surfaceHighest = Color(0xFF1F1F1F);

  /// Filete entre celdas.
  static const outline = Color(0xFF272727);
  static const cream = Color(0xFFF2F2EE);

  /// Texto secundario (rótulos, metadatos).
  static const muted = Color(0xFF93938E);

  /// Lo inactivo: apagado, no oculto.
  static const dim = Color(0xFF555552);

  /// Opción de filtro sin elegir.
  static const option = Color(0xFFD0D0CB);

  /// Texto largo (sinopsis): un punto menos que el marfil.
  static const prose = Color(0xFFEEEEEA);
  static const amber = Color(0xFFFFE600);
  static const onAmber = Color(0xFF000000);
  static const amberContainer = Color(0xFF3A3500);
  static const ok = Color(0xFF7FC98A);
  static const error = Color(0xFFFF8A7A);
}

/// Tipografía del rediseño: Inter Tight apretada para títulos, horas y valores; Geist Mono
/// pequeña en mayúsculas para rótulos y márgenes. Fuentes variables → peso por variación.
abstract final class AppType {
  static const display = 'InterTight';
  static const mono = 'GeistMono';

  static TextStyle tight(double size, {double weight = 700, Color color = AppColors.cream, double height = 1.0, double tracking = -0.02}) =>
      TextStyle(
        fontFamily: display,
        fontSize: size,
        height: height,
        letterSpacing: size * tracking,
        color: color,
        fontWeight: _w(weight),
        fontVariations: [FontVariation('wght', weight)],
      );

  static TextStyle label(double size, {double weight = 500, Color color = AppColors.muted, double tracking = 0.07, double height = 1.2}) =>
      TextStyle(
        fontFamily: mono,
        fontSize: size,
        height: height,
        letterSpacing: size * tracking,
        color: color,
        fontWeight: _w(weight),
        fontVariations: [FontVariation('wght', weight)],
      );

  static TextStyle body(double size, {double weight = 400, Color color = AppColors.cream, double height = 1.45}) => TextStyle(
        fontFamily: display,
        fontSize: size,
        height: height,
        color: color,
        fontWeight: _w(weight),
        fontVariations: [FontVariation('wght', weight)],
      );

  static FontWeight _w(double w) => FontWeight.values[((w / 100).round() - 1).clamp(0, 8)];
}

ThemeData buildTheme() {
  final scheme = ColorScheme.fromSeed(seedColor: AppColors.amber, brightness: Brightness.dark).copyWith(
    primary: AppColors.amber,
    onPrimary: AppColors.onAmber,
    primaryContainer: AppColors.amberContainer,
    onPrimaryContainer: const Color(0xFFFFF5A0),
    secondary: AppColors.amber,
    onSecondary: AppColors.onAmber,
    secondaryContainer: AppColors.surfaceHighest,
    onSecondaryContainer: AppColors.cream,
    surface: AppColors.bg,
    onSurface: AppColors.cream,
    onSurfaceVariant: AppColors.muted,
    surfaceContainerLowest: AppColors.bg,
    surfaceContainerLow: AppColors.surface,
    surfaceContainer: AppColors.surface,
    surfaceContainerHigh: AppColors.surfaceHigh,
    surfaceContainerHighest: AppColors.surfaceHighest,
    outline: AppColors.outline,
    outlineVariant: AppColors.outline,
    error: AppColors.error,
  );
  final base = ThemeData(useMaterial3: true, colorScheme: scheme, scaffoldBackgroundColor: AppColors.bg);
  final text = base.textTheme.apply(bodyColor: AppColors.cream, displayColor: AppColors.cream);
  return base.copyWith(
    // Los componentes de iOS (barras, interruptores, hojas de acción) en el mismo tono.
    cupertinoOverrideTheme: const CupertinoThemeData(
      brightness: Brightness.dark,
      primaryColor: AppColors.amber,
      barBackgroundColor: Color(0xE6000000),
      scaffoldBackgroundColor: AppColors.bg,
    ),
    textTheme: text.copyWith(
      titleLarge: text.titleLarge?.copyWith(fontWeight: FontWeight.w700, letterSpacing: -0.2),
      titleMedium: text.titleMedium?.copyWith(fontWeight: FontWeight.w600),
    ),
    appBarTheme: const AppBarTheme(
      backgroundColor: AppColors.bg,
      surfaceTintColor: Colors.transparent,
      scrolledUnderElevation: 0,
      centerTitle: false,
      systemOverlayStyle: SystemUiOverlayStyle(
        statusBarColor: Colors.transparent,
        statusBarIconBrightness: Brightness.light,
        systemNavigationBarColor: Colors.transparent,
        systemNavigationBarIconBrightness: Brightness.light,
        systemNavigationBarContrastEnforced: false,
      ),
    ),
    navigationBarTheme: NavigationBarThemeData(
      backgroundColor: AppColors.surface,
      surfaceTintColor: Colors.transparent,
      indicatorColor: AppColors.amberContainer,
      height: 68,
      labelTextStyle: WidgetStateProperty.resolveWith(
        (s) => TextStyle(
          fontSize: 12,
          fontWeight: s.contains(WidgetState.selected) ? FontWeight.w700 : FontWeight.w500,
          color: s.contains(WidgetState.selected) ? AppColors.cream : AppColors.muted,
        ),
      ),
    ),
    chipTheme: base.chipTheme.copyWith(
      backgroundColor: AppColors.surfaceHigh,
      selectedColor: AppColors.amber,
      checkmarkColor: AppColors.onAmber,
      side: BorderSide.none,
      shape: const StadiumBorder(),
      labelStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w500),
      secondaryLabelStyle: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.onAmber),
    ),
    dividerTheme: const DividerThemeData(color: AppColors.outline, thickness: 1, space: 1),
    cardTheme: const CardThemeData(
      color: AppColors.surface,
      surfaceTintColor: Colors.transparent,
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.all(Radius.circular(16))),
    ),
    snackBarTheme: const SnackBarThemeData(
      behavior: SnackBarBehavior.floating,
      backgroundColor: AppColors.surfaceHighest,
      contentTextStyle: TextStyle(color: AppColors.cream),
    ),
    progressIndicatorTheme: const ProgressIndicatorThemeData(
      color: AppColors.amber,
      linearTrackColor: AppColors.surfaceHigh,
    ),
  );
}
