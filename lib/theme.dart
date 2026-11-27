// Copyright (C) 2021 Michael Debertol
//
// This file is part of digitales_register.
//
// digitales_register is free software: you can redistribute it and/or modify
// it under the terms of the GNU General Public License as published by
// the Free Software Foundation, either version 3 of the License, or
// (at your option) any later version.
//
// digitales_register is distributed in the hope that it will be useful,
// but WITHOUT ANY WARRANTY; without even the implied warranty of
// MERCHANTABILITY or FITNESS FOR A PARTICULAR PURPOSE.  See the
// GNU General Public License for more details.
//
// You should have received a copy of the GNU General Public License
// along with digitales_register.  If not, see <http://www.gnu.org/licenses/>.

/// The themes the user can pick from.
///
/// A preset is a colour ([AppThemePreset.swatch]) plus a shape
/// ([AppThemeDesign]): corner radius, elevation, density, typography. The
/// colour alone only ever gave variations of the same app; the design is what
/// makes "Kompakt" and "Papier" feel like different programs.
///
/// The original app built its theme with `ThemeData(colorSchemeSeed: deepOrange)`,
/// but on the Flutter version it shipped with that still produced the Material 2
/// palette. Measured side by side, the two recipes are worlds apart in dark
/// mode:
///
/// | recipe                  | scaffold  | card      | primary   |
/// |-------------------------|-----------|-----------|-----------|
/// | `colorSchemeSeed` (M3)  | `#1A110F` | `#1A110F` | `#FFB5A0` |
/// | `primarySwatch` (M2)    | `#303030` | `#424242` | `#FF5722` |
///
/// Material 3 paints every surface the same near-black, which is why the
/// sidebar and the content area became one flat slab. The Material 2 greys are
/// therefore pinned explicitly below rather than left to the framework, so a
/// future Flutter release cannot quietly change them again.
library;

import 'package:dr/i18n.dart';
import 'package:flutter/material.dart';

/// The surface colours the original app used. Material 2 derives these from
/// `Colors.grey`, but they are written out so they stay put.
const _darkScaffold = Color(0xFF303030); // Colors.grey[850]
const _darkSurface = Color(0xFF424242); // Colors.grey[800]
const _lightScaffold = Color(0xFFFAFAFA); // Colors.grey[50]
const _lightSurface = Colors.white;

/// Everything about a theme that is not its colour.
class AppThemeDesign {
  const AppThemeDesign({
    this.cornerRadius = 4,
    this.cardElevation = 1,
    this.cardMargin = const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
    this.density = VisualDensity.standard,
    this.outlinedCards = false,
    this.dividerThickness,
    this.appBarElevation,
    this.centerAppBarTitle = false,
    this.fontFamily,
    this.fontFamilyFallback,
    this.titleWeight,
    this.letterSpacing,
    this.filledButtons = false,
  });

  /// Corner radius for cards, dialogs, buttons and input fields.
  final double cornerRadius;

  final double cardElevation;
  final EdgeInsets cardMargin;

  /// How tightly rows are packed. Negative values mean denser.
  final VisualDensity density;

  /// Draw a border instead of relying on the shadow. Reads much better at
  /// elevation 0, where a card would otherwise be invisible.
  final bool outlinedCards;

  final double? dividerThickness;
  final double? appBarElevation;
  final bool centerAppBarTitle;

  /// Typography. Only families that exist on Windows and Android are used, each
  /// with the generic name as the last fallback.
  final String? fontFamily;
  final List<String>? fontFamilyFallback;

  /// Applied to headlines and titles; lets a design read as "bold" or "quiet"
  /// without touching every widget.
  final FontWeight? titleWeight;
  final double? letterSpacing;

  /// Use filled buttons rather than the elevated ones Material 2 defaults to.
  final bool filledButtons;

  static const classic = AppThemeDesign();

  /// Everything a little tighter, so more fits on one screen.
  static const compact = AppThemeDesign(
    cornerRadius: 2,
    cardElevation: 0,
    cardMargin: EdgeInsets.symmetric(horizontal: 6, vertical: 2),
    density: VisualDensity(horizontal: -2, vertical: -3),
    outlinedCards: true,
    dividerThickness: 0.5,
    appBarElevation: 0,
  );

