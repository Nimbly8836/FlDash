import 'package:material_ui/material_ui.dart';
import 'package:prism_ui/prism_ui.dart' as prism;

const defaultLightPrimary = Color(0xff0288d1);
const defaultLightSecondary = Color(0xff00b0ff);
const defaultDarkPrimary = Color(0xff0288d1);
const defaultDarkSecondary = Color(0xff00b0ff);

Color lightenColor(Color color, double amount) {
  final hsl = HSLColor.fromColor(color);
  return hsl.withLightness((hsl.lightness + amount).clamp(0.0, 1.0)).toColor();
}

Color darkenColor(Color color, double amount) {
  final hsl = HSLColor.fromColor(color);
  return hsl.withLightness((hsl.lightness - amount).clamp(0.0, 1.0)).toColor();
}

Color? parseCssColor(Object? raw) {
  if (raw is int) return Color(raw);
  if (raw is! String) return null;
  final text = raw.trim().toLowerCase();
  if (text.isEmpty) return null;
  if (text.startsWith('#')) {
    final hex = text.substring(1);
    if (hex.length == 3) {
      final expanded = hex.split('').map((c) => '$c$c').join();
      final v = int.tryParse(expanded, radix: 16);
      return v == null ? null : Color(0xff000000 | v);
    }
    if (hex.length == 6) {
      final v = int.tryParse(hex, radix: 16);
      return v == null ? null : Color(0xff000000 | v);
    }
    if (hex.length == 8) {
      final v = int.tryParse(hex, radix: 16);
      return v == null ? null : Color(v);
    }
    return null;
  }
  final rgba = RegExp(
    r'^rgba?\(\s*(\d{1,3})\s*,\s*(\d{1,3})\s*,\s*(\d{1,3})(?:\s*,\s*([0-9]*\.?[0-9]+))?\s*\)$',
  ).firstMatch(text);
  if (rgba != null) {
    final r = int.parse(rgba.group(1)!).clamp(0, 255);
    final g = int.parse(rgba.group(2)!).clamp(0, 255);
    final b = int.parse(rgba.group(3)!).clamp(0, 255);
    final a = rgba.group(4) == null
        ? 1.0
        : (double.tryParse(rgba.group(4)!) ?? 1.0).clamp(0.0, 1.0);
    return Color.fromRGBO(r, g, b, a);
  }
  return null;
}

String toCssColor(Color color) {
  final r = (color.r * 255).round().clamp(0, 255);
  final g = (color.g * 255).round().clamp(0, 255);
  final b = (color.b * 255).round().clamp(0, 255);
  final a = color.a;
  if (a >= 0.999) {
    return '#${r.toRadixString(16).padLeft(2, '0')}'
        '${g.toRadixString(16).padLeft(2, '0')}'
        '${b.toRadixString(16).padLeft(2, '0')}';
  }
  return 'rgba($r, $g, $b, ${a.toStringAsFixed(2)})';
}

/// A theme-aware asset that can be either a single URL shared by light and dark
/// modes, or a `{light, dark}` pair.
@immutable
class ThemeAsset {
  const ThemeAsset({this.light, this.dark});

  const ThemeAsset.single(String url) : light = url, dark = url;

  final String? light;
  final String? dark;

  bool get isEmpty =>
      (light == null || light!.isEmpty) && (dark == null || dark!.isEmpty);

  String? resolve(Brightness brightness) {
    final preferred = brightness == Brightness.dark ? dark : light;
    if (preferred != null && preferred.isNotEmpty) return preferred;
    final fallback = brightness == Brightness.dark ? light : dark;
    return fallback != null && fallback.isNotEmpty ? fallback : null;
  }

  static ThemeAsset? fromJson(Object? raw) {
    if (raw is String) {
      final trimmed = raw.trim();
      return trimmed.isEmpty ? null : ThemeAsset.single(trimmed);
    }
    if (raw is Map) {
      final light = raw['light'] is String
          ? (raw['light'] as String).trim()
          : null;
      final dark = raw['dark'] is String
          ? (raw['dark'] as String).trim()
          : null;
      final asset = ThemeAsset(
        light: light != null && light.isNotEmpty ? light : null,
        dark: dark != null && dark.isNotEmpty ? dark : null,
      );
      return asset.isEmpty ? null : asset;
    }
    return null;
  }

