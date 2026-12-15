import 'package:flutter/material.dart';
import 'package:google_fonts/google_fonts.dart';
import '../widgets/app_motion.dart';

/// Hệ thống khoảng cách chuẩn lưới 4dp / 8dp theo DESIGN.md
class AppSpacing {
  AppSpacing._();

  static const double xxs = 4.0;
  static const double xs = 8.0;
  static const double sm = 12.0;
  static const double md = 16.0;
  static const double lg = 20.0;
  static const double xl = 24.0;
  static const double xxl = 32.0;

  static const double minTouchTarget = 48.0;
  static const double primaryButtonHeight = 52.0;
  static const double bottomNavHeight = 52.0;

  static const EdgeInsets screenHorizontal = EdgeInsets.symmetric(horizontal: md);
  static const EdgeInsets screenAll = EdgeInsets.all(md);
  static const EdgeInsets cardAll = EdgeInsets.all(md);
  static const EdgeInsets authHorizontal = EdgeInsets.symmetric(horizontal: xl);
}

/// Hệ thống bo góc thống nhất 6 mức theo DESIGN.md
class AppRadius {
  AppRadius._();

  static const double xs = 6.0;
  static const double sm = 8.0;
  static const double md = 12.0;
  static const double lg = 16.0;
  static const double xl = 24.0;
  static const double full = 999.0;

  static const BorderRadius xsAll = BorderRadius.all(Radius.circular(xs));
  static const BorderRadius smAll = BorderRadius.all(Radius.circular(sm));
  static const BorderRadius mdAll = BorderRadius.all(Radius.circular(md));
  static const BorderRadius lgAll = BorderRadius.all(Radius.circular(lg));
  static const BorderRadius xlAll = BorderRadius.all(Radius.circular(xl));
  static const BorderRadius fullAll = BorderRadius.all(Radius.circular(full));

  static const BorderRadius headerBottom = BorderRadius.vertical(
    bottom: Radius.circular(xl),
  );
  static const BorderRadius bottomNavTop = BorderRadius.vertical(
    top: Radius.circular(xl),
  );
  static const BorderRadius sheetTop = BorderRadius.vertical(
    top: Radius.circular(xl),
  );
}

/// Hệ thống đổ bóng tối giản theo phong cách Border-First trong DESIGN.md
class AppShadows {
  AppShadows._();

  static List<BoxShadow> header({required bool isDark}) => [
        BoxShadow(
          color: Colors.black.withValues(alpha: isDark ? 0.25 : 0.04),
          blurRadius: 10,
          offset: const Offset(0, 3),
        ),
      ];

  static List<BoxShadow> bottomNav({required bool isDark}) => [
        BoxShadow(
          color: Colors.black.withValues(alpha: isDark ? 0.30 : 0.06),
          blurRadius: 12,
          offset: const Offset(0, -3),
        ),
      ];

  static List<BoxShadow> subtleCard({required bool isDark}) => [
        BoxShadow(
          color: Colors.black.withValues(alpha: isDark ? 0.20 : 0.04),
          blurRadius: 10,
          offset: const Offset(0, 4),
        ),
      ];

  static List<BoxShadow> get buttonGlow => [
        BoxShadow(
          color: Colors.black.withValues(alpha: 0.05),
          blurRadius: 10,
          spreadRadius: 0,
          offset: const Offset(0, 4),
        ),
      ];

  static List<BoxShadow> get activeChipGlow => [
        BoxShadow(
          color: Colors.black.withValues(alpha: 0.08),
          blurRadius: 12,
          spreadRadius: 0,
        ),
      ];

  static List<BoxShadow> get dotPulseGlow => [
        BoxShadow(
          color: Colors.black.withValues(alpha: 0.20),
          blurRadius: 8,
          spreadRadius: 1,
        ),
      ];
}

/// Bảng màu Light Mode chuẩn EatGym (Clean Athletic Clinical) theo DESIGN.md
class AppColors {
  AppColors._();