  /// Big radii, generous spacing, soft shadows.
  static const soft = AppThemeDesign(
    cornerRadius: 20,
    cardElevation: 3,
    cardMargin: EdgeInsets.symmetric(horizontal: 12, vertical: 8),
    density: VisualDensity(vertical: 1),
    appBarElevation: 0,
    centerAppBarTitle: true,
    filledButtons: true,
  );

  /// Hard edges, heavy borders, bold headings — made to be readable.
  static const contrast = AppThemeDesign(
    cornerRadius: 0,
    cardElevation: 0,
    outlinedCards: true,
    dividerThickness: 1.5,
    appBarElevation: 0,
    titleWeight: FontWeight.w800,
    letterSpacing: 0.2,
  );

  /// A serif face and calm surfaces, like a printed timetable.
  static const paper = AppThemeDesign(
    cornerRadius: 2,
    cardElevation: 0,
    cardMargin: EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    outlinedCards: true,
    dividerThickness: 0.5,
    appBarElevation: 0,
    centerAppBarTitle: true,
    fontFamily: "Georgia",
    fontFamilyFallback: ["Times New Roman", "Noto Serif", "serif"],
  );

  /// Monospace and square, for people who like their register to look like a
  /// terminal.
  static const mono = AppThemeDesign(
    cornerRadius: 0,
    cardElevation: 0,
    cardMargin: EdgeInsets.symmetric(horizontal: 6, vertical: 3),
    density: VisualDensity(horizontal: -1, vertical: -2),
    outlinedCards: true,
    dividerThickness: 1,
    appBarElevation: 0,
    fontFamily: "Consolas",
    fontFamilyFallback: ["Roboto Mono", "DejaVu Sans Mono", "monospace"],
    letterSpacing: -0.2,
  );

  /// Material 3's own shapes.
  static const material3 = AppThemeDesign(
    cornerRadius: 12,
    appBarElevation: 0,
  );

  /// Frosted panes on a soft gradient — after the "glass" design of Tobias
  /// Bucci's fork (#38).
  static const glass = AppThemeDesign(
    cornerRadius: 18,
    cardElevation: 0,
    cardMargin: EdgeInsets.symmetric(horizontal: 10, vertical: 5),
    outlinedCards: true,
    appBarElevation: 0,
    filledButtons: true,
  );
}

/// The light behind the glass design, painted under the whole app.
class GlassBackdrop extends StatelessWidget {
  const GlassBackdrop({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    final accent = theme.colorScheme.primary;
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: dark
              ? const [Color(0xFF0E1328), Color(0xFF1A1236), Color(0xFF0A2427)]
              : const [Color(0xFFE6EBFF), Color(0xFFF6E9FF), Color(0xFFE1F5F2)],
        ),
      ),
      child: Stack(
        children: [
          // Two soft lights, so the panes have something to be frosted over.
          Positioned(
            top: -120,
            left: -80,
            child: _Glow(color: accent.withValues(alpha: dark ? 0.35 : 0.30)),
          ),
          Positioned(
            bottom: -140,
            right: -100,
            child: _Glow(
                color: (dark ? Colors.tealAccent : Colors.pinkAccent)
                    .withValues(alpha: dark ? 0.18 : 0.22)),
          ),
          Positioned.fill(child: child),
        ],
      ),
    );
  }
}

class _Glow extends StatelessWidget {
  const _Glow({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Container(
        width: 420,
        height: 420,
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          gradient: RadialGradient(colors: [color, color.withValues(alpha: 0)]),
        ),
      ),
    );
  }
}

class AppThemePreset {
  const AppThemePreset({
    required this.id,
    required String name,
    required String description,
    required this.swatch,
    this.design = AppThemeDesign.classic,
    this.useMaterial3 = false,
    this.pureBlackDark = false,
    this.lightScaffoldOverride,
    this.lightSurfaceOverride,
    this.darkScaffoldOverride,
    this.darkSurfaceOverride,
    this.glass = false,
  })  : _name = name,
        _description = description;

  /// See-through surfaces over [GlassBackdrop] (#38).
  final bool glass;

  /// Stored in the settings; must stay stable.
  final String id;

  /// German; shown through tr() (#35).
  final String _name, _description;
  String get name => tr(_name);
  String get description => tr(_description);

  /// The accent colour. A full [MaterialColor] because the Material 2 base
  /// needs the shades, not just one tone.
  final MaterialColor swatch;

