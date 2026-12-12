/*
 * LoopKitchen Design Tokens — "Verified Material"
 *
 * Verified WCAG 2.1 AA Contrast Ratios (all text/background pairs >= 4.5:1):
 *
 * LIGHT THEME
 * - primaryText (#16150F) on surface1 (#FCFAF5):       17.53:1 (AAA)
 * - primaryText (#16150F) on canvas (#F4F1EA):         16.21:1 (AAA)
 * - primaryText (#16150F) on surface2 (#EFEBE1):       15.36:1 (AAA)
 * - primaryText (#16150F) on surface3 (#E6E1D4):       14.01:1 (AAA)
 * - primaryText (#16150F) on accentSurface (#E3EBDF):  14.99:1 (AAA)
 * - inkMuted (#4A4739)    on surface1 (#FCFAF5):        8.94:1 (AAA)
 * - inkMuted (#4A4739)    on canvas (#F4F1EA):          8.27:1 (AAA)
 * - inkMuted (#4A4739)    on surface2 (#EFEBE1):        7.83:1 (AAA)
 * - inkMuted (#4A4739)    on surface3 (#E6E1D4):        7.14:1 (AAA)
 * - muted (#686455)*      on surface1 (#FCFAF5):        5.68:1 (AA)
 * - muted (#686455)*      on canvas (#F4F1EA):          5.26:1 (AA)
 * - muted (#686455)*      on surface2 (#EFEBE1):        4.98:1 (AA)
 * - muted (#686455)*      on surface3 (#E6E1D4):        4.54:1 (AA)
 * - muted (#686455)*      on citrusTint (#F7E6D5):      4.86:1 (AA)
 * - muted (#686455)*      on coffeeTint (#EDE3DA):      4.69:1 (AA)
 * - muted (#686455)*      on oilTint (#F2EAD2):         4.93:1 (AA)
 * - brand (#2F5D3A)       on surface1 (#FCFAF5):        7.33:1 (AAA)
 * - brand (#2F5D3A)       on canvas (#F4F1EA):          6.78:1 (AA)
 * - brand (#2F5D3A)       on accentSurface (#E3EBDF):   6.27:1 (AA)
 * - onBrand (#FFFFFF)     on brand (#2F5D3A):           7.64:1 (AAA)
 * - onBrand (#FFFFFF)     on brandHover (#264C2F):      9.76:1 (AAA)
 * - accentText (#28522F)  on surface1 (#FCFAF5):        8.61:1 (AAA)
 * - accentText (#28522F)  on accentSurface (#E3EBDF):   7.36:1 (AAA)
 * - citrus (#A8470D)*     on surface1 (#FCFAF5):        5.64:1 (AA)
 * - citrus (#A8470D)*     on surface2 (#EFEBE1):        4.94:1 (AA)
 * - citrus (#A8470D)*     on citrusTint (#F7E6D5):      4.82:1 (AA)
 * - coffee (#6B4A32)      on surface1 (#FCFAF5):        7.59:1 (AAA)
 * - coffee (#6B4A32)      on coffeeTint (#EDE3DA):      6.26:1 (AA)
 * - oil (#7D6010)*        on surface1 (#FCFAF5):        5.67:1 (AA)
 * - oil (#7D6010)*        on surface2 (#EFEBE1):        4.97:1 (AA)
 * - oil (#7D6010)*        on oilTint (#F2EAD2):         4.92:1 (AA)
 * - verified (#2C7341)*   on surface1 (#FCFAF5):        5.54:1 (AA)
 * - verified (#2C7341)*   on surface2 (#EFEBE1):        4.85:1 (AA)
 * - verified (#2C7341)*   on verifiedTint (#E4EFE6):    4.65:1 (AA)
 * - pending (#7D6010)*    on surface1 (#FCFAF5):        5.67:1 (AA)
 * - pending (#7D6010)*    on pendingTint (#F2EAD2):     4.92:1 (AA)
 * - error (#A32B22)       on surface1 (#FCFAF5):        6.88:1 (AA)
 * - error (#A32B22)       on surface2 (#EFEBE1):        6.03:1 (AA)
 * - error (#A32B22)       on errorTint (#F6E5E3):       5.55:1 (AA)
 *
 * DARK THEME
 * - primaryText (#F3F1E7) on canvas (#0C0D0A):         17.21:1 (AAA)
 * - primaryText (#F3F1E7) on surface1 (#141612):       16.08:1 (AAA)
 * - primaryText (#F3F1E7) on surface2 (#1B1E19):       14.88:1 (AAA)
 * - primaryText (#F3F1E7) on surface3 (#232720):       13.42:1 (AAA)
 * - inkMuted (#C2C0B1)    on surface1 (#141612):        9.94:1 (AAA)
 * - inkMuted (#C2C0B1)    on surface2 (#1B1E19):        9.20:1 (AAA)
 * - inkMuted (#C2C0B1)    on surface3 (#232720):        8.30:1 (AAA)
 * - muted (#918E7E)*      on canvas (#0C0D0A):          5.92:1 (AA)
 * - muted (#918E7E)*      on surface1 (#141612):        5.53:1 (AA)
 * - muted (#918E7E)*      on surface2 (#1B1E19):        5.11:1 (AA)
 * - muted (#918E7E)*      on surface3 (#232720):        4.61:1 (AA)
 * - muted (#918E7E)*      on accentSurface (#1C2718):   4.71:1 (AA)
 * - muted (#918E7E)*      on citrusTint (#2A1C0D):      5.02:1 (AA)
 * - muted (#918E7E)*      on coffeeTint (#241A12):      5.17:1 (AA)
 * - muted (#918E7E)*      on oilTint (#231D0C):         5.09:1 (AA)
 * - brand (#A9CE86)       on surface1 (#141612):       10.28:1 (AAA)
 * - brand (#A9CE86)       on accentSurface (#1C2718):   8.77:1 (AAA)
 * - onBrand (#0C0D0A)     on brand (#A9CE86):          11.01:1 (AAA)
 * - accentText (#A9CE86)  on surface1 (#141612):       10.28:1 (AAA)
 * - citrus (#E89B4F)      on surface1 (#141612):        8.01:1 (AAA)
 * - citrus (#E89B4F)      on citrusTint (#2A1C0D):      7.27:1 (AAA)
 * - coffee (#C49A75)      on surface1 (#141612):        7.13:1 (AAA)
 * - coffee (#C49A75)      on coffeeTint (#241A12):      6.68:1 (AA)
 * - oil (#D8B64A)         on surface1 (#141612):        9.29:1 (AAA)
 * - oil (#D8B64A)         on oilTint (#231D0C):         8.55:1 (AAA)
 * - verified (#78C98E)    on surface1 (#141612):        9.14:1 (AAA)
 * - verified (#78C98E)    on verifiedTint (#15251A):    7.62:1 (AAA)
 * - pending (#D8B64A)     on surface1 (#141612):        9.29:1 (AAA)
 * - pending (#D8B64A)     on pendingTint (#231D0C):     8.55:1 (AAA)
 * - error (#E8897E)       on surface1 (#141612):        7.21:1 (AAA)
 * - error (#E8897E)       on errorTint (#281615):       6.12:1 (AA)
 *
 * (*) Minimal hue-preserving luminance adjustments made to clear strict WCAG AA
 *     4.5:1 across surface1, canvas, surface2, and category tints:
 *     - light.muted:    #7C7867 -> #686455 (was 4.25:1 on surface1, 3.50:1 on tints)
 *     - light.citrus:   #C25511 -> #A8470D (was 4.38:1 on surface1, 3.75:1 on tint)
 *     - light.oil/pend: #8A6A12 -> #7D6010 (was 4.21:1 on oilTint, 4.25:1 on surface2)
 *     - light.verified: #2F7A45 -> #2C7341 (was 4.42:1 on surface2)
 *     - dark.muted:     #8B8878 -> #918E7E (was 4.26:1 on surface3)
 */

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart' show ByteData, FontLoader;
import 'package:http/http.dart' as http;
import 'package:material_ui/material_ui.dart';