  Object? toJson() {
    if (isEmpty) return null;
    if (light == dark) return light;
    return {'light': light, 'dark': dark};
  }
}

@immutable
class ThemePaletteOverride {
  const ThemePaletteOverride({
    this.primary,
    this.secondary,
    this.background,
    this.surface,
    this.text,
    this.secondaryText,
    this.divider,
    this.subtleFill,
  });

  final Color? primary;
  final Color? secondary;
  final Color? background;
  final Color? surface;
  final Color? text;
  final Color? secondaryText;
  final Color? divider;
  final Color? subtleFill;

  factory ThemePaletteOverride.fromJson(Map<Object?, Object?> map) =>
      ThemePaletteOverride(
        primary: parseCssColor(map['primary']),
        secondary: parseCssColor(map['secondary']),
        background: parseCssColor(map['background']),
        surface: parseCssColor(map['surface']),
        text: parseCssColor(map['text'] ?? map['onSurface']),
        secondaryText: parseCssColor(
          map['secondaryText'] ?? map['onSurfaceVariant'],
        ),
        divider: parseCssColor(map['divider']),
        subtleFill: parseCssColor(map['subtleFill']),
      );
}

@immutable
class ExternalThemeConfig {
  const ExternalThemeConfig({
    this.light,
    this.dark,
    this.logo,
    this.background,
  });

  static const empty = ExternalThemeConfig();

  final ThemePaletteOverride? light;
  final ThemePaletteOverride? dark;
  final ThemeAsset? logo;
  final ThemeAsset? background;

  factory ExternalThemeConfig.fromJson(Map<Object?, Object?>? raw) {
    if (raw == null) return empty;
    final theme = raw['theme'] is Map ? raw['theme'] as Map : raw;
    return ExternalThemeConfig(
      light: theme['light'] is Map
          ? ThemePaletteOverride.fromJson(theme['light'] as Map)
          : null,
      dark: theme['dark'] is Map
          ? ThemePaletteOverride.fromJson(theme['dark'] as Map)
          : null,
      logo: ThemeAsset.fromJson(raw['logo']),
      background: ThemeAsset.fromJson(raw['background']),
    );
  }
}

@immutable
class AppThemeTokens extends ThemeExtension<AppThemeTokens> {
  const AppThemeTokens({
    required this.brightness,
    required this.primary,
    required this.primaryLight1,
    required this.primaryLight2,
    required this.primaryDark1,
    required this.primaryDark2,
    required this.secondary,
    required this.secondaryLight1,
    required this.secondaryLight2,
    required this.secondaryDark1,
    required this.secondaryDark2,
    required this.background,
    required this.surface,
    required this.surfaceRaised,
    required this.surfaceInset,
    required this.textPrimary,
    required this.textSecondary,
    required this.divider,
    required this.subtleFill,
    required this.kbdBackground,
    required this.kbdForeground,
    required this.codeText,
    required this.codeTextShadow,
  });

  final Brightness brightness;
  final Color primary;
  final Color primaryLight1;
  final Color primaryLight2;
  final Color primaryDark1;
  final Color primaryDark2;
  final Color secondary;
  final Color secondaryLight1;
  final Color secondaryLight2;
  final Color secondaryDark1;
  final Color secondaryDark2;
  final Color background;
  final Color surface;
  final Color surfaceRaised;
  final Color surfaceInset;
  final Color textPrimary;
  final Color textSecondary;
  final Color divider;
  final Color subtleFill;
  final Color kbdBackground;
  final Color kbdForeground;
  final Color codeText;
  final Shadow? codeTextShadow;

  bool get isDark => brightness == Brightness.dark;

  static AppThemeTokens of(BuildContext context) =>
      Theme.of(context).extension<AppThemeTokens>() ??
      AppThemeTokens.resolve(brightness: Theme.of(context).brightness);