  // ── Core Surfaces ──
  static const Color background = Color(0xFFF6FAFF);
  static const Color backgroundAlt = Color(0xFFF1F5F9);
  static const Color backgroundLight = Color(0xFFECF5FE);
  static const Color surface = Color(0xFFFFFFFF);
  static const Color surfaceVariant = Color(0xFFECF5FE);
  static const Color surfaceContainer = Color(0xFFE6EFF8);
  static const Color surfaceContainerAlt = Color(0xFFE0E9F2);
  static const Color surfaceContainerHigh = Color(0xFFDBE4ED);
  static const Color surfaceContainerLow = Color(0xFFF1F5F9);
  static const Color surfaceContainerLowest = Color(0xFFFCFDFE);
  static const Color surfaceMuted = Color(0xFFF1F5F9);
  static const Color surfaceTinted = Color(0xFFF8FAFC);

  // ── Outlines & Borders ──
  static const Color outline = Color(0xFFE0E9F2);
  static const Color outlineHighContrast = Color(0xFF475569);
  static const Color outlineVariant = Color(0xFFDBE4ED);
  static const Color outlineSubtle = Color(0xFFE6EFF8);

  // ── Primary & Text ──
  static const Color primary = Color(0xFF0F172A);
  static const Color onPrimary = Color(0xFFFFFFFF);
  static const Color onSurface = Color(0xFF0F172A);
  static const Color onSurfaceVariant = Color(0xFF475569);
  static const Color textMuted = Color(0xFF64748B);
  static const Color textSubtle = Color(0xFF475569);
  static const Color textDark = Color(0xFF141D23);
  static const Color infoDark = Color(0xFF1E293B);

  // ── Dynamic Accents ──
  static const Color accentNavy = Color(0xFF0F172A);
  static const Color accentNeonGreen = Color(0xFF00E676);
  static const Color accentCyanTech = Color(0xFF00E5FF);
  static const Color accentFireAmber = Color(0xFFFFB300);

  // ── Semantic Status ──
  static const Color success = Color(0xFF10B981);
  static const Color warning = Color(0xFFD97706);
  static const Color error = Color(0xFFDC2626);
  static const Color info = Color(0xFF2563EB);

  // ── Nutrition Macros ──
  static const Color macroProtein = Color(0xFFEF4444);
  static const Color macroCarbs = Color(0xFF3B82F6);
  static const Color macroFat = Color(0xFFF59E0B);

  // ── Meal Categories ──
  static const Color mealBreakfast = Color(0xFFD97706);
  static const Color mealLunch = Color(0xFF10B981);
  static const Color mealDinner = Color(0xFF2563EB);
  static const Color mealSnack = Color(0xFF9333EA);

  // ── Shadows (tương thích ngược) ──
  static List<BoxShadow> get buttonGlow => AppShadows.buttonGlow;
  static List<BoxShadow> get activeChipGlow => AppShadows.activeChipGlow;
  static List<BoxShadow> get dotPulseGlow => AppShadows.dotPulseGlow;

  // ── Legacy aliases (tương thích ngược với các màn hình hiện tại) ──
  static const Color darkNavy = primary;
  static const Color white = surface;
  static const Color cardBackground = surfaceVariant;
  static const Color textPrimary = onSurface;
  static const Color textSecondary = onSurfaceVariant;
  static const Color border = outline;
  static const Color grey = textMuted;
  static const Color accent = primary;
  static const Color green = success;
  static const Color fire = Color(0xFFFF6B35);
  static const Color chipBackground = surfaceVariant;
  static const Color chipBorder = outline;
  static const Color timerRing = primary;
  static const Color tabSelected = primary;
  static const Color tabUnselected = surfaceVariant;
  static const Color lightPurple = surfaceVariant;
  static const Color cardDark = Color(0xFF4C4546);
  static const Color darkCard = Color(0xFF0F172A);
  static const Color darkBorder = Color(0xFF334155);
  static const Color darkTextMuted = Color(0xFF94A3B8);