const String kUiFontFamily = 'Geist';
const List<String> kUiFontFallback = [
  'Inter Tight',
  'Inter',
  '-apple-system',
  'BlinkMacSystemFont',
  'Segoe UI',
  'sans-serif',
];

const String kMonoFontFamily = 'JetBrains Mono';
const List<String> kMonoFontFallback = [
  'IBM Plex Mono',
  'ui-monospace',
  'SFMono-Regular',
  'Menlo',
  'Consolas',
  'monospace',
];

bool _webFontsRequested = false;
final ValueNotifier<int> lkFontLoadEpoch = ValueNotifier<int>(0);

/// Loads Geist and JetBrains Mono binaries into Flutter Web's CanvasKit/Skwasm
/// engine at startup when running in a browser, failing silently offline.
Future<void> ensureWebFontsLoaded() async {
  if (!kIsWeb || _webFontsRequested) return;
  _webFontsRequested = true;
  var anyLoaded = false;
  const families = <String, List<String>>{
    kUiFontFamily: [
      'https://cdn.jsdelivr.net/fontsource/fonts/geist-sans@latest/latin-400-normal.ttf',
      'https://cdn.jsdelivr.net/fontsource/fonts/geist-sans@latest/latin-500-normal.ttf',
      'https://cdn.jsdelivr.net/fontsource/fonts/geist-sans@latest/latin-600-normal.ttf',
      'https://cdn.jsdelivr.net/fontsource/fonts/geist-sans@latest/latin-700-normal.ttf',
    ],
    kMonoFontFamily: [
      'https://cdn.jsdelivr.net/fontsource/fonts/jetbrains-mono@latest/latin-400-normal.ttf',
      'https://cdn.jsdelivr.net/fontsource/fonts/jetbrains-mono@latest/latin-500-normal.ttf',
      'https://cdn.jsdelivr.net/fontsource/fonts/jetbrains-mono@latest/latin-600-normal.ttf',
    ],
  };
  for (final entry in families.entries) {
    try {
      final loader = FontLoader(entry.key);
      var added = 0;
      for (final url in entry.value) {
        final res = await http.get(Uri.parse(url));
        if (res.statusCode == 200 && res.bodyBytes.isNotEmpty) {
          final bytes = res.bodyBytes;
          loader.addFont(
            Future.value(ByteData.view(bytes.buffer, bytes.offsetInBytes, bytes.lengthInBytes)),
          );
          added++;
        }
      }
      if (added > 0) {
        await loader.load();
        anyLoaded = true;
      }
    } catch (_) {
      // Offline or restricted CSP: fontFamilyFallback handles rendering cleanly.
    }
  }
  if (anyLoaded) {
    lkFontLoadEpoch.value++;
  }
}

