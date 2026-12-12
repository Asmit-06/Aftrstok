import 'dart:math' as math;

import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:material_ui/material_ui.dart';

import '../core/tokens.dart';

const List<({String label, String value})> kTickerItems = [
  (label: 'VERIFIED SUPPLY', value: 'Whole bins only · no partial lots'),
  (label: 'CITRUS PEEL', value: '₹20 / kg'),
  (label: 'SPENT COFFEE GROUNDS', value: '₹12 / kg'),
  (label: 'USED COOKING OIL', value: '₹50 / kg'),
  (label: 'PURITY CHECK', value: 'Photo-verified before a bin enters the pool'),
  (label: 'TRACEABILITY', value: 'Tamper-evident ledger on every bin'),
  (label: 'MILK-RUN ROUTING', value: 'Pooled pickups across kitchens'),
  (label: 'KITCHEN PAYOUT', value: 'Credited at order completion'),
  (label: 'CO₂ DIVERTED', value: 'Estimated figures · not audited'),
  (label: 'DEMO SANDBOX', value: 'No login · seeded personas'),
];

class TickerBand extends StatefulWidget {
  const TickerBand({
    super.key,
    this.isDark,
    this.animateInWidgetTests = false,
  });

  final bool? isDark;

  /// Allows dedicated animation tests to run the repeating ticker while keeping
  /// standard `pumpAndSettle()` smoke tests from timing out on infinite frames.
  final bool animateInWidgetTests;

  @override
  State<TickerBand> createState() => _TickerBandState();
}