  /// Tính màu chữ/icon tương phản tối ưu (≥ 4.5:1) trên nền màu bất kỳ
  static Color contrastOn(Color backgroundColor) {
    return backgroundColor.computeLuminance() > 0.45
        ? const Color(0xFF0F172A)
        : Colors.white;
  }
}

/// Bảng màu Dark Mode thống nhất duy nhất (Unified Slate Dark) theo DESIGN.md
class AppColorsDark {
  AppColorsDark._();

  // ── Core Surfaces ──
  static const Color background = Color(0xFF0F172A);
  static const Color surface = Color(0xFF1E293B);
  static const Color surfaceVariant = Color(0xFF263348);
  static const Color surfaceMuted = Color(0xFF162032);
  static const Color surfaceContainer = Color(0xFF1E293B);
  static const Color surfaceContainerHigh = Color(0xFF263348);
  static const Color surfaceContainerLow = Color(0xFF162032);
  static const Color surfaceContainerLowest = Color(0xFF0B1120);

  // ── Outlines ──
  static const Color outline = Color(0xFF334155);
  static const Color outlineHighContrast = Color(0xFF94A3B8);
  static const Color outlineVariant = Color(0xFF475569);

  // ── Primary & Text ──
  static const Color primary = Color(0xFF38BDF8);
  static const Color onPrimary = Color(0xFF0F172A);
  static const Color onSurface = Color(0xFFF8FAFC);
  static const Color onSurfaceVariant = Color(0xFFCBD5E1);
  static const Color textMuted = Color(0xFF94A3B8);

  // ── Semantic Status ──
  static const Color success = Color(0xFF34D399);
  static const Color warning = Color(0xFFFBBF24);
  static const Color error = Color(0xFFF87171);
  static const Color info = Color(0xFF60A5FA);

  // ── Nutrition Macros ──
  static const Color macroProtein = Color(0xFFF87171);
  static const Color macroCarbs = Color(0xFF60A5FA);
  static const Color macroFat = Color(0xFFFBBF24);

  // ── Meal Categories ──
  static const Color mealBreakfast = Color(0xFFFBBF24);
  static const Color mealLunch = Color(0xFF34D399);
  static const Color mealDinner = Color(0xFF60A5FA);
  static const Color mealSnack = Color(0xFFC084FC);
}

/// Hệ thống Typography thống nhất trên font duy nhất Inter theo DESIGN.md
class AppTypography {
  AppTypography._();

  static const List<FontFeature> _tabularFigures = [
    FontFeature.tabularFigures(),
  ];