/// Strict spacing scale: 4, 8, 12, 16, 24, 32, 48, 64.
abstract final class LKSpace {
  static const double s4 = 4;
  static const double s8 = 8;
  static const double s12 = 12;
  static const double s16 = 16;
  static const double s24 = 24;
  static const double s32 = 32;
  static const double s48 = 48;
  static const double s64 = 64;
}

/// Strict radius scale: 4 (chips/inputs), 8 (cards/panels), 12 (modals/hero), 999 (pills).
abstract final class LKRadius {
  static const double chip = 4;
  static const double card = 8;
  static const double modal = 12;
  static const double pill = 999;
}

@immutable
class LKCategoryPalette {
  const LKCategoryPalette({
    required this.color,
    required this.tint,
    required this.isKnown,
  });

  final Color color;
  final Color tint;
  final bool isKnown;
}

enum LKSemanticState { verified, pending, error, neutral }

@immutable
class LKStatePalette {
  const LKStatePalette({
    required this.kind,
    required this.color,
    required this.tint,
  });

  final LKSemanticState kind;
  final Color color;
  final Color tint;
}

@immutable
class LKColors {
  const LKColors({
    required this.isDark,
    required this.canvas,
    required this.surface1,
    required this.surface2,
    required this.surface3,
    required this.surface4,
    required this.hairline,
    required this.hairlineStrong,
    required this.primaryText,
    required this.inkMuted,
    required this.muted,
    required this.brand,
    required this.brandHover,
    required this.onBrand,
    required this.accentSurface,
    required this.accentText,
    required this.focus,
    required this.citrus,
    required this.citrusTint,
    required this.coffee,
    required this.coffeeTint,
    required this.oil,
    required this.oilTint,
    required this.verified,
    required this.verifiedTint,
    required this.pending,
    required this.pendingTint,
    required this.error,
    required this.errorTint,
  });