  factory AppThemeTokens.resolve({
    required Brightness brightness,
    Color? seedColor,
    ExternalThemeConfig external = ExternalThemeConfig.empty,
  }) {
    final dark = brightness == Brightness.dark;
    final override = dark ? external.dark : external.light;
    final customSeed = seedColor != null && seedColor != defaultLightPrimary
        ? seedColor
        : null;
    final basePrimary =
        override?.primary ??
        customSeed ??
        (dark ? defaultDarkPrimary : defaultLightPrimary);
    final baseSecondary =
        override?.secondary ??
        (customSeed != null
            ? lightenColor(customSeed, 0.10)
            : (dark ? defaultDarkSecondary : defaultLightSecondary));
    final background =
        override?.background ??
        (dark ? const Color(0xff0f0f0f) : const Color(0xfff5f5f5));
    final surface =
        override?.surface ??
        (dark ? const Color(0xff212121) : const Color(0xffffffff));
    final surfaceRaised = dark
        ? Color.alphaBlend(const Color(0x12ffffff), surface)
        : Color.alphaBlend(const Color(0x0a000000), surface);
    final surfaceInset = dark
        ? Color.alphaBlend(const Color(0x1fffffff), surface)
        : Color.alphaBlend(const Color(0x12000000), surface);
    final textPrimary =
        override?.text ??
        (dark ? const Color(0xffffffff) : const Color(0xff000000));
    final textSecondary =
        override?.secondaryText ??
        (dark
            ? const Color.fromRGBO(255, 255, 255, 0.70)
            : const Color.fromRGBO(0, 0, 0, 0.60));
    final divider =
        override?.divider ??
        (dark
            ? const Color.fromRGBO(255, 255, 255, 0.12)
            : const Color.fromRGBO(0, 0, 0, 0.12));
    final subtleFill =
        override?.subtleFill ??
        (dark
            ? const Color.fromRGBO(255, 255, 255, 0.03)
            : const Color.fromRGBO(0, 0, 0, 0.03));

    return AppThemeTokens(
      brightness: brightness,
      primary: basePrimary,
      primaryLight1: lightenColor(basePrimary, 0.10),
      primaryLight2: lightenColor(basePrimary, 0.20),
      primaryDark1: darkenColor(basePrimary, 0.08),
      primaryDark2: darkenColor(basePrimary, 0.16),
      secondary: baseSecondary,
      secondaryLight1: lightenColor(baseSecondary, 0.10),
      secondaryLight2: lightenColor(baseSecondary, 0.20),
      secondaryDark1: darkenColor(baseSecondary, 0.10),
      secondaryDark2: darkenColor(baseSecondary, 0.20),
      background: background,
      surface: surface,
      surfaceRaised: surfaceRaised,
      surfaceInset: surfaceInset,
      textPrimary: textPrimary,
      textSecondary: textSecondary,
      divider: divider,
      subtleFill: subtleFill,
      kbdBackground: dark ? const Color(0xff333333) : const Color(0xffeeeeee),
      kbdForeground: dark ? const Color(0xffffffff) : const Color(0xff000000),
      codeText: textPrimary,
      codeTextShadow: dark
          ? const Shadow(offset: Offset(0, 1), color: Color(0xff000000))
          : null,
    );
  }