  final AppThemeDesign design;

  /// Opt into Material 3. Only "Modern" does.
  final bool useMaterial3;

  /// Use a true black background in dark mode (easier on OLED screens).
  final bool pureBlackDark;

  /// Presets that want their own paper rather than the original's greys.
  final Color? lightScaffoldOverride, lightSurfaceOverride;
  final Color? darkScaffoldOverride, darkSurfaceOverride;

  /// The colour shown as this preset's dot in the settings.
  Color get previewColor => swatch;

  ThemeData build(Brightness brightness, TargetPlatform? platform) {
    final isDark = brightness == Brightness.dark;

    final ThemeData base;
    if (useMaterial3) {
      base = ThemeData(
        colorSchemeSeed: swatch,
        brightness: brightness,
        platform: platform,
      );
    } else {
      base = ThemeData(
        primarySwatch: swatch,
        brightness: brightness,
        platform: platform,
        useMaterial3: false,
      );
    }

    final scaffold = isDark
        ? darkScaffoldOverride ?? (pureBlackDark ? Colors.black : _darkScaffold)
        : lightScaffoldOverride ?? _lightScaffold;
    final surface = isDark
        ? darkSurfaceOverride ??
            (pureBlackDark ? const Color(0xFF121212) : _darkSurface)
        : lightSurfaceOverride ?? _lightSurface;

    // Material 3 derives its own surfaces, and they are part of what makes it
    // look the way it does — only the Material 2 presets get the pinned greys.
    final colorScheme = useMaterial3
        ? base.colorScheme
        : base.colorScheme.copyWith(surface: surface);

    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(design.cornerRadius),
      side: design.outlinedCards
          ? BorderSide(color: colorScheme.outlineVariant)
          : BorderSide.none,
    );

    var textTheme = base.textTheme;
    if (design.fontFamily != null) {
      textTheme = textTheme.apply(
        fontFamily: design.fontFamily,
        fontFamilyFallback: design.fontFamilyFallback,
      );
    }
    if (design.letterSpacing != null) {
      textTheme = _withLetterSpacing(textTheme, design.letterSpacing!);
    }
    if (design.titleWeight != null) {
      TextStyle? weigh(TextStyle? style) =>
          style?.copyWith(fontWeight: design.titleWeight);
      textTheme = textTheme.copyWith(
        headlineSmall: weigh(textTheme.headlineSmall),
        headlineMedium: weigh(textTheme.headlineMedium),
        titleLarge: weigh(textTheme.titleLarge),
        titleMedium: weigh(textTheme.titleMedium),
      );
    }

    if (glass) {
      return _glass(base, colorScheme, textTheme, isDark);
    }

    return base.copyWith(
      scaffoldBackgroundColor: useMaterial3 ? null : scaffold,
      canvasColor: useMaterial3 ? null : scaffold,
      cardColor: useMaterial3 ? null : surface,
      colorScheme: colorScheme,
      textTheme: textTheme,
      visualDensity: design.density,
      dividerTheme: design.dividerThickness == null
          ? base.dividerTheme
          : base.dividerTheme.copyWith(thickness: design.dividerThickness),
      cardTheme: base.cardTheme.copyWith(
        elevation: design.cardElevation,
        margin: design.cardMargin,
        shape: shape,
        color: useMaterial3 ? null : surface,
      ),
      dialogTheme: base.dialogTheme.copyWith(
        backgroundColor: useMaterial3 ? null : surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(
            // A dialog with square corners looks broken; keep a minimum.
            design.cornerRadius < 4 ? 4 : design.cornerRadius,
          ),
        ),
      ),
      appBarTheme: base.appBarTheme.copyWith(
        elevation: design.appBarElevation,
        scrolledUnderElevation: design.appBarElevation,
        centerTitle: design.centerAppBarTitle,
      ),
      inputDecorationTheme: base.inputDecorationTheme.copyWith(
        border: OutlineInputBorder(
          borderRadius: BorderRadius.circular(design.cornerRadius),
        ),
      ),
      elevatedButtonTheme: ElevatedButtonThemeData(
        style: ElevatedButton.styleFrom(
          elevation: design.cardElevation == 0 ? 0 : null,
          backgroundColor: design.filledButtons ? colorScheme.primary : null,
          foregroundColor: design.filledButtons ? colorScheme.onPrimary : null,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(design.cornerRadius),
          ),
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(design.cornerRadius),
          ),
        ),
      ),
      floatingActionButtonTheme: base.floatingActionButtonTheme.copyWith(
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(
            design.cornerRadius < 4 ? 4 : design.cornerRadius,
          ),
        ),
      ),
    );
  }
}