class _TickerBandState extends State<TickerBand>
    with SingleTickerProviderStateMixin {
  static const double _targetPixelsPerSecond = 42.0;
  static const double _labelValueGap = 8.0;
  static const double _separatorSideGap = 24.0;
  static const double _dotDiameter = 5.0;
  static const double _edgeFadeWidth = 48.0;

  late final AnimationController _controller;
  final GlobalKey _leadCycleKey = GlobalKey();
  bool _hovered = false;
  double _cycleWidth = 0;
  TextScaler? _lastScaler;
  int _lastFontEpoch = -1;

  bool get _isAutomatedTestBinding =>
      !kIsWeb &&
      !widget.animateInWidgetTests &&
      WidgetsBinding.instance.runtimeType
          .toString()
          .contains('TestWidgetsFlutterBinding');

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(seconds: 48),
    );
    lkFontLoadEpoch.addListener(_onFontsLoaded);
  }

  void _onFontsLoaded() {
    if (!mounted) return;
    setState(() {
      _cycleWidth = 0;
    });
  }

  @override
  void dispose() {
    lkFontLoadEpoch.removeListener(_onFontsLoaded);
    _controller.dispose();
    super.dispose();
  }

  TextStyle _labelStyle(LKColors palette) => lkUiText(
        size: 11,
        weight: FontWeight.w600,
        letterSpacing: 0.6,
        height: 1.2,
        color: palette.primaryText,
      );

  TextStyle _valueStyle(LKColors palette) => lkMonoText(
        size: 12,
        weight: FontWeight.w400,
        height: 1.2,
        color: palette.inkMuted,
      );

  void _applyCycleWidth(double width, {required bool disableAnimations}) {
    if (width <= 0 || (width - _cycleWidth).abs() < 0.5) return;
    _cycleWidth = width;
    final durationMs = ((width / _targetPixelsPerSecond) * 1000.0).round();
    if (durationMs > 0) {
      final wasRunning = _controller.isAnimating;
      final currentFraction = _controller.value;
      _controller.duration = Duration(milliseconds: durationMs);
      if (wasRunning && !disableAnimations && !_hovered && !_isAutomatedTestBinding) {
        _controller.value = currentFraction;
        _controller.repeat();
      }
    }
  }

  void _measureFallbackCycleIfNeeded(
    TextScaler scaler,
    LKColors palette, {
    required bool disableAnimations,
  }) {
    final epoch = lkFontLoadEpoch.value;
    if (_lastScaler == scaler && _lastFontEpoch == epoch && _cycleWidth > 0) {
      return;
    }
    _lastScaler = scaler;
    _lastFontEpoch = epoch;
    final lStyle = _labelStyle(palette);
    final vStyle = _valueStyle(palette);
    var total = 0.0;

    for (final item in kTickerItems) {
      final lp = TextPainter(
        text: TextSpan(text: item.label.toUpperCase(), style: lStyle),
        textDirection: TextDirection.ltr,
        textScaler: scaler,
        maxLines: 1,
      )..layout();
      final vp = TextPainter(
        text: TextSpan(text: item.value, style: vStyle),
        textDirection: TextDirection.ltr,
        textScaler: scaler,
        maxLines: 1,
      )..layout();

      total += lp.width +
          _labelValueGap +
          vp.width +
          _separatorSideGap +
          _dotDiameter +
          _separatorSideGap;
      lp.dispose();
      vp.dispose();
    }

    _applyCycleWidth(total, disableAnimations: disableAnimations);
  }

  void _scheduleRenderedCycleSync(bool disableAnimations) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      final renderObject = _leadCycleKey.currentContext?.findRenderObject();
      if (renderObject is RenderBox && renderObject.hasSize) {
        final renderedWidth = renderObject.size.width;
        if (renderedWidth > 0 && (renderedWidth - _cycleWidth).abs() >= 1.0) {
          setState(() {
            _applyCycleWidth(
              renderedWidth,
              disableAnimations: disableAnimations,
            );
          });
        }
      }
    });
  }

  void _syncPlayback({required bool disableAnimations}) {
    if (disableAnimations || _hovered || _isAutomatedTestBinding) {
      if (_controller.isAnimating) {
        _controller.stop();
      }
      return;
    }
    if (!_controller.isAnimating && _cycleWidth > 0) {
      _controller.repeat();
    }
  }

  void _handleHoverEnter() {
    _hovered = true;
    _controller.stop();
  }

  void _handleHoverExit(bool disableAnimations) {
    _hovered = false;
    if (!disableAnimations && !_isAutomatedTestBinding && _cycleWidth > 0) {
      _controller.repeat();
    }
  }

  Widget _buildSingleItem(
    int index,
    LKColors palette,
    TextStyle labelStyle,
    TextStyle valueStyle,
  ) {
    final item = kTickerItems[index];
    return Row(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Text(
          item.label.toUpperCase(),
          maxLines: 1,
          softWrap: false,
          style: labelStyle,
        ),
        const SizedBox(width: _labelValueGap),
        Text(
          item.value,
          maxLines: 1,
          softWrap: false,
          style: valueStyle,
        ),
        const SizedBox(width: _separatorSideGap),
        Container(
          width: _dotDiameter,
          height: _dotDiameter,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: palette.brand.withValues(alpha: 0.5),
          ),
        ),
        const SizedBox(width: _separatorSideGap),
      ],
    );
  }

  Widget _buildCycleRow(
    LKColors palette,
    TextStyle labelStyle,
    TextStyle valueStyle, {
    Key? key,
    int? maxItems,
  }) {
    final count = maxItems == null
        ? kTickerItems.length
        : math.min(maxItems, kTickerItems.length);
    return Row(
      key: key,
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        for (var i = 0; i < count; i++)
          _buildSingleItem(i, palette, labelStyle, valueStyle),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette =
        widget.isDark == null ? LKColors.active : LKColors.of(widget.isDark!);
    final media = MediaQuery.of(context);
    final disableAnimations = media.disableAnimations;
    final bandHeight = media.size.width >= 600 ? 40.0 : 34.0;
    final labelStyle = _labelStyle(palette);
    final valueStyle = _valueStyle(palette);

    _measureFallbackCycleIfNeeded(
      media.textScaler,
      palette,
      disableAnimations: disableAnimations,
    );
    _syncPlayback(disableAnimations: disableAnimations);
    if (!disableAnimations) {
      _scheduleRenderedCycleSync(disableAnimations);
    }

    return ExcludeSemantics(
      child: MouseRegion(
        onEnter: (_) => _handleHoverEnter(),
        onExit: (_) => _handleHoverExit(disableAnimations),
        child: Container(
          width: double.infinity,
          height: bandHeight,
          decoration: BoxDecoration(
            color: palette.surface2,
            border: Border(
              top: BorderSide(color: palette.hairline, width: 1),
              bottom: BorderSide(color: palette.hairline, width: 1),
            ),
          ),
          child: LayoutBuilder(
            builder: (context, constraints) {
              final width = constraints.maxWidth.isFinite &&
                      constraints.maxWidth > 0
                  ? constraints.maxWidth
                  : media.size.width;
              final fadeFraction =
                  width > 0 ? (_edgeFadeWidth / width).clamp(0.0, 0.25) : 0.05;

              Widget stripContent;
              if (disableAnimations) {
                stripContent = ClipRect(
                  child: OverflowBox(
                    alignment: Alignment.centerLeft,
                    minWidth: 0,
                    maxWidth: double.infinity,
                    child: Padding(
                      padding:
                          const EdgeInsets.symmetric(horizontal: LKSpace.s16),
                      child: _buildCycleRow(
                        palette,
                        labelStyle,
                        valueStyle,
                        maxItems: 3,
                      ),
                    ),
                  ),
                );
              } else {
                final targetCover =
                    math.max(width + _cycleWidth, 2 * _cycleWidth);
                final repeatCount = _cycleWidth > 0
                    ? math.max(3, (targetCover / _cycleWidth).ceil() + 1)
                    : 3;

                stripContent = RepaintBoundary(
                  child: ClipRect(
                    child: AnimatedBuilder(
                      animation: _controller,
                      builder: (context, child) => OverflowBox(
                        alignment: Alignment.centerLeft,
                        minWidth: 0,
                        maxWidth: double.infinity,
                        child: Transform.translate(
                          offset: Offset(-(_cycleWidth * _controller.value), 0),
                          child: child,
                        ),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.center,
                        children: [
                          for (var c = 0; c < repeatCount; c++)
                            _buildCycleRow(
                              palette,
                              labelStyle,
                              valueStyle,
                              key: c == 0 ? _leadCycleKey : null,
                            ),
                        ],
                      ),
                    ),
                  ),
                );
              }

              return ShaderMask(
                shaderCallback: (bounds) => LinearGradient(
                  begin: Alignment.centerLeft,
                  end: Alignment.centerRight,
                  colors: const [
                    Colors.transparent,
                    Colors.black,
                    Colors.black,
                    Colors.transparent,
                  ],
                  stops: [
                    0.0,
                    fadeFraction,
                    1.0 - fadeFraction,
                    1.0,
                  ],
                ).createShader(bounds),
                blendMode: BlendMode.dstIn,
                child: stripContent,
              );
            },
          ),
        ),
      ),
    );
  }
}