  prism.ColorScheme toPrismColorScheme() {
    final seeded = prism.seededColorScheme(
      seedColor: primary,
      brightness: brightness,
    );
    final onPrimary = primary.computeLuminance() > 0.55
        ? const Color(0xff000000)
        : const Color(0xffffffff);
    final primaryContainer = isDark
        ? Color.alphaBlend(primary.withValues(alpha: 0.24), surface)
        : Color.alphaBlend(primary.withValues(alpha: 0.12), surface);
    final onPrimaryContainer = isDark ? primaryLight2 : primaryDark2;
    final secondaryContainer = isDark
        ? Color.alphaBlend(secondary.withValues(alpha: 0.22), surface)
        : Color.alphaBlend(secondary.withValues(alpha: 0.14), surface);
    final onSecondaryContainer = isDark ? secondaryLight2 : secondaryDark2;

    return seeded.copyWith(
      primary: primary,
      onPrimary: onPrimary,
      primaryContainer: primaryContainer,
      onPrimaryContainer: onPrimaryContainer,
      secondary: secondary,
      secondaryContainer: secondaryContainer,
      onSecondaryContainer: onSecondaryContainer,
      // Align Prism's SurfaceLevel (page / card / block / inset) directly
      // with the Material Design surface hierarchy:
      // Light: page=#f5f5f5 (surfaceContainer), card=#ffffff (surfaceBright)
      // Dark:  page=#0f0f0f (surface), card=#212121 (surfaceContainer)
      surface: isDark ? background : surface,
      surfaceBright: isDark ? surfaceRaised : surface,
      surfaceDim: background,
      surfaceContainerLowest: isDark ? background : surface,
      surfaceContainerLow: isDark ? surface : background,
      surfaceContainer: isDark ? surface : background,
      surfaceContainerHigh: surfaceRaised,
      surfaceContainerHighest: surfaceInset,
      onSurface: textPrimary,
      onSurfaceVariant: textSecondary,
      outline: isDark
          ? const Color.fromRGBO(255, 255, 255, 0.28)
          : const Color.fromRGBO(0, 0, 0, 0.28),
      outlineVariant: divider,
    );
  }