  /// Xây dựng Material 3 TextTheme dùng google_fonts (Inter) gắn màu từ ColorScheme
  static TextTheme buildTextTheme(ColorScheme scheme) {
    final base = GoogleFonts.interTextTheme();
    return base.copyWith(
      displayLarge: GoogleFonts.inter(
        fontSize: 44,
        fontWeight: FontWeight.w800,
        height: 1.1,
        letterSpacing: -0.03,
        color: scheme.onSurface,
        fontFeatures: _tabularFigures,
      ),
      displayMedium: GoogleFonts.inter(
        fontSize: 36,
        fontWeight: FontWeight.w700,
        height: 1.15,
        letterSpacing: -0.03,
        color: scheme.onSurface,
      ),
      headlineLarge: GoogleFonts.inter(
        fontSize: 24,
        fontWeight: FontWeight.w700,
        height: 1.25,
        letterSpacing: -0.02,
        color: scheme.onSurface,
      ),
      headlineMedium: GoogleFonts.inter(
        fontSize: 20,
        fontWeight: FontWeight.w700,
        height: 1.3,
        letterSpacing: -0.01,
        color: scheme.onSurface,
      ),
      headlineSmall: GoogleFonts.inter(
        fontSize: 18,
        fontWeight: FontWeight.w700,
        height: 1.3,
        letterSpacing: -0.01,
        color: scheme.onSurface,
      ),
      titleLarge: GoogleFonts.inter(
        fontSize: 18,
        fontWeight: FontWeight.w700,
        height: 1.3,
        letterSpacing: -0.01,
        color: scheme.onSurface,
      ),
      titleMedium: GoogleFonts.inter(
        fontSize: 16,
        fontWeight: FontWeight.w600,
        height: 1.35,
        color: scheme.onSurface,
      ),
      titleSmall: GoogleFonts.inter(
        fontSize: 15,
        fontWeight: FontWeight.w600,
        height: 1.35,
        color: scheme.onSurface,
      ),
      bodyLarge: GoogleFonts.inter(
        fontSize: 15,
        fontWeight: FontWeight.w400,
        height: 1.5,
        color: scheme.onSurface,
      ),
      bodyMedium: GoogleFonts.inter(
        fontSize: 14,
        fontWeight: FontWeight.w400,
        height: 1.45,
        color: scheme.onSurfaceVariant,
      ),
      bodySmall: GoogleFonts.inter(
        fontSize: 12,
        fontWeight: FontWeight.w400,
        height: 1.4,
        letterSpacing: 0.01,
        color: scheme.onSurfaceVariant,
      ),
      labelLarge: GoogleFonts.inter(
        fontSize: 14,
        fontWeight: FontWeight.w600,
        height: 1.2,
        letterSpacing: 0.01,
        color: scheme.onSurface,
      ),
      labelMedium: GoogleFonts.inter(
        fontSize: 12,
        fontWeight: FontWeight.w600,
        height: 1.2,
        letterSpacing: 0.02,
        color: scheme.onSurface,
      ),
      labelSmall: GoogleFonts.inter(
        fontSize: 10,
        fontWeight: FontWeight.w700,
        height: 1.2,
        letterSpacing: 0.05,
        color: scheme.onSurfaceVariant,
      ),
    );
  }

  // ── Helper styles (tương thích ngược & thống nhất font Inter) ──
  static TextStyle labelBold({Color color = AppColors.onSurface}) =>
      GoogleFonts.inter(
        fontSize: 10,
        fontWeight: FontWeight.w700,
        height: 1.2,
        letterSpacing: 0.05,
        color: color,
      );

  static TextStyle labelSemibold({Color color = AppColors.onSurface}) =>
      GoogleFonts.inter(
        fontSize: 12,
        fontWeight: FontWeight.w600,
        height: 1.2,
        color: color,
      );

  static TextStyle labelLarge({Color color = AppColors.onSurface}) =>
      GoogleFonts.inter(
        fontSize: 14,
        fontWeight: FontWeight.w600,
        height: 1.2,
        letterSpacing: 0.01,
        color: color,
      );

  static TextStyle bodyDefault({Color color = AppColors.onSurfaceVariant}) =>
      GoogleFonts.inter(
        fontSize: 13,
        fontWeight: FontWeight.w400,
        height: 1.45,
        color: color,
      );

  static TextStyle bodyLarge({Color color = AppColors.onSurfaceVariant}) =>
      GoogleFonts.inter(
        fontSize: 15,
        fontWeight: FontWeight.w400,
        height: 1.5,
        color: color,
      );

  static TextStyle titleSmall({Color color = AppColors.onSurface}) =>
      GoogleFonts.inter(
        fontSize: 17,
        fontWeight: FontWeight.w600,
        height: 1.3,
        color: color,
      );

  static TextStyle titleSmallBold({Color color = AppColors.onSurface}) =>
      GoogleFonts.inter(
        fontSize: 17,
        fontWeight: FontWeight.w700,
        height: 1.3,
        color: color,
      );

  static TextStyle headlineMedium({Color color = AppColors.onSurface}) =>
      GoogleFonts.inter(
        fontSize: 20,
        fontWeight: FontWeight.w700,
        height: 1.3,
        letterSpacing: -0.01,
        color: color,
      );