ThemeData _glass(
    ThemeData base, ColorScheme scheme, TextTheme textTheme, bool isDark) {
  final pane = isDark
      ? Colors.white.withValues(alpha: 0.08)
      : Colors.white.withValues(alpha: 0.55);
  final edge = isDark
      ? Colors.white.withValues(alpha: 0.16)
      : Colors.white.withValues(alpha: 0.85);
  // Dialogs and menus float over content, not over the backdrop: nearly solid.
  final solid = isDark ? const Color(0xF0202436) : const Color(0xF5FAFAFF);
  final radius = BorderRadius.circular(AppThemeDesign.glass.cornerRadius);
  return base.copyWith(
    scaffoldBackgroundColor: Colors.transparent,
    canvasColor: solid,
    cardColor: pane,
    colorScheme: scheme.copyWith(surface: solid),
    textTheme: textTheme,
    cardTheme: base.cardTheme.copyWith(
      color: pane,
      elevation: 0,
      margin: AppThemeDesign.glass.cardMargin,
      shape: RoundedRectangleBorder(
          borderRadius: radius, side: BorderSide(color: edge)),
    ),
    appBarTheme: base.appBarTheme.copyWith(
      backgroundColor: isDark
          ? Colors.white.withValues(alpha: 0.06)
          : Colors.white.withValues(alpha: 0.45),
      foregroundColor: scheme.onSurface,
      elevation: 0,
      scrolledUnderElevation: 0,
      shadowColor: Colors.transparent,
      surfaceTintColor: Colors.transparent,
    ),
    dialogTheme: base.dialogTheme.copyWith(
      backgroundColor: solid,
      shape: RoundedRectangleBorder(borderRadius: radius),
    ),
    bottomSheetTheme: base.bottomSheetTheme
        .copyWith(backgroundColor: solid, modalBackgroundColor: solid),
    popupMenuTheme: base.popupMenuTheme.copyWith(color: solid),
    dividerTheme: base.dividerTheme.copyWith(color: edge),
    inputDecorationTheme: base.inputDecorationTheme.copyWith(
      filled: true,
      fillColor: pane,
      border: OutlineInputBorder(borderRadius: radius),
    ),
    elevatedButtonTheme: ElevatedButtonThemeData(
      style: ElevatedButton.styleFrom(
        elevation: 0,
        backgroundColor: scheme.primary,
        foregroundColor: scheme.onPrimary,
        shape: RoundedRectangleBorder(borderRadius: radius),
      ),
    ),
    outlinedButtonTheme: OutlinedButtonThemeData(
      style: OutlinedButton.styleFrom(
          shape: RoundedRectangleBorder(borderRadius: radius)),
    ),
    floatingActionButtonTheme: base.floatingActionButtonTheme.copyWith(
      elevation: 2,
      shape: RoundedRectangleBorder(borderRadius: radius),
    ),
    snackBarTheme: base.snackBarTheme.copyWith(
      behavior: SnackBarBehavior.floating,
      shape: RoundedRectangleBorder(borderRadius: radius),
    ),
  );
}

/// Shifts the letter spacing of every style by [delta].
///
/// `TextTheme.apply` can change the family and the size but not the spacing, so
/// the slots are mapped by hand.
TextTheme _withLetterSpacing(TextTheme theme, double delta) {
  TextStyle? shift(TextStyle? style) => style?.copyWith(
        letterSpacing: (style.letterSpacing ?? 0) + delta,
      );
  return TextTheme(
    displayLarge: shift(theme.displayLarge),
    displayMedium: shift(theme.displayMedium),
    displaySmall: shift(theme.displaySmall),
    headlineLarge: shift(theme.headlineLarge),
    headlineMedium: shift(theme.headlineMedium),
    headlineSmall: shift(theme.headlineSmall),
    titleLarge: shift(theme.titleLarge),
    titleMedium: shift(theme.titleMedium),
    titleSmall: shift(theme.titleSmall),
    bodyLarge: shift(theme.bodyLarge),
    bodyMedium: shift(theme.bodyMedium),
    bodySmall: shift(theme.bodySmall),
    labelLarge: shift(theme.labelLarge),
    labelMedium: shift(theme.labelMedium),
    labelSmall: shift(theme.labelSmall),
  );
}