  ThemeData toMaterialTheme() {
    final scheme = toPrismColorScheme();
    return ThemeData(
      useMaterial3: true,
      colorScheme:
          ColorScheme.fromSeed(
            seedColor: primary,
            brightness: brightness,
          ).copyWith(
            primary: scheme.primary,
            onPrimary: scheme.onPrimary,
            primaryContainer: scheme.primaryContainer,
            onPrimaryContainer: scheme.onPrimaryContainer,
            secondary: scheme.secondary,
            secondaryContainer: scheme.secondaryContainer,
            onSecondaryContainer: scheme.onSecondaryContainer,
            surface: scheme.surface,
            surfaceContainerLowest: scheme.surfaceContainerLowest,
            surfaceContainerLow: scheme.surfaceContainerLow,
            surfaceContainer: scheme.surfaceContainer,
            surfaceContainerHigh: scheme.surfaceContainerHigh,
            surfaceContainerHighest: scheme.surfaceContainerHighest,
            onSurface: scheme.onSurface,
            onSurfaceVariant: scheme.onSurfaceVariant,
            outline: scheme.outline,
            outlineVariant: scheme.outlineVariant,
          ),
      fontFamily: 'Roboto',
      scaffoldBackgroundColor: background,
      dividerColor: divider,
      inputDecorationTheme: InputDecorationThemeData(
        filled: true,
        fillColor: surfaceRaised,
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(16),
          borderSide: BorderSide.none,
        ),
      ),
      extensions: [this],
    );
  }

  Map<String, String> toCssVariables() => {
    '--fd-primary': toCssColor(primary),
    '--fd-primary-l1': toCssColor(primaryLight1),
    '--fd-primary-l2': toCssColor(primaryLight2),
    '--fd-primary-d1': toCssColor(primaryDark1),
    '--fd-primary-d2': toCssColor(primaryDark2),
    '--fd-secondary': toCssColor(secondary),
    '--fd-secondary-l1': toCssColor(secondaryLight1),
    '--fd-secondary-l2': toCssColor(secondaryLight2),
    '--fd-secondary-d1': toCssColor(secondaryDark1),
    '--fd-secondary-d2': toCssColor(secondaryDark2),
    '--fd-bg': toCssColor(background),
    '--fd-surface': toCssColor(surface),
    '--fd-surface-raised': toCssColor(surfaceRaised),
    '--fd-text': toCssColor(textPrimary),
    '--fd-text-secondary': toCssColor(textSecondary),
    '--fd-divider': toCssColor(divider),
    '--fd-subtle-fill': toCssColor(subtleFill),
    '--fd-kbd-bg': toCssColor(kbdBackground),
    '--fd-kbd-fg': toCssColor(kbdForeground),
  };

  @override
  AppThemeTokens copyWith({
    Brightness? brightness,
    Color? primary,
    Color? primaryLight1,
    Color? primaryLight2,
    Color? primaryDark1,
    Color? primaryDark2,
    Color? secondary,
    Color? secondaryLight1,
    Color? secondaryLight2,
    Color? secondaryDark1,
    Color? secondaryDark2,
    Color? background,
    Color? surface,
    Color? surfaceRaised,
    Color? surfaceInset,
    Color? textPrimary,
    Color? textSecondary,
    Color? divider,
    Color? subtleFill,
    Color? kbdBackground,
    Color? kbdForeground,
    Color? codeText,
    Shadow? codeTextShadow,
  }) => AppThemeTokens(
    brightness: brightness ?? this.brightness,
    primary: primary ?? this.primary,
    primaryLight1: primaryLight1 ?? this.primaryLight1,
    primaryLight2: primaryLight2 ?? this.primaryLight2,
    primaryDark1: primaryDark1 ?? this.primaryDark1,
    primaryDark2: primaryDark2 ?? this.primaryDark2,
    secondary: secondary ?? this.secondary,
    secondaryLight1: secondaryLight1 ?? this.secondaryLight1,
    secondaryLight2: secondaryLight2 ?? this.secondaryLight2,
    secondaryDark1: secondaryDark1 ?? this.secondaryDark1,
    secondaryDark2: secondaryDark2 ?? this.secondaryDark2,
    background: background ?? this.background,
    surface: surface ?? this.surface,
    surfaceRaised: surfaceRaised ?? this.surfaceRaised,
    surfaceInset: surfaceInset ?? this.surfaceInset,
    textPrimary: textPrimary ?? this.textPrimary,
    textSecondary: textSecondary ?? this.textSecondary,
    divider: divider ?? this.divider,
    subtleFill: subtleFill ?? this.subtleFill,
    kbdBackground: kbdBackground ?? this.kbdBackground,
    kbdForeground: kbdForeground ?? this.kbdForeground,
    codeText: codeText ?? this.codeText,
    codeTextShadow: codeTextShadow ?? this.codeTextShadow,
  );

  @override
  AppThemeTokens lerp(ThemeExtension<AppThemeTokens>? other, double t) {
    if (other is! AppThemeTokens) return this;
    return AppThemeTokens(
      brightness: t < 0.5 ? brightness : other.brightness,
      primary: Color.lerp(primary, other.primary, t)!,
      primaryLight1: Color.lerp(primaryLight1, other.primaryLight1, t)!,
      primaryLight2: Color.lerp(primaryLight2, other.primaryLight2, t)!,
      primaryDark1: Color.lerp(primaryDark1, other.primaryDark1, t)!,
      primaryDark2: Color.lerp(primaryDark2, other.primaryDark2, t)!,
      secondary: Color.lerp(secondary, other.secondary, t)!,
      secondaryLight1: Color.lerp(secondaryLight1, other.secondaryLight1, t)!,
      secondaryLight2: Color.lerp(secondaryLight2, other.secondaryLight2, t)!,
      secondaryDark1: Color.lerp(secondaryDark1, other.secondaryDark1, t)!,
      secondaryDark2: Color.lerp(secondaryDark2, other.secondaryDark2, t)!,
      background: Color.lerp(background, other.background, t)!,
      surface: Color.lerp(surface, other.surface, t)!,
      surfaceRaised: Color.lerp(surfaceRaised, other.surfaceRaised, t)!,
      surfaceInset: Color.lerp(surfaceInset, other.surfaceInset, t)!,
      textPrimary: Color.lerp(textPrimary, other.textPrimary, t)!,
      textSecondary: Color.lerp(textSecondary, other.textSecondary, t)!,
      divider: Color.lerp(divider, other.divider, t)!,
      subtleFill: Color.lerp(subtleFill, other.subtleFill, t)!,
      kbdBackground: Color.lerp(kbdBackground, other.kbdBackground, t)!,
      kbdForeground: Color.lerp(kbdForeground, other.kbdForeground, t)!,
      codeText: Color.lerp(codeText, other.codeText, t)!,
      codeTextShadow: t < 0.5 ? codeTextShadow : other.codeTextShadow,
    );
  }
}