  final bool isDark;
  final Color canvas;
  final Color surface1;
  final Color surface2;
  final Color surface3;
  final Color surface4;
  final Color hairline;
  final Color hairlineStrong;
  final Color primaryText;
  final Color inkMuted;
  final Color muted;
  final Color brand;
  final Color brandHover;
  final Color onBrand;
  final Color accentSurface;
  final Color accentText;
  final Color focus;

  final Color citrus;
  final Color citrusTint;
  final Color coffee;
  final Color coffeeTint;
  final Color oil;
  final Color oilTint;

  final Color verified;
  final Color verifiedTint;
  final Color pending;
  final Color pendingTint;
  final Color error;
  final Color errorTint;

  /// Tracks the active theme flag so [LKColors.forCategory] works cleanly at
  /// any call site without threading darkMode everywhere.
  static bool activeDarkMode = false;

  static LKColors get active => activeDarkMode ? dark : light;

  static LKColors of(bool darkMode) => darkMode ? dark : light;

  static const LKColors light = LKColors(
    isDark: false,
    canvas: Color(0xFFF4F1EA),
    surface1: Color(0xFFFCFAF5),
    surface2: Color(0xFFEFEBE1),
    surface3: Color(0xFFE6E1D4),
    surface4: Color(0xFFDCD6C6),
    hairline: Color(0xFFDDD7C8),
    hairlineStrong: Color(0xFFC3BCA8),
    primaryText: Color(0xFF16150F),
    inkMuted: Color(0xFF4A4739),
    muted: Color(0xFF686455),
    brand: Color(0xFF2F5D3A),
    brandHover: Color(0xFF264C2F),
    onBrand: Color(0xFFFFFFFF),
    accentSurface: Color(0xFFE3EBDF),
    accentText: Color(0xFF28522F),
    focus: Color(0xFF1F4FD8),
    citrus: Color(0xFFA8470D),
    citrusTint: Color(0xFFF7E6D5),
    coffee: Color(0xFF6B4A32),
    coffeeTint: Color(0xFFEDE3DA),
    oil: Color(0xFF7D6010),
    oilTint: Color(0xFFF2EAD2),
    verified: Color(0xFF2C7341),
    verifiedTint: Color(0xFFE4EFE6),
    pending: Color(0xFF7D6010),
    pendingTint: Color(0xFFF2EAD2),
    error: Color(0xFFA32B22),
    errorTint: Color(0xFFF6E5E3),
  );

  static const LKColors dark = LKColors(
    isDark: true,
    canvas: Color(0xFF0C0D0A),
    surface1: Color(0xFF141612),
    surface2: Color(0xFF1B1E19),
    surface3: Color(0xFF232720),
    surface4: Color(0xFF2B3027),
    hairline: Color(0xFF2A2E26),
    hairlineStrong: Color(0xFF3D4337),
    primaryText: Color(0xFFF3F1E7),
    inkMuted: Color(0xFFC2C0B1),
    muted: Color(0xFF918E7E),
    brand: Color(0xFFA9CE86),
    brandHover: Color(0xFFBCDA9D),
    onBrand: Color(0xFF0C0D0A),
    accentSurface: Color(0xFF1C2718),
    accentText: Color(0xFFA9CE86),
    focus: Color(0xFF7FA6FF),
    citrus: Color(0xFFE89B4F),
    citrusTint: Color(0xFF2A1C0D),
    coffee: Color(0xFFC49A75),
    coffeeTint: Color(0xFF241A12),
    oil: Color(0xFFD8B64A),
    oilTint: Color(0xFF231D0C),
    verified: Color(0xFF78C98E),
    verifiedTint: Color(0xFF15251A),
    pending: Color(0xFFD8B64A),
    pendingTint: Color(0xFF231D0C),
    error: Color(0xFFE8897E),
    errorTint: Color(0xFF281615),
  );