/// The preset used when nothing was chosen yet: the original look.
const defaultThemePresetId = "original";

const appThemePresets = <AppThemePreset>[
  AppThemePreset(
    id: "original",
    name: "Original",
    description: "Das Aussehen der ursprünglichen App",
    swatch: Colors.deepOrange,
  ),
  AppThemePreset(
    id: "compact",
    name: "Kompakt",
    description: "Enge Zeilen, dünne Linien – mehr auf einen Blick",
    swatch: Colors.blueGrey,
    design: AppThemeDesign.compact,
  ),
  AppThemePreset(
    id: "soft",
    name: "Weich",
    description: "Runde Karten, viel Luft, mittige Titel",
    swatch: Colors.teal,
    design: AppThemeDesign.soft,
  ),
  AppThemePreset(
    id: "contrast",
    name: "Kontrast",
    description: "Kanten, kräftige Rahmen, fette Überschriften",
    swatch: Colors.indigo,
    design: AppThemeDesign.contrast,
  ),
  AppThemePreset(
    id: "paper",
    name: "Papier",
    description: "Serifenschrift auf warmem Untergrund",
    swatch: Colors.brown,
    design: AppThemeDesign.paper,
    lightScaffoldOverride: Color(0xFFF4EEE4),
    lightSurfaceOverride: Color(0xFFFBF7F0),
    darkScaffoldOverride: Color(0xFF2B2622),
    darkSurfaceOverride: Color(0xFF3A342E),
  ),
  AppThemePreset(
    id: "terminal",
    name: "Terminal",
    description: "Feste Zeichenbreite, kantig, grün auf schwarz",
    swatch: Colors.green,
    design: AppThemeDesign.mono,
    lightScaffoldOverride: Color(0xFFF2F4F2),
    lightSurfaceOverride: Colors.white,
    darkScaffoldOverride: Color(0xFF0C0F0C),
    darkSurfaceOverride: Color(0xFF151A15),
  ),
  AppThemePreset(
    id: "ocean",
    name: "Ozean",
    description: "Blau, sonst wie das Original",
    swatch: Colors.blue,
  ),
  AppThemePreset(
    id: "forest",
    name: "Wald",
    description: "Grün, sonst wie das Original",
    swatch: Colors.green,
  ),
  AppThemePreset(
    id: "grape",
    name: "Traube",
    description: "Violett, sonst wie das Original",
    swatch: Colors.deepPurple,
  ),
  AppThemePreset(
    id: "bordeaux",
    name: "Bordeaux",
    description: "Dunkelrot, sonst wie das Original",
    swatch: Colors.red,
  ),
  AppThemePreset(
    id: "midnight",
    name: "Mitternacht",
    description: "Schwarzer Hintergrund im Dunkelmodus (spart Akku auf OLED)",
    swatch: Colors.deepOrange,
    pureBlackDark: true,
  ),
  AppThemePreset(
    id: "modern",
    name: "Modern",
    description: "Material 3 — flächiger, alles in einem Farbton",
    swatch: Colors.deepOrange,
    design: AppThemeDesign.material3,
    useMaterial3: true,
  ),
  AppThemePreset(
    id: "glass",
    name: "Glas",
    description: "Durchscheinende Flächen auf sanftem Verlauf "
        "(nach dem Design von Tobias Bucci)",
    swatch: Colors.indigo,
    design: AppThemeDesign.glass,
    useMaterial3: true,
    glass: true,
  ),
  AppThemePreset(
    id: "glass-teal",
    name: "Glas Türkis",
    description: "Das Glas-Design in Türkis",
    swatch: Colors.teal,
    design: AppThemeDesign.glass,
    useMaterial3: true,
    glass: true,
  ),
];

/// The preset with [id], falling back to the default for unknown ids.
AppThemePreset themePresetById(String? id) {
  for (final preset in appThemePresets) {
    if (preset.id == id) return preset;
  }
  return appThemePresets.first;
}