  static TextStyle headlineLarge({Color color = AppColors.onSurface}) =>
      GoogleFonts.inter(
        fontSize: 24,
        fontWeight: FontWeight.w700,
        height: 1.25,
        letterSpacing: -0.02,
        color: color,
      );

  static TextStyle displayMetric({Color color = AppColors.onSurface}) =>
      GoogleFonts.inter(
        fontSize: 48,
        fontWeight: FontWeight.w800,
        height: 1.1,
        letterSpacing: -0.03,
        color: color,
        fontFeatures: _tabularFigures,
      );

  static TextStyle badgeBold({Color color = AppColors.onSurface}) =>
      GoogleFonts.inter(
        fontSize: 11,
        fontWeight: FontWeight.w700,
        height: 1.2,
        letterSpacing: 0.05,
        color: color,
      );

  static TextStyle subtitleBody({Color color = AppColors.onSurfaceVariant}) =>
      GoogleFonts.inter(
        fontSize: 13,
        fontWeight: FontWeight.w500,
        height: 1.4,
        color: color,
      );

  static TextStyle metricBold({Color color = AppColors.onSurface}) =>
      GoogleFonts.inter(
        fontSize: 17,
        fontWeight: FontWeight.w800,
        height: 1.2,
        color: color,
        fontFeatures: _tabularFigures,
      );

  static TextStyle chipLabel({Color color = AppColors.onSurface}) =>
      GoogleFonts.inter(
        fontSize: 12,
        fontWeight: FontWeight.w600,
        height: 1.2,
        color: color,
      );

  static TextStyle chipLabelMedium({Color color = AppColors.onSurface}) =>
      GoogleFonts.inter(
        fontSize: 13,
        fontWeight: FontWeight.w600,
        height: 1.2,
        color: color,
      );

  static TextStyle chipLabelBold({Color color = AppColors.onSurface}) =>
      GoogleFonts.inter(
        fontSize: 14,
        fontWeight: FontWeight.w700,
        height: 1.2,
        color: color,
      );

  static TextStyle displayLarge({Color color = AppColors.onSurface}) =>
      GoogleFonts.inter(
        fontSize: 36,
        fontWeight: FontWeight.w700,
        height: 1.15,
        letterSpacing: -0.03,
        color: color,
      );

  static TextStyle metricValue({Color color = AppColors.onSurface}) =>
      GoogleFonts.inter(
        fontSize: 28,
        fontWeight: FontWeight.w700,
        height: 1.2,
        letterSpacing: -0.02,
        color: color,
        fontFeatures: _tabularFigures,
      );

  static TextStyle headline({Color color = AppColors.onSurface}) =>
      GoogleFonts.inter(
        fontSize: 18,
        fontWeight: FontWeight.w600,
        height: 1.3,
        letterSpacing: -0.01,
        color: color,
      );

  static TextStyle badge({Color color = AppColors.onSurface}) =>
      badgeBold(color: color);

  static TextStyle titleMedium({Color color = AppColors.onSurface}) =>
      GoogleFonts.inter(
        fontSize: 16,
        fontWeight: FontWeight.w600,
        height: 1.35,
        letterSpacing: -0.01,
        color: color,
      );

  static TextStyle bodyMedium({Color color = AppColors.onSurfaceVariant}) =>
      GoogleFonts.inter(
        fontSize: 14,
        fontWeight: FontWeight.w400,
        height: 1.45,
        color: color,
      );

  static TextStyle bodySmall({Color color = AppColors.onSurfaceVariant}) =>
      GoogleFonts.inter(
        fontSize: 12,
        fontWeight: FontWeight.w400,
        height: 1.4,
        letterSpacing: 0.01,
        color: color,
      );

  static TextStyle labelCaption({Color color = AppColors.textMuted}) =>
      GoogleFonts.inter(
        fontSize: 10,
        fontWeight: FontWeight.w600,
        height: 1.2,
        letterSpacing: 0.04,
        color: color,
      );
}