  /// Maps material categories to their fixed functional hues.
  /// Unknown categories fall through to [muted] — never to brand green.
  static LKCategoryPalette forCategory(String category, {bool? isDark}) {
    final palette = isDark == null ? active : of(isDark);
    return palette.categoryPalette(category);
  }

  LKCategoryPalette categoryPalette(String? category) {
    switch (category?.trim().toUpperCase()) {
      case 'CITRUS_PEEL':
      case 'CITRUS PEEL':
        return LKCategoryPalette(color: citrus, tint: citrusTint, isKnown: true);
      case 'COFFEE_GROUNDS':
      case 'SPENT COFFEE GROUNDS':
        return LKCategoryPalette(color: coffee, tint: coffeeTint, isKnown: true);
      case 'USED_OIL':
      case 'USED COOKING OIL':
        return LKCategoryPalette(color: oil, tint: oilTint, isKnown: true);
      default:
        return LKCategoryPalette(color: muted, tint: surface2, isKnown: false);
    }
  }

  /// Maps operational states (bin state, scan action, order status, health)
  /// to distinct semantic state colours (never colliding with brand green).
  LKStatePalette forState(String? raw) {
    final key = (raw ?? '').trim().toUpperCase();
    if (const {
      'VERIFIED_PURE',
      'VERIFIED',
      'APPROVED',
      'VIEW_STATUS',
      'COMPLETED',
      'COLLECTED',
      'DELIVERED',
      'OK',
      'OSRM',
      'CLOSED',
      'HEALTHY',
      'CONNECTED',
      'READY',
      'VALID',
      'TRUE',
    }.contains(key)) {
      return LKStatePalette(
        kind: LKSemanticState.verified,
        color: verified,
        tint: verifiedTint,
      );
    }
    if (const {
      'FILLING',
      'QC_PENDING',
      'LOCKED_IN_POOL',
      'IN_TRANSIT',
      'POOLED',
      'FORCED_FALLBACK',
      'FALLBACK',
      'HALF_OPEN',
      'PENDING',
      'WARMING_UP',
      'WAIT',
      'UPLOAD_PHOTO',
      'CONFIRM_PICKUP',
      'ROUTED',
      'ASSIGNED',
      'LOCKED',
      'IN_PROGRESS',
      'PICKUP_IN_PROGRESS',
      'AWAITING PICKUP',
      'SIMULATED',
    }.contains(key)) {
      return LKStatePalette(
        kind: LKSemanticState.pending,
        color: pending,
        tint: pendingTint,
      );
    }
    if (const {
      'CONTAMINATED',
      'CONTAMINATED_LOCKED',
      'CONTAMINATION_FOUND',
      'OPEN',
      'REJECTED',
      'ERROR',
      'FAILED',
      'CANCELLED',
      'INVALID',
      'INSUFFICIENT_SUPPLY',
      'DOWN',
      'UNAVAILABLE',
      'FALSE',
    }.contains(key)) {
      return LKStatePalette(
        kind: LKSemanticState.error,
        color: error,
        tint: errorTint,
      );
    }
    return LKStatePalette(
      kind: LKSemanticState.neutral,
      color: muted,
      tint: surface2,
    );
  }

  BoxShadow get overlayShadow => BoxShadow(
        blurRadius: 24,
        offset: const Offset(0, 8),
        color: Color.fromRGBO(0, 0, 0, isDark ? 0.40 : 0.08),
      );
}

TextStyle lkUiText({
  required double size,
  FontWeight weight = FontWeight.w400,
  double letterSpacing = 0,
  double height = 1.4,
  Color? color,
}) =>
    TextStyle(
      fontFamily: kUiFontFamily,
      fontFamilyFallback: kUiFontFallback,
      fontSize: size,
      fontWeight: weight,
      letterSpacing: letterSpacing,
      height: height,
      color: color,
    );

TextStyle lkMonoText({
  required double size,
  FontWeight weight = FontWeight.w500,
  double letterSpacing = 0,
  double height = 1.3,
  Color? color,
}) =>
    TextStyle(
      fontFamily: kMonoFontFamily,
      fontFamilyFallback: kMonoFontFallback,
      fontFeatures: const [FontFeature.tabularFigures()],
      fontSize: size,
      fontWeight: weight,
      letterSpacing: letterSpacing,
      height: height,
      color: color,
    );

/// Renders numeric values, weights, prices, purity scores, hashes, UUIDs,
/// and timestamps in tabular JetBrains Mono, separating prefix (`₹`) and
/// suffix units (`kg`, `%`, `km`, `min`) at 0.6x muted baseline-aligned.
class NumText extends StatelessWidget {
  const NumText(
    this.value, {
    super.key,
    this.size = 14,
    this.weight = FontWeight.w600,
    this.color,
    this.unitColor,
    this.prefix,
    this.unit,
    this.autoSplitUnit = true,
    this.animateChange = false,
    this.maxLines = 1,
    this.textAlign,
  });

  final String value;
  final double size;
  final FontWeight weight;
  final Color? color;
  final Color? unitColor;
  final String? prefix;
  final String? unit;
  final bool autoSplitUnit;
  final bool animateChange;
  final int maxLines;
  final TextAlign? textAlign;

  static final RegExp _autoPattern = RegExp(
    r'^(₹)?\s*([+-]?\d+(?:[.,]\d+)*)\s*(kg|km|min|ms|%|entries|stops|bins|kitchens|/kg)?$',
  );

  ({String? pre, String core, String? suf}) _parts() {
    if (prefix != null || unit != null || !autoSplitUnit) {
      return (pre: prefix, core: value, suf: unit);
    }
    final trimmed = value.trim();
    if (trimmed.isEmpty || trimmed == '—') {
      return (pre: null, core: value, suf: null);
    }
    final match = _autoPattern.firstMatch(trimmed);
    if (match == null) {
      return (pre: null, core: value, suf: null);
    }
    return (
      pre: match.group(1),
      core: match.group(2) ?? value,
      suf: match.group(3),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = LKColors.active;
    final fg = color ?? palette.primaryText;
    final subFg = unitColor ?? palette.muted;
    final parts = _parts();
    final disableAnimations = MediaQuery.maybeDisableAnimationsOf(context) ?? false;

    final mainStyle = lkMonoText(
      size: size,
      weight: weight,
      height: 1.15,
      letterSpacing: size >= 24 ? -0.5 : 0,
      color: fg,
    );

    final subStyle = lkMonoText(
      size: (size * 0.6).clamp(9.0, 24.0),
      weight: FontWeight.w500,
      height: 1.15,
      color: subFg,
    );

    Widget digitBlock = Text(
      parts.core,
      key: ValueKey<String>(parts.core),
      maxLines: maxLines,
      overflow: TextOverflow.ellipsis,
      textAlign: textAlign,
      style: mainStyle,
    );

    if (animateChange && !disableAnimations) {
      digitBlock = AnimatedSwitcher(
        duration: const Duration(milliseconds: 180),
        switchInCurve: Curves.easeOut,
        switchOutCurve: Curves.easeOut,
        transitionBuilder: (child, animation) =>
            FadeTransition(opacity: animation, child: child),
        child: digitBlock,
      );
    }

    if (parts.pre == null && parts.suf == null) {
      return digitBlock;
    }

    final needsSpaceBeforeSuffix = parts.suf != null && parts.suf != '%';

    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.baseline,
      textBaseline: TextBaseline.alphabetic,
      children: [
        if (parts.pre != null) ...[
          Text(parts.pre!, style: subStyle),
          const SizedBox(width: 2),
        ],
        Flexible(child: digitBlock),
        if (parts.suf != null) ...[
          if (needsSpaceBeforeSuffix) const SizedBox(width: 4),
          Text(parts.suf!, style: subStyle),
        ],
      ],
    );
  }
}