/// Cấu hình Material 3 ThemeData cho Light & Dark Mode theo DESIGN.md
class AppTheme {
  AppTheme._();

  /// Đảm bảo màu primary trong Dark Mode không bị chìm vào nền Slate `#0F172A`
  static Color _resolvePrimary({
    required Brightness brightness,
    required Color primaryColor,
  }) {
    if (brightness == Brightness.dark && primaryColor.computeLuminance() < 0.08) {
      return AppColorsDark.primary;
    }
    return primaryColor;
  }

  static ColorScheme lightColorScheme({
    Color primaryColor = AppColors.primary,
    bool highContrast = false,
  }) {
    final onPrimary = AppColors.contrastOn(primaryColor);
    final outline = highContrast ? AppColors.outlineHighContrast : AppColors.outline;

    return ColorScheme.light(
      primary: primaryColor,
      onPrimary: onPrimary,
      primaryContainer: AppColors.surfaceVariant,
      onPrimaryContainer: AppColors.onSurface,
      secondary: AppColors.info,
      onSecondary: Colors.white,
      secondaryContainer: AppColors.surfaceContainer,
      onSecondaryContainer: AppColors.onSurface,
      tertiary: AppColors.success,
      onTertiary: Colors.white,
      error: AppColors.error,
      onError: Colors.white,
      surface: AppColors.surface,
      onSurface: AppColors.onSurface,
      onSurfaceVariant: AppColors.onSurfaceVariant,
      surfaceContainerLowest: AppColors.surfaceContainerLowest,
      surfaceContainerLow: AppColors.surfaceContainerLow,
      surfaceContainer: AppColors.surfaceContainer,
      surfaceContainerHigh: AppColors.surfaceContainerHigh,
      outline: outline,
      outlineVariant: AppColors.outlineVariant,
    );
  }

  static ColorScheme darkColorScheme({
    Color primaryColor = AppColorsDark.primary,
    bool highContrast = false,
  }) {
    final resolvedPrimary = _resolvePrimary(
      brightness: Brightness.dark,
      primaryColor: primaryColor,
    );
    final onPrimary = AppColors.contrastOn(resolvedPrimary);
    final outline =
        highContrast ? AppColorsDark.outlineHighContrast : AppColorsDark.outline;

    return ColorScheme.dark(
      primary: resolvedPrimary,
      onPrimary: onPrimary,
      primaryContainer: AppColorsDark.surfaceVariant,
      onPrimaryContainer: AppColorsDark.onSurface,
      secondary: AppColorsDark.info,
      onSecondary: AppColorsDark.background,
      secondaryContainer: AppColorsDark.surfaceMuted,
      onSecondaryContainer: AppColorsDark.onSurface,
      tertiary: AppColorsDark.success,
      onTertiary: AppColorsDark.background,
      error: AppColorsDark.error,
      onError: AppColorsDark.background,
      surface: AppColorsDark.surface,
      onSurface: AppColorsDark.onSurface,
      onSurfaceVariant: AppColorsDark.onSurfaceVariant,
      surfaceContainerLowest: AppColorsDark.surfaceContainerLowest,
      surfaceContainerLow: AppColorsDark.surfaceMuted,
      surfaceContainer: AppColorsDark.surface,
      surfaceContainerHigh: AppColorsDark.surfaceVariant,
      outline: outline,
      outlineVariant: AppColorsDark.outlineVariant,
    );
  }

  /// Dynamic Material 3 Theme hỗ trợ đổi accent color, Light/Dark & High Contrast thời gian thực
  static ThemeData getDynamicTheme({
    required Brightness brightness,
    required Color primaryColor,
    bool highContrast = false,
  }) {
    final isDark = brightness == Brightness.dark;
    final colorScheme = isDark
        ? darkColorScheme(primaryColor: primaryColor, highContrast: highContrast)
        : lightColorScheme(primaryColor: primaryColor, highContrast: highContrast);

    final scaffoldBg = isDark ? AppColorsDark.background : AppColors.background;
    final mutedFill = isDark ? AppColorsDark.surfaceMuted : AppColors.surfaceMuted;
    final mutedText = isDark ? AppColorsDark.textMuted : AppColors.textMuted;
    final borderWidth = highContrast ? 1.5 : 1.0;
    final textTheme = AppTypography.buildTextTheme(colorScheme);

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: colorScheme,
      primaryColor: colorScheme.primary,
      scaffoldBackgroundColor: scaffoldBg,
      textTheme: textTheme,
      materialTapTargetSize: MaterialTapTargetSize.padded,
      pageTransitionsTheme: const PageTransitionsTheme(
        builders: {
          TargetPlatform.android: AppSmoothPageTransitionsBuilder(),
          TargetPlatform.iOS: CupertinoPageTransitionsBuilder(),
          TargetPlatform.windows: AppSmoothPageTransitionsBuilder(),
          TargetPlatform.macOS: AppSmoothPageTransitionsBuilder(),
          TargetPlatform.linux: AppSmoothPageTransitionsBuilder(),
        },
      ),

      // ── AppBar ──
      appBarTheme: AppBarTheme(
        backgroundColor: colorScheme.surface,
        foregroundColor: colorScheme.onSurface,
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
        centerTitle: false,
        iconTheme: IconThemeData(color: colorScheme.onSurface, size: 22),
        titleTextStyle: textTheme.titleLarge,
      ),

      // ── Card (Border-First, bo 16dp) ──
      cardTheme: CardThemeData(
        color: colorScheme.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(
          borderRadius: AppRadius.lgAll,
          side: BorderSide(color: colorScheme.outline, width: borderWidth),
        ),
      ),

      // ── ElevatedButton (CTA chính: cao tối thiểu 52dp, bo 16dp) ──
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          backgroundColor: colorScheme.primary,
          foregroundColor: colorScheme.onPrimary,
          disabledBackgroundColor: colorScheme.outline.withValues(alpha: 0.45),
          disabledForegroundColor: mutedText,
          elevation: 0,
          minimumSize: const Size(
            AppSpacing.minTouchTarget,
            AppSpacing.primaryButtonHeight,
          ),
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.lg,
            vertical: AppSpacing.sm,
          ),
          shape: const RoundedRectangleBorder(borderRadius: AppRadius.lgAll),
          textStyle: textTheme.labelLarge,
        ),
      ),

      // ── OutlinedButton & TextButton (vùng chạm tối thiểu 48dp) ──
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          foregroundColor: colorScheme.primary,
          minimumSize: const Size(
            AppSpacing.minTouchTarget,
            AppSpacing.minTouchTarget,
          ),
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.md,
            vertical: AppSpacing.sm,
          ),
          side: BorderSide(color: colorScheme.outline, width: borderWidth),
          shape: const RoundedRectangleBorder(borderRadius: AppRadius.mdAll),
          textStyle: textTheme.labelLarge,
        ),
      ),

      textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
          foregroundColor: colorScheme.primary,
          minimumSize: const Size(
            AppSpacing.minTouchTarget,
            AppSpacing.minTouchTarget,
          ),
          padding: const EdgeInsets.symmetric(
            horizontal: AppSpacing.sm,
            vertical: AppSpacing.xs,
          ),
          shape: const RoundedRectangleBorder(borderRadius: AppRadius.mdAll),
          textStyle: textTheme.labelLarge,
        ),
      ),

      // ── InputDecoration (bo 12dp, nền surfaceMuted, viền rõ ràng) ──
      inputDecorationTheme: InputDecorationTheme(
        filled: true,
        fillColor: mutedFill,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: AppSpacing.md,
          vertical: 14,
        ),
        hintStyle: textTheme.bodyMedium?.copyWith(color: mutedText),
        labelStyle: textTheme.bodyMedium?.copyWith(
          color: colorScheme.onSurfaceVariant,
        ),
        floatingLabelStyle: textTheme.labelMedium?.copyWith(
          color: colorScheme.primary,
        ),
        errorStyle: textTheme.bodySmall?.copyWith(color: colorScheme.error),
        prefixIconColor: colorScheme.onSurfaceVariant,
        suffixIconColor: colorScheme.onSurfaceVariant,
        border: OutlineInputBorder(
          borderRadius: AppRadius.mdAll,
          borderSide: BorderSide(color: colorScheme.outline, width: borderWidth),
        ),
        enabledBorder: OutlineInputBorder(
          borderRadius: AppRadius.mdAll,
          borderSide: BorderSide(color: colorScheme.outline, width: borderWidth),
        ),
        focusedBorder: OutlineInputBorder(
          borderRadius: AppRadius.mdAll,
          borderSide: BorderSide(color: colorScheme.primary, width: 2.0),
        ),
        errorBorder: OutlineInputBorder(
          borderRadius: AppRadius.mdAll,
          borderSide: BorderSide(color: colorScheme.error, width: 1.5),
        ),
        focusedErrorBorder: OutlineInputBorder(
          borderRadius: AppRadius.mdAll,
          borderSide: BorderSide(color: colorScheme.error, width: 2.0),
        ),
      ),

      // ── BottomNavigationBar ──
      bottomNavigationBarTheme: BottomNavigationBarThemeData(
        backgroundColor: colorScheme.surface,
        elevation: 0,
        type: BottomNavigationBarType.fixed,
        selectedItemColor: isDark ? AppColorsDark.onSurface : colorScheme.primary,
        unselectedItemColor: mutedText,
        selectedLabelStyle: textTheme.labelSmall?.copyWith(
          fontWeight: FontWeight.w700,
        ),
        unselectedLabelStyle: textTheme.labelSmall?.copyWith(
          fontWeight: FontWeight.w600,
        ),
        selectedIconTheme: const IconThemeData(size: 24),
        unselectedIconTheme: const IconThemeData(size: 23),
      ),

      // ── Dialog & BottomSheet ──
      dialogTheme: DialogThemeData(
        backgroundColor: colorScheme.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: RoundedRectangleBorder(
          borderRadius: AppRadius.lgAll,
          side: BorderSide(color: colorScheme.outline, width: borderWidth),
        ),
        titleTextStyle: textTheme.titleLarge,
        contentTextStyle: textTheme.bodyMedium,
      ),

      bottomSheetTheme: BottomSheetThemeData(
        backgroundColor: colorScheme.surface,
        surfaceTintColor: Colors.transparent,
        elevation: 0,
        shape: const RoundedRectangleBorder(borderRadius: AppRadius.sheetTop),
      ),

      // ── Divider ──
      dividerTheme: DividerThemeData(
        color: colorScheme.outline,
        thickness: 1,
        space: 1,
      ),

      // ── SnackBar ──
      snackBarTheme: SnackBarThemeData(
        backgroundColor: isDark ? AppColorsDark.onSurface : AppColors.primary,
        contentTextStyle: textTheme.bodyMedium?.copyWith(
          color: isDark ? AppColorsDark.background : Colors.white,
          fontWeight: FontWeight.w600,
        ),
        behavior: SnackBarBehavior.floating,
        shape: const RoundedRectangleBorder(borderRadius: AppRadius.mdAll),
      ),
    );
  }

  /// Light Theme mặc định
  static ThemeData get lightTheme => getDynamicTheme(
        brightness: Brightness.light,
        primaryColor: AppColors.primary,
      );

  /// Dark Theme mặc định (Unified Slate Dark)
  static ThemeData get darkTheme => getDynamicTheme(
        brightness: Brightness.dark,
        primaryColor: AppColorsDark.primary,
      );
}
