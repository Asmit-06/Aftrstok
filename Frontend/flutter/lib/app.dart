import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/foundation.dart' show Uint8List, kIsWeb;
import 'package:flutter/services.dart'
    show Clipboard, ClipboardData, SystemMouseCursors;
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:qr_flutter/qr_flutter.dart';

import 'core/api_client.dart';
import 'core/app_state.dart';
import 'core/error_copy.dart';
import 'core/format.dart';
import 'core/tokens.dart';
import 'widgets/activity_feed.dart';
import 'widgets/error_notice.dart';
import 'widgets/route_schematic.dart';
import 'widgets/skeleton.dart';
import 'widgets/ticker_band.dart';

export 'widgets/error_notice.dart' show ErrorNotice;
export 'widgets/route_schematic.dart' show RouteSchematic;

final LoopKitchenState appState = LoopKitchenState();

CustomTransitionPage<void> _fadePage(GoRouterState state, Widget child) =>
    CustomTransitionPage<void>(
      key: state.pageKey,
      transitionDuration: const Duration(milliseconds: 160),
      reverseTransitionDuration: const Duration(milliseconds: 160),
      child: child,
      transitionsBuilder: (context, animation, secondaryAnimation, pageChild) {
        if (MediaQuery.maybeDisableAnimationsOf(context) ?? false) {
          return pageChild;
        }
        return FadeTransition(
          opacity: CurvedAnimation(parent: animation, curve: Curves.easeOut),
          child: pageChild,
        );
      },
    );

final GoRouter appRouter = GoRouter(
  refreshListenable: appState,
  redirect: (context, state) {
    final path = state.uri.path;
    if (!appState.configured &&
        !appState.initialRedirectHandled &&
        path == '/') {
      appState.initialRedirectHandled = true;
      return '/ops';
    }
    if (appState.connected && !appState.initialConnectRedirectHandled) {
      appState.initialConnectRedirectHandled = true;
      appState.initialRedirectHandled = true;
      if (path == '/ops') return '/';
    }
    return null;
  },
  routes: [
    ShellRoute(
      builder: (context, state, child) =>
          AppShell(location: state.uri.path, child: child),
      routes: [
        GoRoute(
          path: '/',
          pageBuilder: (_, state) => _fadePage(state, const OverviewPage()),
        ),
        GoRoute(
          path: '/kitchen',
          pageBuilder: (_, state) => _fadePage(state, const KitchenPage()),
        ),
        GoRoute(
          path: '/buyer',
          pageBuilder: (_, state) => _fadePage(state, const BuyerPage()),
        ),
        GoRoute(
          path: '/scan/:binId',
          pageBuilder: (_, state) => _fadePage(
            state,
            ScanPage(
              binId: state.pathParameters['binId']!,
              signature: state.uri.queryParameters['sig'] ?? '',
              apiHint: state.uri.queryParameters['api'] ?? '',
              kitchenHint: state.uri.queryParameters['kid'] ?? '',
            ),
          ),
        ),
        GoRoute(
          path: '/orders/:orderId',
          pageBuilder: (_, state) => _fadePage(
            state,
            OrderPage(orderId: state.pathParameters['orderId']!),
          ),
        ),
        GoRoute(
          path: '/impact',
          pageBuilder: (_, state) => _fadePage(state, const ImpactPage()),
        ),
        GoRoute(
          path: '/ops',
          pageBuilder: (_, state) => _fadePage(state, const OpsPage()),
        ),
      ],
    ),
  ],
);

// Thin top-level getters forwarding to LKColors so existing call sites stay compatible.
LKColors get _c {
  LKColors.activeDarkMode = appState.darkMode;
  return appState.darkMode ? LKColors.dark : LKColors.light;
}

Color get green => _c.brand;
Color get brand => _c.brand;
Color get brandHover => _c.brandHover;
Color get canvas => _c.canvas;
Color get surface1 => _c.surface1;
Color get surface2 => _c.surface2;
Color get surface3 => _c.surface3;
Color get surface4 => _c.surface4;
Color get hairline => _c.hairline;
Color get hairlineStrong => _c.hairlineStrong;
Color get ink => _c.surface1;
Color get primaryText => _c.primaryText;
Color get accentText => _c.accentText;
Color get accentSurface => _c.accentSurface;
Color get muted => _c.muted;
Color get inkMuted => _c.inkMuted;
Color get focusRing => _c.focus;

Duration _motion(BuildContext context, int ms) =>
    (MediaQuery.maybeDisableAnimationsOf(context) ?? false)
        ? Duration.zero
        : Duration(milliseconds: ms);

mixin _AppStateRebuild<T extends StatefulWidget> on State<T> {
  void _handleAppStateChanged() {
    if (mounted) setState(() {});
  }

  @override
  void initState() {
    super.initState();
    appState.addListener(_handleAppStateChanged);
  }

  @override
  void dispose() {
    appState.removeListener(_handleAppStateChanged);
    super.dispose();
  }
}

class LoopKitchenApp extends StatelessWidget {
  const LoopKitchenApp({super.key});

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: appState,
        builder: (context, _) {
          final c = _c;
          return MaterialApp.router(
            title: 'Aftrstok',
            debugShowCheckedModeBanner: false,
            routerConfig: appRouter,
            themeAnimationDuration: Duration.zero,
            theme: ThemeData(
              useMaterial3: true,
              brightness: c.isDark ? Brightness.dark : Brightness.light,
              scaffoldBackgroundColor: c.canvas,
              fontFamily: kUiFontFamily,
              fontFamilyFallback: kUiFontFallback,
              colorScheme: c.isDark
                  ? ColorScheme.dark(
                      primary: c.brand,
                      onPrimary: c.onBrand,
                      secondary: c.brand,
                      onSecondary: c.onBrand,
                      surface: c.surface1,
                      onSurface: c.primaryText,
                      error: c.error,
                      onError: c.canvas,
                    )
                  : ColorScheme.light(
                      primary: c.brand,
                      onPrimary: c.onBrand,
                      secondary: c.brand,
                      onSecondary: c.onBrand,
                      surface: c.surface1,
                      onSurface: c.primaryText,
                      error: c.error,
                      onError: c.onBrand,
                    ),
              textTheme: TextTheme(
                displayLarge: lkUiText(
                  size: 56,
                  weight: FontWeight.w600,
                  letterSpacing: -1.6,
                  height: 1.05,
                  color: c.primaryText,
                ),
                displayMedium: lkUiText(
                  size: 40,
                  weight: FontWeight.w600,
                  letterSpacing: -1.1,
                  height: 1.1,
                  color: c.primaryText,
                ),
                displaySmall: lkUiText(
                  size: 30,
                  weight: FontWeight.w600,
                  letterSpacing: -0.7,
                  height: 1.15,
                  color: c.primaryText,
                ),
                headlineMedium: lkUiText(
                  size: 24,
                  weight: FontWeight.w600,
                  letterSpacing: -0.5,
                  height: 1.2,
                  color: c.primaryText,
                ),
                titleLarge: lkUiText(
                  size: 19,
                  weight: FontWeight.w600,
                  letterSpacing: -0.3,
                  height: 1.3,
                  color: c.primaryText,
                ),
                titleMedium: lkUiText(
                  size: 16,
                  weight: FontWeight.w500,
                  letterSpacing: -0.1,
                  height: 1.4,
                  color: c.primaryText,
                ),
                bodyLarge: lkUiText(
                  size: 16,
                  weight: FontWeight.w400,
                  letterSpacing: 0,
                  height: 1.55,
                  color: c.inkMuted,
                ),
                bodyMedium: lkUiText(
                  size: 14,
                  weight: FontWeight.w400,
                  letterSpacing: 0,
                  height: 1.55,
                  color: c.inkMuted,
                ),
                bodySmall: lkUiText(
                  size: 13,
                  weight: FontWeight.w400,
                  letterSpacing: 0,
                  height: 1.5,
                  color: c.inkMuted,
                ),
                labelLarge: lkUiText(
                  size: 13,
                  weight: FontWeight.w600,
                  letterSpacing: 0,
                  height: 1.2,
                  color: c.primaryText,
                ),
                labelMedium: lkUiText(
                  size: 11,
                  weight: FontWeight.w600,
                  letterSpacing: 0.6,
                  height: 1.2,
                  color: c.muted,
                ),
                labelSmall: lkUiText(
                  size: 11,
                  weight: FontWeight.w500,
                  letterSpacing: 0.3,
                  height: 1.4,
                  color: c.muted,
                ),
              ),
              dividerColor: c.hairline,
              dividerTheme: DividerThemeData(
                color: c.hairline,
                thickness: 1,
                space: LKSpace.s24,
              ),
              listTileTheme: ListTileThemeData(
                visualDensity: VisualDensity.compact,
                iconColor: c.muted,
                textColor: c.primaryText,
                contentPadding:
                    const EdgeInsets.symmetric(horizontal: LKSpace.s12),
              ),
              dialogTheme: DialogThemeData(
                backgroundColor: c.surface1,
                elevation: 8,
                shadowColor: c.overlayShadow.color,
                surfaceTintColor: Colors.transparent,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(LKRadius.modal),
                  side: BorderSide(color: c.hairline),
                ),
              ),
              bottomSheetTheme: BottomSheetThemeData(
                backgroundColor: c.surface1,
                elevation: 8,
                shadowColor: c.overlayShadow.color,
                surfaceTintColor: Colors.transparent,
                shape: RoundedRectangleBorder(
                  borderRadius: const BorderRadius.vertical(
                    top: Radius.circular(LKRadius.modal),
                  ),
                  side: BorderSide(color: c.hairline),
                ),
              ),
              popupMenuTheme: PopupMenuThemeData(
                color: c.surface1,
                elevation: 8,
                shadowColor: c.overlayShadow.color,
                surfaceTintColor: Colors.transparent,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(LKRadius.card),
                  side: BorderSide(color: c.hairline),
                ),
              ),
              snackBarTheme: SnackBarThemeData(
                backgroundColor: c.surface1,
                elevation: 8,
                contentTextStyle: lkUiText(
                  size: 13,
                  weight: FontWeight.w500,
                  color: c.primaryText,
                ),
                behavior: SnackBarBehavior.floating,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(LKRadius.card),
                  side: BorderSide(color: c.hairlineStrong),
                ),
              ),
              tooltipTheme: TooltipThemeData(
                decoration: BoxDecoration(
                  color: c.surface1,
                  borderRadius: BorderRadius.circular(LKRadius.chip),
                  border: Border.all(color: c.hairlineStrong),
                  boxShadow: [c.overlayShadow],
                ),
                textStyle: lkUiText(
                  size: 11,
                  weight: FontWeight.w500,
                  color: c.primaryText,
                ),
              ),
              chipTheme: ChipThemeData(
                backgroundColor: c.surface2,
                selectedColor: c.accentSurface,
                disabledColor: c.surface2,
                side: BorderSide(color: c.hairline),
                padding: const EdgeInsets.symmetric(
                  horizontal: LKSpace.s8,
                  vertical: LKSpace.s4,
                ),
                labelStyle: lkMonoText(
                  size: 11,
                  weight: FontWeight.w500,
                  color: c.inkMuted,
                ),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(LKRadius.chip),
                ),
              ),
              visualDensity: VisualDensity.compact,
              appBarTheme: AppBarTheme(
                backgroundColor: c.canvas,
                foregroundColor: c.primaryText,
                elevation: 0,
                scrolledUnderElevation: 0,
                toolbarHeight: 56,
                surfaceTintColor: Colors.transparent,
                shape: Border(bottom: BorderSide(color: c.hairline, width: 1)),
                titleTextStyle: lkUiText(
                  size: 16,
                  weight: FontWeight.w600,
                  letterSpacing: -0.4,
                  color: c.primaryText,
                ),
              ),
              cardTheme: CardThemeData(
                color: c.surface1,
                elevation: 0,
                margin: EdgeInsets.zero,
                clipBehavior: Clip.antiAlias,
                surfaceTintColor: Colors.transparent,
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(LKRadius.card),
                  side: BorderSide(color: c.hairline),
                ),
              ),
              filledButtonTheme: FilledButtonThemeData(
                style: ButtonStyle(
                  minimumSize: const WidgetStatePropertyAll(Size(44, 38)),
                  maximumSize:
                      const WidgetStatePropertyAll(Size(double.infinity, 40)),
                  padding: const WidgetStatePropertyAll(
                    EdgeInsets.symmetric(
                      horizontal: LKSpace.s16,
                      vertical: LKSpace.s8,
                    ),
                  ),
                  elevation: const WidgetStatePropertyAll(0),
                  backgroundColor: WidgetStateProperty.resolveWith((states) {
                    if (states.contains(WidgetState.disabled)) {
                      return c.surface3;
                    }
                    if (states.contains(WidgetState.hovered) ||
                        states.contains(WidgetState.pressed)) {
                      return c.brandHover;
                    }
                    return c.brand;
                  }),
                  foregroundColor: WidgetStateProperty.resolveWith((states) {
                    if (states.contains(WidgetState.disabled)) {
                      return c.muted;
                    }
                    return c.onBrand;
                  }),
                  side: WidgetStateProperty.resolveWith((states) {
                    if (states.contains(WidgetState.focused)) {
                      return BorderSide(color: c.focus, width: 2);
                    }
                    return BorderSide.none;
                  }),
                  shape: WidgetStatePropertyAll(
                    RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(LKRadius.chip),
                    ),
                  ),
                ),
              ),
              outlinedButtonTheme: OutlinedButtonThemeData(
                style: ButtonStyle(
                  minimumSize: const WidgetStatePropertyAll(Size(44, 38)),
                  padding: const WidgetStatePropertyAll(
                    EdgeInsets.symmetric(
                      horizontal: LKSpace.s16,
                      vertical: LKSpace.s8,
                    ),
                  ),
                  backgroundColor: WidgetStateProperty.resolveWith((states) {
                    if (states.contains(WidgetState.hovered)) {
                      return c.surface2;
                    }
                    if (states.contains(WidgetState.pressed)) {
                      return c.surface3;
                    }
                    return c.surface1;
                  }),
                  foregroundColor: WidgetStateProperty.resolveWith((states) {
                    if (states.contains(WidgetState.disabled)) {
                      return c.muted;
                    }
                    return c.primaryText;
                  }),
                  side: WidgetStateProperty.resolveWith((states) {
                    if (states.contains(WidgetState.focused)) {
                      return BorderSide(color: c.focus, width: 2);
                    }
                    return BorderSide(color: c.hairlineStrong);
                  }),
                  shape: WidgetStatePropertyAll(
                    RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(LKRadius.chip),
                    ),
                  ),
                ),
              ),
              navigationBarTheme: NavigationBarThemeData(
                height: 64,
                backgroundColor: c.surface1,
                indicatorColor: c.accentSurface,
                labelTextStyle: WidgetStatePropertyAll(
                  lkUiText(
                    size: 11,
                    weight: FontWeight.w500,
                    color: c.muted,
                  ),
                ),
                elevation: 0,
                surfaceTintColor: Colors.transparent,
              ),
              inputDecorationTheme: InputDecorationTheme(
                isDense: true,
                filled: true,
                fillColor: c.surface2,
                labelStyle: lkUiText(size: 13, color: c.muted),
                hintStyle: lkMonoText(size: 13, color: c.muted),
                helperStyle: lkUiText(size: 11, color: c.muted),
                suffixStyle: lkMonoText(size: 13, color: c.muted),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(LKRadius.chip),
                  borderSide: BorderSide(color: c.hairline),
                ),
                enabledBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(LKRadius.chip),
                  borderSide: BorderSide(color: c.hairline),
                ),
                focusedBorder: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(LKRadius.chip),
                  borderSide: BorderSide(color: c.focus, width: 2),
                ),
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: LKSpace.s12,
                  vertical: LKSpace.s12,
                ),
              ),
            ),
          );
        },
      );
}

class _PressScale extends StatefulWidget {
  const _PressScale({required this.child});
  final Widget child;

  @override
  State<_PressScale> createState() => _PressScaleState();
}

class _PressScaleState extends State<_PressScale> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) => Listener(
        onPointerDown: (_) => setState(() => _pressed = true),
        onPointerUp: (_) => setState(() => _pressed = false),
        onPointerCancel: (_) => setState(() => _pressed = false),
        child: AnimatedScale(
          scale: _pressed ? 0.98 : 1.0,
          duration: _motion(context, 90),
          curve: Curves.easeOut,
          child: widget.child,
        ),
      );
}

class _FocusRing extends StatefulWidget {
  const _FocusRing({required this.child});

  final Widget child;

  @override
  State<_FocusRing> createState() => _FocusRingState();
}

class _FocusRingState extends State<_FocusRing> {
  bool _focused = false;

  @override
  Widget build(BuildContext context) => Focus(
        canRequestFocus: false,
        onFocusChange: (hasFocus) => setState(() => _focused = hasFocus),
        child: Container(
          padding: const EdgeInsets.all(2),
          decoration: _focused
              ? BoxDecoration(
                  borderRadius: BorderRadius.circular(LKRadius.chip + 2),
                  border: Border.all(color: focusRing, width: 2),
                )
              : null,
          child: widget.child,
        ),
      );
}

class AppShell extends StatelessWidget {
  const AppShell({super.key, required this.location, required this.child});

  final String location;
  final Widget child;

  static const routes = [
    '/',
    '/kitchen',
    '/buyer',
    '/scan/demo',
    '/orders/demo',
    '/impact',
    '/ops',
  ];

  static const labels = [
    'Overview',
    'Kitchen supply',
    'Buyer marketplace',
    'Scan & driver',
    'Orders & routes',
    'Wallet & impact',
    'Demo operations',
  ];

  static const icons = [
    Icons.grid_view_rounded,
    Icons.inventory_2_outlined,
    Icons.shopping_bag_outlined,
    Icons.qr_code_scanner,
    Icons.local_shipping_outlined,
    Icons.query_stats,
    Icons.settings_outlined,
  ];

  int get selected {
    if (location.startsWith('/kitchen')) return 1;
    if (location.startsWith('/buyer')) return 2;
    if (location.startsWith('/scan')) return 3;
    if (location.startsWith('/orders')) return 4;
    if (location.startsWith('/impact')) return 5;
    if (location.startsWith('/ops')) return 6;
    return 0;
  }

  String _routeForIndex(int index) {
    if (index == 4 && appState.activeOrderId != null) {
      return '/orders/${appState.activeOrderId}';
    }
    return routes[index];
  }

  String get title => labels[selected].toUpperCase();

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: appState,
        builder: (context, _) => _buildShell(context),
      );

  Widget _buildRailSectionHeader(String text) => Padding(
        padding: const EdgeInsets.fromLTRB(
          LKSpace.s16,
          0,
          LKSpace.s16,
          LKSpace.s8,
        ),
        child: Text(
          text,
          style: lkUiText(
            size: 11,
            weight: FontWeight.w600,
            letterSpacing: 0.6,
            height: 1.2,
            color: muted,
          ),
        ),
      );

  Widget _buildGroupedNavList(
    BuildContext context, {
    required int start,
    required int end,
    required VoidCallback? afterTap,
  }) =>
      Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (var i = start; i < end; i++)
            _RailDestinationTile(
              icon: icons[i],
              label: labels[i],
              selected: selected == i,
              trailingTag: i == 4 && appState.activeOrderId != null ? 'ACTIVE' : null,
              onTap: () {
                afterTap?.call();
                context.go(_routeForIndex(i));
              },
            ),
        ],
      );

  void _openMoreSheet(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.symmetric(
            horizontal: LKSpace.s16,
            vertical: LKSpace.s16,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _buildRailSectionHeader('1 · KITCHEN & QR'),
              _RailDestinationTile(
                icon: icons[3],
                label: labels[3],
                selected: selected == 3,
                onTap: () {
                  Navigator.pop(sheetContext);
                  context.go(_routeForIndex(3));
                },
              ),
              const SizedBox(height: LKSpace.s12),
              _buildRailSectionHeader('2 · BUYER & ROUTES'),
              _RailDestinationTile(
                icon: icons[4],
                label: labels[4],
                selected: selected == 4,
                trailingTag: appState.activeOrderId != null ? 'ACTIVE' : null,
                onTap: () {
                  Navigator.pop(sheetContext);
                  context.go(_routeForIndex(4));
                },
              ),
              const SizedBox(height: LKSpace.s12),
              _buildRailSectionHeader('3 · PROOF & SETUP'),
              for (var i = 5; i < labels.length; i++)
                _RailDestinationTile(
                  icon: icons[i],
                  label: labels[i],
                  selected: selected == i,
                  onTap: () {
                    Navigator.pop(sheetContext);
                    context.go(_routeForIndex(i));
                  },
                ),
              if (appState.recentOrders.isNotEmpty) ...[
                const SizedBox(height: LKSpace.s12),
                Divider(height: 1, thickness: 1, color: hairline),
                const SizedBox(height: LKSpace.s12),
                _buildRailSectionHeader('RECENT ORDERS · THIS SESSION'),
                for (final recent in appState.recentOrders.take(3))
                  _RailDestinationTile(
                    icon: Icons.receipt_long_outlined,
                    label:
                        'Order ${shortId(recent.id)} · ${categoryName(recent.category)}',
                    selected: location == '/orders/${recent.id}',
                    onTap: () {
                      Navigator.pop(sheetContext);
                      context.go('/orders/${recent.id}');
                    },
                  ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildWarmingStrip() {
    if (appState.health['status'] != 'warming_up') {
      return const SizedBox.shrink();
    }
    final c = _c;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(
        horizontal: LKSpace.s16,
        vertical: LKSpace.s8,
      ),
      decoration: BoxDecoration(
        color: c.pendingTint,
        border: Border(
          bottom: BorderSide(color: c.pending.withValues(alpha: 0.35)),
        ),
      ),
      child: Row(
        children: [
          Icon(Icons.hourglass_top_rounded, size: 15, color: c.pending),
          const SizedBox(width: LKSpace.s8),
          Expanded(
            child: Text(
              'Server is waking up. Retrying automatically.',
              style: lkUiText(
                size: 13,
                weight: FontWeight.w500,
                color: c.pending,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildShell(BuildContext context) {
    final compactScan = location.startsWith('/scan');
    final wide = MediaQuery.sizeOf(context).width >= 900;

    if (compactScan) {
      return Scaffold(
        backgroundColor: canvas,
        appBar: AppBar(
          automaticallyImplyLeading: false,
          title: Row(
            children: [
              TextButton.icon(
                onPressed: () => context.go('/kitchen'),
                icon: Icon(Icons.arrow_back, size: 16, color: primaryText),
                label: Text(
                  'Back to kitchen',
                  style: lkUiText(
                    size: 13,
                    weight: FontWeight.w600,
                    color: primaryText,
                  ),
                ),
              ),
              const SizedBox(width: LKSpace.s8),
              if (wide) const Brand(),
            ],
          ),
          actions: [
            ActivityBellButton(state: appState),
            const ThemeToggleButton(),
            if (appState.connected) const ConnectionPill(),
            const SizedBox(width: LKSpace.s16),
          ],
        ),
        body: SafeArea(
          child: Column(
            children: [
              _buildWarmingStrip(),
              Expanded(child: child),
            ],
          ),
        ),
      );
    }

    return Scaffold(
      backgroundColor: canvas,
      appBar: AppBar(
        automaticallyImplyLeading: false,
        title: Row(
          children: [
            if (!wide)
              Builder(
                builder: (context) => IconButton(
                  onPressed: () => Scaffold.of(context).openDrawer(),
                  icon: Icon(Icons.menu, color: inkMuted),
                ),
              ),
            if (!wide)
              const Flexible(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Brand(),
                ),
              ),
            if (wide)
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: lkUiText(
                    size: 11,
                    weight: FontWeight.w600,
                    letterSpacing: 0.6,
                    height: 1.2,
                    color: muted,
                  ),
                ),
              ),
          ],
        ),
        actions: [
          ActivityBellButton(state: appState),
          const ThemeToggleButton(),
          PersonaMenu(selected: selected),
          const SizedBox(width: LKSpace.s8),
          const ConnectionPill(),
          const SizedBox(width: LKSpace.s16),
        ],
      ),
      drawer: wide
          ? null
          : Drawer(
              backgroundColor: surface1,
              child: SafeArea(
                child: ListView(
                  padding: const EdgeInsets.symmetric(vertical: LKSpace.s16),
                  children: [
                    const Padding(
                      padding: EdgeInsets.fromLTRB(
                        LKSpace.s16,
                        LKSpace.s8,
                        LKSpace.s16,
                        LKSpace.s24,
                      ),
                      child: Brand(),
                    ),
                    _buildRailSectionHeader('START HERE'),
                    _buildGroupedNavList(
                      context,
                      start: 0,
                      end: 1,
                      afterTap: () => Navigator.pop(context),
                    ),
                    const SizedBox(height: LKSpace.s16),
                    _buildRailSectionHeader('1 · KITCHEN & QR'),
                    _RailDestinationTile(
                      icon: icons[1],
                      label: labels[1],
                      selected: selected == 1,
                      onTap: () {
                        Navigator.pop(context);
                        context.go(_routeForIndex(1));
                      },
                    ),
                    _RailDestinationTile(
                      icon: icons[3],
                      label: labels[3],
                      selected: selected == 3,
                      onTap: () {
                        Navigator.pop(context);
                        context.go(_routeForIndex(3));
                      },
                    ),
                    const SizedBox(height: LKSpace.s16),
                    _buildRailSectionHeader('2 · BUYER & ROUTES'),
                    _RailDestinationTile(
                      icon: icons[2],
                      label: labels[2],
                      selected: selected == 2,
                      onTap: () {
                        Navigator.pop(context);
                        context.go(_routeForIndex(2));
                      },
                    ),
                    _RailDestinationTile(
                      icon: icons[4],
                      label: labels[4],
                      selected: selected == 4,
                      trailingTag: appState.activeOrderId != null ? 'ACTIVE' : null,
                      onTap: () {
                        Navigator.pop(context);
                        context.go(_routeForIndex(4));
                      },
                    ),
                    const SizedBox(height: LKSpace.s16),
                    _buildRailSectionHeader('3 · PROOF & SETUP'),
                    _buildGroupedNavList(
                      context,
                      start: 5,
                      end: labels.length,
                      afterTap: () => Navigator.pop(context),
                    ),
                  ],
                ),
              ),
            ),
      body: Column(
        children: [
          TickerBand(isDark: appState.darkMode),
          _buildWarmingStrip(),
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (wide)
                  Container(
                    width: 248,
                    decoration: BoxDecoration(
                      color: surface1,
                      border: Border(
                        right: BorderSide(color: hairline, width: 1),
                      ),
                    ),
                    child: SafeArea(
                      top: false,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          Padding(
                            padding: const EdgeInsets.fromLTRB(
                              LKSpace.s16,
                              LKSpace.s24,
                              LKSpace.s16,
                              LKSpace.s8,
                            ),
                            child: Brand(onDark: appState.darkMode),
                          ),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(
                              LKSpace.s16,
                              0,
                              LKSpace.s16,
                              LKSpace.s24,
                            ),
                            child: Text(
                              'CIRCULAR SUPPLY NETWORK',
                              style: lkUiText(
                                size: 11,
                                weight: FontWeight.w600,
                                letterSpacing: 0.6,
                                height: 1.2,
                                color: muted,
                              ),
                            ),
                          ),
                          Expanded(
                            child: ListView(
                              padding: const EdgeInsets.symmetric(
                                horizontal: LKSpace.s8,
                              ),
                              children: [
                                _buildRailSectionHeader('START HERE'),
                                _RailDestinationTile(
                                  icon: icons[0],
                                  label: labels[0],
                                  selected: selected == 0,
                                  onTap: () => context.go(_routeForIndex(0)),
                                ),
                                const SizedBox(height: LKSpace.s16),
                                _buildRailSectionHeader('1 · KITCHEN & QR'),
                                _RailDestinationTile(
                                  icon: icons[1],
                                  label: labels[1],
                                  selected: selected == 1,
                                  onTap: () => context.go(_routeForIndex(1)),
                                ),
                                _RailDestinationTile(
                                  icon: icons[3],
                                  label: labels[3],
                                  selected: selected == 3,
                                  onTap: () => context.go(_routeForIndex(3)),
                                ),
                                const SizedBox(height: LKSpace.s16),
                                _buildRailSectionHeader('2 · BUYER & ROUTES'),
                                _RailDestinationTile(
                                  icon: icons[2],
                                  label: labels[2],
                                  selected: selected == 2,
                                  onTap: () => context.go(_routeForIndex(2)),
                                ),
                                _RailDestinationTile(
                                  icon: icons[4],
                                  label: labels[4],
                                  selected: selected == 4,
                                  trailingTag: appState.activeOrderId != null ? 'ACTIVE' : null,
                                  onTap: () => context.go(_routeForIndex(4)),
                                ),
                                const SizedBox(height: LKSpace.s16),
                                _buildRailSectionHeader('3 · PROOF & SETUP'),
                                _RailDestinationTile(
                                  icon: icons[5],
                                  label: labels[5],
                                  selected: selected == 5,
                                  onTap: () => context.go(_routeForIndex(5)),
                                ),
                                _RailDestinationTile(
                                  icon: icons[6],
                                  label: labels[6],
                                  selected: selected == 6,
                                  onTap: () => context.go(_routeForIndex(6)),
                                ),
                                if (appState.recentOrders.isNotEmpty) ...[
                                  const SizedBox(height: LKSpace.s24),
                                  _buildRailSectionHeader(
                                    'RECENT ORDERS · THIS SESSION',
                                  ),
                                  for (final recent
                                      in appState.recentOrders.take(4))
                                    _RailDestinationTile(
                                      icon: Icons.receipt_long_outlined,
                                      label:
                                          '${shortId(recent.id)} · ${categoryName(recent.category)}',
                                      selected:
                                          location == '/orders/${recent.id}',
                                      onTap: () =>
                                          context.go('/orders/${recent.id}'),
                                    ),
                                ],
                              ],
                            ),
                          ),
                          Container(
                            padding: const EdgeInsets.all(LKSpace.s16),
                            decoration: BoxDecoration(
                              border: Border(
                                top: BorderSide(color: hairline, width: 1),
                              ),
                            ),
                            child: Text(
                              'DEMO SANDBOX  ·  NO LOGIN',
                              style: lkUiText(
                                size: 11,
                                weight: FontWeight.w600,
                                letterSpacing: 0.6,
                                height: 1.2,
                                color: muted,
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                Expanded(child: child),
              ],
            ),
          ),
        ],
      ),
      bottomNavigationBar: wide
          ? null
          : Container(
              decoration: BoxDecoration(
                border: Border(top: BorderSide(color: hairline, width: 1)),
              ),
              child: NavigationBar(
                selectedIndex: selected < 3 ? selected : 3,
                onDestinationSelected: (i) {
                  if (i < 3) {
                    context.go(_routeForIndex(i));
                  } else {
                    _openMoreSheet(context);
                  }
                },
                destinations: [
                  NavigationDestination(
                    icon: Icon(icons[0], color: muted, size: 19),
                    selectedIcon: Icon(icons[0], color: brand, size: 19),
                    label: 'Overview',
                  ),
                  NavigationDestination(
                    icon: Icon(icons[1], color: muted, size: 19),
                    selectedIcon: Icon(icons[1], color: brand, size: 19),
                    label: 'Kitchen',
                  ),
                  NavigationDestination(
                    icon: Icon(icons[2], color: muted, size: 19),
                    selectedIcon: Icon(icons[2], color: brand, size: 19),
                    label: 'Buyer',
                  ),
                  NavigationDestination(
                    icon: Icon(Icons.more_horiz, color: muted, size: 19),
                    selectedIcon:
                        Icon(Icons.more_horiz, color: brand, size: 19),
                    label: 'More',
                  ),
                ],
              ),
            ),
    );
  }
}

class _RailDestinationTile extends StatefulWidget {
  const _RailDestinationTile({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
    this.trailingTag,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final String? trailingTag;

  @override
  State<_RailDestinationTile> createState() => _RailDestinationTileState();
}

class _RailDestinationTileState extends State<_RailDestinationTile> {
  bool _hovered = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) {
    final bg = widget.selected
        ? accentSurface
        : (_hovered ? surface2 : Colors.transparent);
    final iconColor = widget.selected ? brand : muted;
    final labelColor = widget.selected ? accentText : inkMuted;

    return Padding(
      padding: const EdgeInsets.only(bottom: LKSpace.s4),
      child: FocusableActionDetector(
        mouseCursor: SystemMouseCursors.click,
        onShowHoverHighlight: (v) => setState(() => _hovered = v),
        onShowFocusHighlight: (v) => setState(() => _focused = v),
        actions: <Type, Action<Intent>>{
          ActivateIntent: CallbackAction<ActivateIntent>(
            onInvoke: (_) {
              widget.onTap();
              return null;
            },
          ),
        },
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: widget.onTap,
          child: Container(
            padding: const EdgeInsets.all(2),
            decoration: _focused
                ? BoxDecoration(
                    borderRadius: BorderRadius.circular(LKRadius.pill),
                    border: Border.all(color: focusRing, width: 2),
                  )
                : null,
            child: AnimatedContainer(
              duration: _motion(context, 120),
              curve: Curves.easeOut,
              height: 36,
              decoration: BoxDecoration(
                color: bg,
                borderRadius: BorderRadius.circular(LKRadius.pill),
              ),
              child: Row(
                children: [
                  Container(
                    width: 2,
                    height: 16,
                    margin: const EdgeInsets.only(left: LKSpace.s8),
                    decoration: BoxDecoration(
                      color: widget.selected ? brand : Colors.transparent,
                      borderRadius: BorderRadius.circular(LKRadius.pill),
                    ),
                  ),
                  const SizedBox(width: LKSpace.s8),
                  Icon(widget.icon, size: 18, color: iconColor),
                  const SizedBox(width: LKSpace.s12),
                  Expanded(
                    child: Text(
                      widget.label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: lkUiText(
                        size: 13,
                        weight:
                            widget.selected ? FontWeight.w600 : FontWeight.w400,
                        color: labelColor,
                      ),
                    ),
                  ),
                  const SizedBox(width: LKSpace.s8),
                  if (widget.trailingTag != null) ...[
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
                      decoration: BoxDecoration(
                        color: _c.verifiedTint,
                        borderRadius: BorderRadius.circular(LKRadius.pill),
                        border: Border.all(color: _c.verified.withValues(alpha: 0.4)),
                      ),
                      child: Text(
                        widget.trailingTag!,
                        style: lkMonoText(
                          size: 9,
                          weight: FontWeight.w700,
                          color: _c.verified,
                        ),
                      ),
                    ),
                    const SizedBox(width: LKSpace.s8),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class ThemeToggleButton extends StatelessWidget {
  const ThemeToggleButton({super.key});

  @override
  Widget build(BuildContext context) => _FocusRing(
        child: IconButton(
          tooltip: appState.darkMode
              ? 'Switch to light theme'
              : 'Switch to dark theme',
          onPressed: appState.toggleTheme,
          icon: AnimatedSwitcher(
            duration: _motion(context, 160),
            child: Icon(
              appState.darkMode
                  ? Icons.light_mode_outlined
                  : Icons.dark_mode_outlined,
              key: ValueKey(appState.darkMode),
              size: 18,
              color: inkMuted,
            ),
          ),
        ),
      );
}

class _AftrstokLogoPainter extends CustomPainter {
  const _AftrstokLogoPainter(this.color);

  final Color color;

  void _drawCircularArrow(
    Canvas canvas,
    Offset center,
    double radius,
    double strokeWidth,
    double startDeg,
    double sweepDeg,
  ) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = strokeWidth
      ..strokeCap = StrokeCap.round;
    canvas.drawArc(
      Rect.fromCircle(center: center, radius: radius),
      startDeg * math.pi / 180.0,
      sweepDeg * math.pi / 180.0,
      false,
      paint,
    );

    final endRad = (startDeg + sweepDeg) * math.pi / 180.0;
    final endPt = Offset(
      center.dx + radius * math.cos(endRad),
      center.dy + radius * math.sin(endRad),
    );
    final tangent = Offset(-math.sin(endRad), math.cos(endRad));
    final radial = Offset(math.cos(endRad), math.sin(endRad));

    final headLen = strokeWidth * 2.05;
    final halfW = strokeWidth * 1.25;
    final tip = endPt + tangent * (headLen * 0.62);
    final baseCenter = endPt - tangent * (headLen * 0.38);
    final wingOut = baseCenter + radial * halfW;
    final wingIn = baseCenter - radial * halfW;

    final head = Path()
      ..moveTo(tip.dx, tip.dy)
      ..lineTo(wingOut.dx, wingOut.dy)
      ..lineTo(wingIn.dx, wingIn.dy)
      ..close();
    canvas.drawPath(head, Paint()..color = color);
  }

  @override
  void paint(Canvas canvas, Size size) {
    final center = Offset(size.width / 2, size.height / 2);
    final radius = size.shortestSide * 0.36;
    final strokeWidth = size.shortestSide * 0.11;
    _drawCircularArrow(canvas, center, radius, strokeWidth, 192, 118);
    _drawCircularArrow(canvas, center, radius, strokeWidth, 12, 118);
  }

  @override
  bool shouldRepaint(covariant _AftrstokLogoPainter oldDelegate) =>
      oldDelegate.color != color;
}

class Brand extends StatelessWidget {
  const Brand({super.key, this.onDark = false});

  final bool onDark;

  @override
  Widget build(BuildContext context) {
    final textCol = onDark ? LKColors.dark.primaryText : primaryText;
    final markCol = onDark ? LKColors.dark.brand : brand;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          width: 32,
          height: 32,
          child: CustomPaint(
            painter: _AftrstokLogoPainter(markCol),
          ),
        ),
        const SizedBox(width: LKSpace.s8),
        Text(
          'Aftrstok',
          style: lkUiText(
            size: 17,
            weight: FontWeight.w700,
            letterSpacing: -0.45,
            color: textCol,
          ),
        ),
      ],
    );
  }
}

class ConnectionPill extends StatefulWidget {
  const ConnectionPill({super.key});

  @override
  State<ConnectionPill> createState() => _ConnectionPillState();
}

class _ConnectionPillState extends State<ConnectionPill>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse;
  bool _wasWarming = false;

  @override
  void initState() {
    super.initState();
    _pulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1400),
    );
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  void _triggerPulseIfNeeded(bool warming, bool disableAnimations) {
    if (warming && !_wasWarming && !disableAnimations) {
      _pulse.forward(from: 0.0);
    }
    _wasWarming = warming;
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: appState,
        builder: (context, _) {
          final c = _c;
          final warming = appState.health['status'] == 'warming_up';
          final ok = appState.connected && !warming;
          final retry = !ok && !warming && appState.configured;
          final disableAnimations =
              MediaQuery.maybeDisableAnimationsOf(context) ?? false;

          _triggerPulseIfNeeded(warming, disableAnimations);

          final Color fill;
          final Color edge;
          final Color dotColor;
          final Color labelColor;
          final String label;

          if (warming) {
            fill = c.pendingTint;
            edge = c.pending.withValues(alpha: 0.35);
            dotColor = c.pending;
            labelColor = c.pending;
            label = 'WAKING SERVER';
          } else if (ok) {
            fill = c.verifiedTint;
            edge = c.verified.withValues(alpha: 0.35);
            dotColor = c.verified;
            labelColor = c.verified;
            label = 'API CONNECTED';
          } else if (retry) {
            fill = c.errorTint;
            edge = c.error.withValues(alpha: 0.35);
            dotColor = c.error;
            labelColor = c.error;
            label = 'RETRY SERVER';
          } else {
            fill = c.surface2;
            edge = c.hairline;
            dotColor = c.muted;
            labelColor = c.inkMuted;
            label = 'PREVIEW ONLY';
          }

          return AnimatedContainer(
            duration: _motion(context, 220),
            curve: Curves.easeOut,
            padding: const EdgeInsets.symmetric(
              horizontal: LKSpace.s12,
              vertical: LKSpace.s4,
            ),
            decoration: BoxDecoration(
              color: fill,
              borderRadius: BorderRadius.circular(LKRadius.pill),
              border: Border.all(color: edge, width: 1),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                AnimatedBuilder(
                  animation: _pulse,
                  builder: (context, child) {
                    final wave = warming && _pulse.isAnimating
                        ? 0.45 +
                            0.55 *
                                (0.5 +
                                    0.5 *
                                        math.cos(_pulse.value * 2 * math.pi))
                        : 1.0;
                    return Opacity(
                      opacity: wave.clamp(0.35, 1.0),
                      child: child,
                    );
                  },
                  child: Container(
                    width: 6,
                    height: 6,
                    decoration: BoxDecoration(
                      shape: BoxShape.circle,
                      color: dotColor,
                    ),
                  ),
                ),
                const SizedBox(width: LKSpace.s8),
                Text(
                  label,
                  style: lkMonoText(
                    size: 10,
                    weight: FontWeight.w600,
                    letterSpacing: 0.3,
                    color: labelColor,
                  ),
                ),
              ],
            ),
          );
        },
      );
}

class PersonaMenu extends StatelessWidget {
  const PersonaMenu({super.key, required this.selected});

  final int selected;

  void _openJumpSheet(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(LKSpace.s16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(
                  LKSpace.s12,
                  LKSpace.s4,
                  LKSpace.s12,
                  LKSpace.s12,
                ),
                child: Text(
                  'Jump to a demo workspace',
                  style: lkUiText(
                    size: 15,
                    weight: FontWeight.w600,
                    color: primaryText,
                  ),
                ),
              ),
              for (final item in const [
                ('/', 'Overview', Icons.grid_view_rounded),
                ('/kitchen', 'Kitchen supply', Icons.inventory_2_outlined),
                ('/buyer', 'Buyer marketplace', Icons.shopping_bag_outlined),
                ('/scan/demo', 'Scan & driver', Icons.qr_code_scanner),
                ('/impact', 'Wallet & impact', Icons.query_stats),
                ('/ops', 'Demo operations', Icons.settings_outlined),
              ])
                ListTile(
                  leading: Icon(item.$3, size: 18, color: muted),
                  title: Text(
                    item.$2,
                    style: lkUiText(
                      size: 14,
                      weight: FontWeight.w500,
                      color: primaryText,
                    ),
                  ),
                  onTap: () {
                    Navigator.pop(sheetContext);
                    context.go(item.$1);
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final currentLabel =
        (selected >= 0 && selected < AppShell.labels.length)
            ? AppShell.labels[selected]
            : 'Overview';
    final icon = (selected >= 0 && selected < AppShell.icons.length)
        ? AppShell.icons[selected]
        : Icons.grid_view_rounded;

    final showLabel = MediaQuery.sizeOf(context).width >= 640;

    return _FocusRing(
      child: InkWell(
        borderRadius: BorderRadius.circular(LKRadius.chip),
        onTap: () => _openJumpSheet(context),
        child: Padding(
          padding: const EdgeInsets.symmetric(
            horizontal: LKSpace.s8,
            vertical: LKSpace.s4,
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 24,
                height: 24,
                decoration: BoxDecoration(
                  color: surface2,
                  borderRadius: BorderRadius.circular(LKRadius.chip),
                  border: Border.all(color: hairline, width: 1),
                ),
                child: Icon(icon, size: 14, color: muted),
              ),
              if (showLabel) ...[
                const SizedBox(width: LKSpace.s8),
                Text(
                  currentLabel,
                  style: lkUiText(
                    size: 13,
                    weight: FontWeight.w500,
                    color: primaryText,
                  ),
                ),
              ],
              const SizedBox(width: LKSpace.s4),
              Icon(Icons.expand_more, size: 16, color: muted),
            ],
          ),
        ),
      ),
    );
  }
}

class PageFrame extends StatelessWidget {
  const PageFrame({
    super.key,
    required this.eyebrow,
    required this.title,
    required this.subtitle,
    required this.child,
    this.headerAction,
    this.showStepBanner = true,
  });

  final String eyebrow, title, subtitle;
  final Widget child;
  final Widget? headerAction;
  final bool showStepBanner;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: appState,
        builder: (context, _) => LayoutBuilder(
          builder: (context, box) {
            final horizontalGutter = box.maxWidth < 600
                ? LKSpace.s16
                : (box.maxWidth <= 1024 ? LKSpace.s24 : 40.0);
            final verticalGutter =
                box.maxWidth < 600 ? LKSpace.s16 : LKSpace.s32;

            return SingleChildScrollView(
              padding: EdgeInsets.symmetric(
                horizontal: horizontalGutter,
                vertical: verticalGutter,
              ),
              child: Align(
                alignment: Alignment.topLeft,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 1280),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: LKSpace.s16,
                        runSpacing: LKSpace.s12,
                        alignment: WrapAlignment.spaceBetween,
                        crossAxisAlignment: WrapCrossAlignment.end,
                        children: [
                          ConstrainedBox(
                            constraints: BoxConstraints(
                              maxWidth: box.maxWidth >= 720 ? 780 : box.maxWidth,
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  eyebrow.toUpperCase(),
                                  style: lkUiText(
                                    size: 11,
                                    weight: FontWeight.w600,
                                    letterSpacing: 0.6,
                                    height: 1.2,
                                    color: muted,
                                  ),
                                ),
                                const SizedBox(height: LKSpace.s8),
                                Text(
                                  title,
                                  style: lkUiText(
                                    size: 30,
                                    weight: FontWeight.w600,
                                    letterSpacing: -0.7,
                                    height: 1.15,
                                    color: primaryText,
                                  ),
                                ),
                                const SizedBox(height: LKSpace.s8),
                                Text(
                                  subtitle,
                                  style: lkUiText(
                                    size: 13,
                                    weight: FontWeight.w400,
                                    height: 1.5,
                                    color: muted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (headerAction != null) headerAction!,
                        ],
                      ),
                      if (showStepBanner && appState.showGuideStrip && appState.connected) ...[
                        const SizedBox(height: LKSpace.s16),
                        const _NextStepStrip(),
                      ],
                      const SizedBox(height: LKSpace.s24),
                      child,
                    ],
                  ),
                ),
              ),
            );
          },
        ),
      );
}

class _NextStepStrip extends StatelessWidget {
  const _NextStepStrip();

  @override
  Widget build(BuildContext context) {
    final step = appState.activeLoopStep;
    final currentPath = GoRouterState.of(context).uri.path;
    final onTarget = (step.route == '/ops' && currentPath.startsWith('/ops')) ||
        (step.route == '/kitchen' && currentPath.startsWith('/kitchen')) ||
        (step.route == '/buyer' && currentPath.startsWith('/buyer')) ||
        (step.route == '/impact' && currentPath.startsWith('/impact')) ||
        (step.route.startsWith('/scan') && currentPath.startsWith('/scan')) ||
        (step.route.startsWith('/orders') && currentPath.startsWith('/orders'));

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: LKSpace.s16, vertical: LKSpace.s12),
      decoration: BoxDecoration(
        color: accentSurface,
        borderRadius: BorderRadius.circular(LKRadius.card),
        border: Border.all(color: brand.withValues(alpha: 0.35), width: 1),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
            decoration: BoxDecoration(
              color: brand,
              borderRadius: BorderRadius.circular(LKRadius.pill),
            ),
            child: Text(
              step.completed && step.step == 5 ? 'LOOP COMPLETE' : 'STEP ${step.step} · ${step.role.toUpperCase()}',
              style: lkMonoText(size: 10, weight: FontWeight.w700, color: _c.onBrand),
            ),
          ),
          const SizedBox(width: LKSpace.s12),
          Expanded(
            child: Text(
              '${step.title}: ${step.instruction}',
              maxLines: 2,
              overflow: TextOverflow.ellipsis,
              style: lkUiText(size: 13, weight: FontWeight.w500, color: primaryText),
            ),
          ),
          if (!onTarget) ...[
            const SizedBox(width: LKSpace.s12),
            FilledButton.tonalIcon(
              onPressed: () => context.go(step.route),
              icon: const Icon(Icons.arrow_forward, size: 15),
              label: Text(step.ctaLabel),
            ),
          ],
          const SizedBox(width: LKSpace.s4),
          IconButton(
            tooltip: 'Hide step bar (can reopen from Overview)',
            visualDensity: VisualDensity.compact,
            onPressed: () => appState.toggleGuideStrip(false),
            icon: Icon(Icons.close, size: 16, color: inkMuted),
          ),
        ],
      ),
    );
  }
}

class HonestyBanner extends StatelessWidget {
  const HonestyBanner({super.key});

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: appState,
        builder: (context, _) => Container(
          width: double.infinity,
          padding: const EdgeInsets.symmetric(
            horizontal: LKSpace.s16,
            vertical: LKSpace.s8,
          ),
          decoration: BoxDecoration(
            border: Border(left: BorderSide(color: muted, width: 3)),
          ),
          child: Text(
            appState.connected
                ? 'Connected. REST is authoritative; realtime events trigger refetch. POS, payments, driver movement and delivery are demo simulations; CO₂ is estimated.'
                : 'Preview only. Connect the backend in Demo Operations; the client does not fabricate AI verdicts, supply changes, orders, payouts, or reset results.',
            style: lkUiText(
              size: 13,
              height: 1.5,
              color: inkMuted,
            ),
          ),
        ),
      );
}

class Panel extends StatelessWidget {
  const Panel({
    super.key,
    required this.title,
    this.subtitle,
    required this.child,
    this.trailing,
  });

  final String title;
  final String? subtitle;
  final Widget child;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: appState,
        builder: (context, _) => Container(
          width: double.infinity,
          padding: const EdgeInsets.all(LKSpace.s24),
          decoration: BoxDecoration(
            color: surface1,
            borderRadius: BorderRadius.circular(LKRadius.card),
            border: Border.all(color: hairline, width: 1),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          style: lkUiText(
                            size: 16,
                            weight: FontWeight.w600,
                            letterSpacing: -0.1,
                            height: 1.4,
                            color: primaryText,
                          ),
                        ),
                        if (subtitle != null)
                          Padding(
                            padding: const EdgeInsets.only(top: LKSpace.s4),
                            child: Text(
                              subtitle!,
                              style: lkUiText(
                                size: 13,
                                height: 1.5,
                                color: muted,
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  if (trailing != null) ...[
                    const SizedBox(width: LKSpace.s12),
                    trailing!,
                  ],
                ],
              ),
              const SizedBox(height: LKSpace.s16),
              child,
            ],
          ),
        ),
      );
}

class MetricCard extends StatefulWidget {
  const MetricCard(
    this.label,
    this.value,
    this.caption, {
    super.key,
    this.icon = Icons.eco_outlined,
  });

  final String label, value, caption;
  final IconData icon;

  @override
  State<MetricCard> createState() => _MetricCardState();
}

class _MetricCardState extends State<MetricCard> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: appState,
        builder: (context, _) => MouseRegion(
          onEnter: (_) => setState(() => _hovered = true),
          onExit: (_) => setState(() => _hovered = false),
          child: AnimatedContainer(
            duration: _motion(context, 120),
            curve: Curves.easeOut,
            padding: const EdgeInsets.all(LKSpace.s16),
            decoration: BoxDecoration(
              color: _hovered ? surface2 : surface1,
              borderRadius: BorderRadius.circular(LKRadius.card),
              border: Border.all(
                color: _hovered ? hairlineStrong : hairline,
                width: 1,
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Icon(widget.icon, color: muted, size: 16),
                    const SizedBox(width: LKSpace.s8),
                    Expanded(
                      child: Text(
                        widget.label.toUpperCase(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: lkUiText(
                          size: 11,
                          weight: FontWeight.w600,
                          letterSpacing: 0.6,
                          height: 1.2,
                          color: muted,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: LKSpace.s12),
                NumText(
                  widget.value,
                  size: 24,
                  weight: FontWeight.w600,
                  color: primaryText,
                  animateChange: true,
                ),
                const SizedBox(height: LKSpace.s4),
                Text(
                  widget.caption,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: lkUiText(
                    size: 11,
                    weight: FontWeight.w500,
                    letterSpacing: 0.3,
                    height: 1.4,
                    color: muted,
                  ),
                ),
              ],
            ),
          ),
        ),
      );
}

class _MetricStrip extends StatelessWidget {
  const _MetricStrip({required this.items});

  final List<({String label, String value, String caption, IconData icon})>
      items;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: appState,
        builder: (context, _) => LayoutBuilder(
          builder: (context, box) {
            final wide = box.maxWidth >= 760;
            if (!wide) {
              final rows = <Widget>[];
              for (var i = 0; i < items.length; i += 2) {
                if (i > 0) {
                  rows.add(Divider(height: 1, thickness: 1, color: hairline));
                }
                final left = items[i];
                final right = i + 1 < items.length ? items[i + 1] : null;
                rows.add(
                  IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Expanded(child: _MetricStripCell(item: left)),
                        if (right != null) ...[
                          VerticalDivider(
                            width: 1,
                            thickness: 1,
                            color: hairline,
                          ),
                          Expanded(child: _MetricStripCell(item: right)),
                        ],
                      ],
                    ),
                  ),
                );
              }
              return Container(
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  color: surface1,
                  borderRadius: BorderRadius.circular(LKRadius.card),
                  border: Border.all(color: hairline, width: 1),
                ),
                child: Column(children: rows),
              );
            }

            return Container(
              clipBehavior: Clip.antiAlias,
              decoration: BoxDecoration(
                color: surface1,
                borderRadius: BorderRadius.circular(LKRadius.card),
                border: Border.all(color: hairline, width: 1),
              ),
              child: IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    for (var i = 0; i < items.length; i++) ...[
                      if (i > 0)
                        VerticalDivider(
                          width: 1,
                          thickness: 1,
                          color: hairline,
                        ),
                      Expanded(child: _MetricStripCell(item: items[i])),
                    ],
                  ],
                ),
              ),
            );
          },
        ),
      );
}

class _MetricStripCell extends StatefulWidget {
  const _MetricStripCell({required this.item});

  final ({String label, String value, String caption, IconData icon}) item;

  @override
  State<_MetricStripCell> createState() => _MetricStripCellState();
}

class _MetricStripCellState extends State<_MetricStripCell> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) => MouseRegion(
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: AnimatedContainer(
          duration: _motion(context, 120),
          curve: Curves.easeOut,
          color: _hovered ? surface2 : surface1,
          padding: const EdgeInsets.all(LKSpace.s16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  Icon(widget.item.icon, size: 16, color: muted),
                  const SizedBox(width: LKSpace.s8),
                  Expanded(
                    child: Text(
                      widget.item.label.toUpperCase(),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: lkUiText(
                        size: 11,
                        weight: FontWeight.w600,
                        letterSpacing: 0.6,
                        height: 1.2,
                        color: muted,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: LKSpace.s12),
              NumText(
                widget.item.value,
                size: 24,
                weight: FontWeight.w600,
                color: primaryText,
                animateChange: true,
              ),
              const SizedBox(height: LKSpace.s4),
              Text(
                widget.item.caption,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: lkUiText(
                  size: 13,
                  height: 1.5,
                  color: muted,
                ),
              ),
            ],
          ),
        ),
      );
}

class EmptyConnect extends StatelessWidget {
  const EmptyConnect({super.key, required this.label});

  final String label;

  bool _isOnOpsRoute(BuildContext context) {
    try {
      return GoRouterState.of(context).uri.path.startsWith('/ops');
    } catch (_) {
      return false;
    }
  }

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: appState,
        builder: (context, _) {
          final onOps = _isOnOpsRoute(context);
          return CustomPaint(
            painter: _DashedBorderPainter(
              color: hairlineStrong,
              radius: LKRadius.card,
            ),
            child: Container(
              width: double.infinity,
              padding: const EdgeInsets.all(LKSpace.s24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: surface2,
                      borderRadius: BorderRadius.circular(LKRadius.chip),
                      border: Border.all(color: hairline),
                    ),
                    child: Icon(
                      appState.connected
                          ? Icons.inbox_outlined
                          : Icons.sensors_off_outlined,
                      size: 18,
                      color: muted,
                    ),
                  ),
                  const SizedBox(height: LKSpace.s12),
                  Text(
                    appState.connected
                        ? label
                        : 'Connect a backend to load $label',
                    textAlign: TextAlign.center,
                    style: lkUiText(
                      size: 14,
                      height: 1.55,
                      color: inkMuted,
                    ),
                  ),
                  if (!onOps) ...[
                    const SizedBox(height: LKSpace.s16),
                    Wrap(
                      spacing: LKSpace.s8,
                      runSpacing: LKSpace.s8,
                      alignment: WrapAlignment.center,
                      children: [
                        if (!appState.connected)
                          _PressScale(
                            child: FilledButton.icon(
                              onPressed: appState.loading ? null : () => appState.connectQuickSandbox(),
                              icon: const Icon(Icons.bolt, size: 15),
                              label: Text(appState.loading ? 'Connecting…' : 'Quick-connect Sandbox'),
                            ),
                          ),
                        _PressScale(
                          child: OutlinedButton.icon(
                            onPressed: () => context.go('/ops'),
                            icon: const Icon(Icons.settings_outlined, size: 15),
                            label: const Text('Open Demo Operations'),
                          ),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          );
        },
      );
}

class _DashedBorderPainter extends CustomPainter {
  const _DashedBorderPainter({
    required this.color,
    required this.radius,
  });

  final Color color;
  final double radius;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 1.0
      ..style = PaintingStyle.stroke;

    final rrect = RRect.fromRectAndRadius(
      Offset.zero & size,
      Radius.circular(radius),
    ).deflate(0.5);

    final path = Path()..addRRect(rrect);
    const dashWidth = 5.0;
    const dashSpace = 4.0;
    for (final metric in path.computeMetrics()) {
      var distance = 0.0;
      while (distance < metric.length) {
        final end = math.min(distance + dashWidth, metric.length);
        canvas.drawPath(metric.extractPath(distance, end), paint);
        distance += dashWidth + dashSpace;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DashedBorderPainter oldDelegate) =>
      oldDelegate.color != color || oldDelegate.radius != radius;
}

class _StatePill extends StatelessWidget {
  const _StatePill({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final palette = _c.forState(text);
    return Container(
      padding: const EdgeInsets.symmetric(
        horizontal: LKSpace.s8,
        vertical: LKSpace.s4,
      ),
      decoration: BoxDecoration(
        color: palette.tint,
        borderRadius: BorderRadius.circular(LKRadius.pill),
        border: Border.all(
          color: palette.color.withValues(alpha: 0.30),
          width: 1,
        ),
      ),
      child: Text(
        text,
        style: lkMonoText(
          size: 11,
          weight: FontWeight.w600,
          color: palette.color,
        ),
      ),
    );
  }
}

class _CategoryDot extends StatelessWidget {
  const _CategoryDot({required this.category, this.size = 8});

  final String category;
  final double size;

  @override
  Widget build(BuildContext context) {
    final cat = LKColors.forCategory(category);
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: cat.color,
        borderRadius: BorderRadius.circular(2),
      ),
    );
  }
}

class _RecentOrdersCard extends StatelessWidget {
  const _RecentOrdersCard();

  @override
  Widget build(BuildContext context) {
    final orders = appState.recentOrders;
    return Panel(
      title: 'Recent orders',
      subtitle:
          'This session · stored in browser memory only and resets on reload',
      trailing: Container(
        padding: const EdgeInsets.symmetric(
          horizontal: LKSpace.s8,
          vertical: LKSpace.s4,
        ),
        decoration: BoxDecoration(
          color: surface2,
          borderRadius: BorderRadius.circular(LKRadius.chip),
          border: Border.all(color: hairline),
        ),
        child: Text(
          'This session',
          style: lkMonoText(size: 11, weight: FontWeight.w600, color: muted),
        ),
      ),
      child: orders.isEmpty
          ? Text(
              'No orders opened in this session yet.',
              style: lkUiText(size: 13, color: muted),
            )
          : Column(
              children: [
                for (var i = 0; i < orders.length; i++) ...[
                  if (i > 0) Divider(height: 1, thickness: 1, color: hairline),
                  Builder(
                    builder: (context) {
                      final item = orders[i];
                      return InkWell(
                        borderRadius: BorderRadius.circular(LKRadius.chip),
                        onTap: () => context.go('/orders/${item.id}'),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: LKSpace.s8,
                            vertical: LKSpace.s12,
                          ),
                          child: Row(
                            children: [
                              if (item.category != null) ...[
                                _CategoryDot(category: item.category!),
                                const SizedBox(width: LKSpace.s8),
                              ],
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      item.category != null
                                          ? categoryName(item.category)
                                          : 'Order ${shortId(item.id)}',
                                      style: lkUiText(
                                        size: 13,
                                        weight: FontWeight.w600,
                                        color: primaryText,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      item.id,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: lkMonoText(
                                        size: 11,
                                        color: muted,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              if (item.requiredKg != null) ...[
                                NumText(
                                  kg(item.requiredKg),
                                  size: 13,
                                  weight: FontWeight.w600,
                                  color: primaryText,
                                ),
                                const SizedBox(width: LKSpace.s12),
                              ],
                              if (item.status != null)
                                _StatePill(text: item.status!),
                              const SizedBox(width: LKSpace.s8),
                              Icon(
                                Icons.arrow_forward,
                                size: 15,
                                color: inkMuted,
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
                ],
              ],
            ),
    );
  }
}

class OverviewPage extends StatelessWidget {
  const OverviewPage({super.key});

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: appState,
        builder: (context, _) {
          final co2 = appState.wallet['co2_diverted_kg_estimated'] ??
              appState.report['co2_diverted_kg_estimated'];
          return PageFrame(
            eyebrow: 'Command center',
            title: 'Circular supply, verified.',
            subtitle:
                'Connect to your Aftrstok backend to load the live network.',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                if (appState.lastFailure != null || appState.error != null) ...[
                  ErrorNotice(
                    appState.lastFailure ?? appState.error!,
                    state: appState,
                    onRetry: () => appState.refreshAll(userInitiated: true),
                  ),
                  const SizedBox(height: LKSpace.s16),
                ],
                _MetricStrip(
                  items: [
                    (
                      label: 'Verified supply',
                      value: appState.connected ? kg(_sumPool()) : '—',
                      caption: 'Backend aggregate',
                      icon: Icons.scale_outlined,
                    ),
                    (
                      label: 'Verified bins',
                      value: appState.connected
                          ? '${appState.bins.where((b) => b['state'] == 'VERIFIED_PURE').length}'
                          : '—',
                      caption: 'Kitchen workspace',
                      icon: Icons.inventory_2_outlined,
                    ),
                    (
                      label: 'Kitchen earnings',
                      value: appState.connected
                          ? money(appState.wallet['balance_inr'])
                          : '—',
                      caption: 'Derived wallet balance',
                      icon: Icons.account_balance_wallet_outlined,
                    ),
                    (
                      label: 'CO₂ impact',
                      value:
                          appState.connected && co2 != null ? kg(co2) : '—',
                      caption: 'Estimated only',
                      icon: Icons.query_stats,
                    ),
                  ],
                ),
                const SizedBox(height: LKSpace.s16),
                const HonestyBanner(),
                const SizedBox(height: LKSpace.s16),
                const _HowLoopKitchenWorksCard(),
                const SizedBox(height: LKSpace.s24),
                LayoutBuilder(
                  builder: (context, c) {
                    final horizontal = c.maxWidth > 760;
                    return Flex(
                      direction: horizontal ? Axis.horizontal : Axis.vertical,
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _expandedOrFull(
                          wide: horizontal,
                          child: Panel(
                            title: 'Live verified supply',
                            subtitle: 'Backend aggregate · approved bins only',
                            child: appState.loading && !appState.poolLoaded
                                ? const SkeletonRows(rows: 3, rowHeight: 54)
                                : appState.connected
                                    ? Column(
                                        children: [
                                          for (var i = 0;
                                              i < appState.categories.length;
                                              i++) ...[
                                            if (i > 0)
                                              Divider(
                                                height: 1,
                                                thickness: 1,
                                                color: hairline,
                                              ),
                                            _OverviewCategoryRow(
                                              data: appState.categories[i],
                                            ),
                                          ],
                                        ],
                                      )
                                    : const EmptyConnect(
                                        label: 'current category totals',
                                      ),
                          ),
                        ),
                        const SizedBox(
                          width: LKSpace.s16,
                          height: LKSpace.s16,
                        ),
                        _expandedOrFull(
                          wide: horizontal,
                          child: Panel(
                            title: 'Choose a workspace',
                            subtitle: 'Seeded personas · no login',
                            child: Column(
                              children: [
                                _NavAction(
                                  'Kitchen Supply',
                                  'Sync simulated sales and inspect bins',
                                  Icons.inventory_2_outlined,
                                  () => context.go('/kitchen'),
                                ),
                                Divider(
                                  height: 1,
                                  thickness: 1,
                                  color: hairline,
                                ),
                                _NavAction(
                                  'Bulk Buyer',
                                  'Review live verified supply',
                                  Icons.shopping_bag_outlined,
                                  () => context.go('/buyer'),
                                ),
                                Divider(
                                  height: 1,
                                  thickness: 1,
                                  color: hairline,
                                ),
                                _NavAction(
                                  'Driver Scan',
                                  'Open a signed QR scan link',
                                  Icons.qr_code_scanner,
                                  () => context.go('/scan/demo'),
                                ),
                                Divider(
                                  height: 1,
                                  thickness: 1,
                                  color: hairline,
                                ),
                                _NavAction(
                                  'Demo Operations',
                                  'Health, connection and reset',
                                  Icons.settings_outlined,
                                  () => context.go('/ops'),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ],
                    );
                  },
                ),
              ],
            ),
          );
        },
      );
}

class _OverviewCategoryRow extends StatelessWidget {
  const _OverviewCategoryRow({required this.data});

  final Map<String, dynamic> data;

  @override
  Widget build(BuildContext context) {
    final rawCat = data['category']?.toString() ?? '';
    final catPalette = LKColors.forCategory(rawCat);
    final updated = data['updated_at'];
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: LKSpace.s12),
      child: Row(
        children: [
          Container(
            width: 28,
            height: 28,
            decoration: BoxDecoration(
              color: catPalette.tint,
              borderRadius: BorderRadius.circular(LKRadius.chip),
              border: Border.all(
                color: catPalette.color.withValues(alpha: 0.30),
                width: 1,
              ),
            ),
            child: Center(
              child: _CategoryDot(category: rawCat, size: 8),
            ),
          ),
          const SizedBox(width: LKSpace.s12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  categoryName(rawCat),
                  style: lkUiText(
                    size: 13,
                    weight: FontWeight.w500,
                    color: primaryText,
                  ),
                ),
                const SizedBox(height: LKSpace.s4),
                Text(
                  '${data['bin_count'] ?? 0} bins · ${data['kitchen_count'] ?? 0} kitchens${updated != null ? ' · updated ${relTime(updated)}' : ''}',
                  style: lkMonoText(
                    size: 11,
                    weight: FontWeight.w400,
                    color: muted,
                  ),
                ),
              ],
            ),
          ),
          NumText(
            kg(data['available_kg'] ?? 0),
            size: 14,
            weight: FontWeight.w600,
            color: primaryText,
          ),
        ],
      ),
    );
  }
}

Widget _expandedOrFull({required bool wide, required Widget child}) =>
    wide ? Expanded(child: child) : child;

class _NavAction extends StatefulWidget {
  const _NavAction(this.title, this.sub, this.icon, this.onTap);

  final String title, sub;
  final IconData icon;
  final VoidCallback onTap;

  @override
  State<_NavAction> createState() => _NavActionState();
}

class _NavActionState extends State<_NavAction> {
  bool _hovered = false;
  bool _focused = false;

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: appState,
        builder: (context, _) => FocusableActionDetector(
          mouseCursor: SystemMouseCursors.click,
          onShowHoverHighlight: (v) => setState(() => _hovered = v),
          onShowFocusHighlight: (v) => setState(() => _focused = v),
          actions: <Type, Action<Intent>>{
            ActivateIntent: CallbackAction<ActivateIntent>(
              onInvoke: (_) {
                widget.onTap();
                return null;
              },
            ),
          },
          child: GestureDetector(
            behavior: HitTestBehavior.opaque,
            onTap: widget.onTap,
            child: AnimatedContainer(
              duration: _motion(context, 120),
              curve: Curves.easeOut,
              padding: const EdgeInsets.symmetric(
                horizontal: LKSpace.s12,
                vertical: LKSpace.s12,
              ),
              decoration: BoxDecoration(
                color: _hovered ? surface2 : surface1,
                borderRadius: BorderRadius.circular(LKRadius.chip),
                border: _focused
                    ? Border.all(color: focusRing, width: 2)
                    : null,
              ),
              child: Row(
                children: [
                  Icon(widget.icon, size: 18, color: muted),
                  const SizedBox(width: LKSpace.s12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          widget.title,
                          style: lkUiText(
                            size: 13,
                            weight: FontWeight.w600,
                            color: primaryText,
                          ),
                        ),
                        const SizedBox(height: LKSpace.s4),
                        Text(
                          widget.sub,
                          style: lkUiText(
                            size: 13,
                            height: 1.5,
                            color: muted,
                          ),
                        ),
                      ],
                    ),
                  ),
                  AnimatedOpacity(
                    opacity: (_hovered || _focused) ? 1.0 : 0.0,
                    duration: _motion(context, 120),
                    curve: Curves.easeOut,
                    child: Icon(
                      Icons.arrow_forward,
                      size: 16,
                      color: inkMuted,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
}

class _HowLoopKitchenWorksCard extends StatelessWidget {
  const _HowLoopKitchenWorksCard();

  @override
  Widget build(BuildContext context) => AnimatedBuilder(
        animation: appState,
        builder: (context, _) {
          final steps = appState.buildLoopSteps();
          final active = appState.activeLoopStep;
          final doneCount = steps.where((s) => s.completed).length;

          return Panel(
      title: 'How Aftrstok works · 5-step circular loop',
      subtitle: appState.connected
          ? 'Follow the highlighted next step below ($doneCount/${steps.length} complete) — or tap any step to jump there.'
          : 'Zero login demo · tap Quick-connect Sandbox or open Demo operations to begin Step 0.',
      trailing: Wrap(
        spacing: LKSpace.s8,
        runSpacing: LKSpace.s8,
        children: [
          if (!appState.connected)
            FilledButton.icon(
              onPressed: appState.loading ? null : () => appState.connectQuickSandbox(),
              icon: const Icon(Icons.bolt, size: 16),
              label: Text(appState.loading ? 'Connecting…' : 'Start Guided Flow'),
            )
          else
            FilledButton.icon(
              onPressed: () => context.go(active.route),
              icon: const Icon(Icons.play_arrow_rounded, size: 16),
              label: Text('Step ${active.step}: ${active.title}'),
            ),
          if (appState.connected)
            IconButton(
              tooltip: appState.showGuideStrip ? 'Hide top step bar' : 'Show top step bar',
              onPressed: () => appState.toggleGuideStrip(),
              icon: Icon(
                appState.showGuideStrip ? Icons.visibility_off_outlined : Icons.route_outlined,
                size: 18,
                color: inkMuted,
              ),
            ),
        ],
      ),
      child: LayoutBuilder(
        builder: (context, box) {
          final cols = box.maxWidth >= 980 ? 3 : (box.maxWidth >= 560 ? 2 : 1);
          final width = (box.maxWidth - LKSpace.s12 * (cols - 1)) / cols;
          return Wrap(
            spacing: LKSpace.s12,
            runSpacing: LKSpace.s12,
            children: [
              for (final step in steps)
                Builder(
                  builder: (context) {
                    final isNext = !step.completed && active.step == step.step;
                    return SizedBox(
                      width: width,
                      child: InkWell(
                        onTap: () => context.go(step.route),
                        borderRadius: BorderRadius.circular(LKRadius.card),
                        child: Container(
                          padding: const EdgeInsets.all(LKSpace.s12),
                          decoration: BoxDecoration(
                            color: isNext
                                ? accentSurface
                                : (step.completed ? _c.verifiedTint : surface2),
                            borderRadius: BorderRadius.circular(LKRadius.card),
                            border: Border.all(
                              color: isNext
                                  ? brand
                                  : (step.completed ? _c.verified.withValues(alpha: 0.4) : hairline),
                              width: isNext ? 1.5 : 1,
                            ),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Container(
                                    padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 2),
                                    decoration: BoxDecoration(
                                      color: isNext ? brand : (step.completed ? _c.verified : surface3),
                                      borderRadius: BorderRadius.circular(LKRadius.pill),
                                    ),
                                    child: Text(
                                      'STEP ${step.step}',
                                      style: lkMonoText(
                                        size: 10,
                                        weight: FontWeight.w700,
                                        color: (isNext || step.completed) ? _c.onBrand : inkMuted,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: LKSpace.s8),
                                  Expanded(
                                    child: Text(
                                      step.role,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: lkUiText(size: 11, weight: FontWeight.w600, color: muted),
                                    ),
                                  ),
                                  Icon(
                                    step.completed
                                        ? Icons.check_circle
                                        : (isNext ? Icons.arrow_forward : Icons.chevron_right),
                                    size: 16,
                                    color: step.completed ? _c.verified : (isNext ? brand : muted),
                                  ),
                                ],
                              ),
                              const SizedBox(height: LKSpace.s8),
                              Text(
                                step.title,
                                style: lkUiText(size: 14, weight: FontWeight.w600, color: primaryText),
                              ),
                              const SizedBox(height: 4),
                              Text(
                                step.instruction,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: lkUiText(size: 12, height: 1.4, color: inkMuted),
                              ),
                            ],
                          ),
                        ),
                      ),
                    );
                  },
                ),
            ],
          );
        },
      ),
    );
        },
      );
}

void _openMobileQrModal(
  BuildContext context, {
  required String rawQrUrl,
  required String titleLabel,
}) {
  final hostCtrl = TextEditingController(text: appState.mobilePublicHost);
  showDialog<void>(
    context: context,
    builder: (dialogContext) => AnimatedBuilder(
      animation: appState,
      builder: (context, _) {
        final effectiveUrl = appState.buildMobileQrUrl(rawQrUrl);
        final parsed = Uri.tryParse(effectiveUrl);
        final isLocalOnly = parsed != null &&
            (parsed.host == 'localhost' || parsed.host == '127.0.0.1');

        return Dialog(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(LKSpace.s24),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'SCAN BIN QR · MOBILE READY',
                          style: lkUiText(
                            size: 11,
                            weight: FontWeight.w600,
                            letterSpacing: 0.6,
                            color: muted,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: 'Close',
                        onPressed: () => Navigator.pop(dialogContext),
                        icon: Icon(Icons.close, size: 18, color: inkMuted),
                      ),
                    ],
                  ),
                  const SizedBox(height: LKSpace.s8),
                  Container(
                    padding: const EdgeInsets.all(LKSpace.s16),
                    decoration: BoxDecoration(
                      color: LKColors.light.surface1,
                      borderRadius: BorderRadius.circular(LKRadius.card),
                      border: Border.all(color: hairlineStrong),
                    ),
                    child: QrImageView(
                      data: effectiveUrl,
                      size: 280,
                      padding: EdgeInsets.zero,
                      eyeStyle: const QrEyeStyle(
                        eyeShape: QrEyeShape.square,
                        color: Color(0xFF16150F),
                      ),
                      dataModuleStyle: const QrDataModuleStyle(
                        dataModuleShape: QrDataModuleShape.square,
                        color: Color(0xFF16150F),
                      ),
                    ),
                  ),
                  const SizedBox(height: LKSpace.s12),
                  Text(
                    titleLabel,
                    textAlign: TextAlign.center,
                    style: lkMonoText(
                      size: 15,
                      weight: FontWeight.w600,
                      color: primaryText,
                    ),
                  ),
                  const SizedBox(height: LKSpace.s8),
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(LKSpace.s12),
                    decoration: BoxDecoration(
                      color: isLocalOnly ? _c.pendingTint : _c.verifiedTint,
                      borderRadius: BorderRadius.circular(LKRadius.card),
                      border: Border.all(
                        color: (isLocalOnly ? _c.pending : _c.verified).withValues(alpha: 0.35),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          isLocalOnly
                              ? 'Scanning with a phone? Enter your PC Wi-Fi IP below (phones cannot open localhost).'
                              : 'Mobile auto-connect embedded for ${parsed?.host ?? 'device'} (signed token hidden).',
                          style: lkUiText(
                            size: 12,
                            weight: FontWeight.w500,
                            color: primaryText,
                          ),
                        ),
                        const SizedBox(height: LKSpace.s8),
                        Row(
                          children: [
                            Expanded(
                              child: TextField(
                                controller: hostCtrl,
                                style: lkMonoText(size: 12, color: primaryText),
                                decoration: const InputDecoration(
                                  labelText: 'PC LAN IP for phone (e.g. 192.168.1.25)',
                                  isDense: true,
                                ),
                              ),
                            ),
                            const SizedBox(width: LKSpace.s8),
                            FilledButton.tonal(
                              onPressed: () => appState.setMobilePublicHost(hostCtrl.text),
                              child: const Text('Apply'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: LKSpace.s12),
                  SizedBox(
                    width: double.infinity,
                    child: OutlinedButton.icon(
                      onPressed: () {
                        final loc = LoopKitchenState.extractScanLocation(rawQrUrl);
                        Navigator.pop(dialogContext);
                        if (loc != null) context.push(loc);
                      },
                      icon: const Icon(Icons.open_in_new, size: 16),
                      label: const Text('Open Scan Page in This Browser'),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    ),
  );
}

class KitchenPage extends StatefulWidget {
  const KitchenPage({super.key});

  @override
  State<KitchenPage> createState() => _KitchenPageState();
}

class _KitchenPageState extends State<KitchenPage> with _AppStateRebuild {
  static const List<String> _stateGroupOrder = [
    'CONTAMINATED_LOCKED',
    'QC_PENDING',
    'FILLING',
    'VERIFIED_PURE',
    'LOCKED_IN_POOL',
    'IN_TRANSIT',
    'EMPTY_SANITIZED',
  ];

  // BOM conversion ratios mirror `app/config.py` for local *predicted* hints;
  // the backend remains authoritative on submit.
  static const double _orangePredictedRatio = 0.160;
  static const double _coffeePredictedRatio = 0.018;

  final TextEditingController _orangeCtrl = TextEditingController(text: '94');
  final TextEditingController _coffeeCtrl = TextEditingController(text: '0');
  final TextEditingController _customCodeCtrl = TextEditingController();
  final TextEditingController _customQtyCtrl = TextEditingController(text: '1');
  bool _showCustomCode = false;
  bool busy = false;
  Map<String, dynamic>? syncResponse;
  Object? syncError;

  @override
  void initState() {
    super.initState();
    _orangeCtrl.addListener(_onInputChanged);
    _coffeeCtrl.addListener(_onInputChanged);
  }

  void _onInputChanged() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    _orangeCtrl.removeListener(_onInputChanged);
    _coffeeCtrl.removeListener(_onInputChanged);
    _orangeCtrl.dispose();
    _coffeeCtrl.dispose();
    _customCodeCtrl.dispose();
    _customQtyCtrl.dispose();
    super.dispose();
  }

  int _qtyOf(TextEditingController c) =>
      (int.tryParse(c.text.trim()) ?? 0).clamp(0, 5000);

  void _stepQty(TextEditingController c, int delta) {
    final next = (_qtyOf(c) + delta).clamp(0, 5000);
    c.text = '$next';
    setState(() {});
  }

  Future<void> sync() async {
    if (!appState.connected) {
      setState(
        () => syncError = ApiFailure(
          'NOT_CONFIGURED',
          'Connect backend first; the UI will not change bin state locally.',
        ),
      );
      return;
    }
    final items = <Map<String, dynamic>>[];
    final orangeQty = _qtyOf(_orangeCtrl);
    final coffeeQty = _qtyOf(_coffeeCtrl);
    if (orangeQty > 0) {
      items.add({'item_code': 'fresh_orange_juice', 'quantity': orangeQty});
    }
    if (coffeeQty > 0) {
      items.add({'item_code': 'espresso_coffee', 'quantity': coffeeQty});
    }
    final customCode = _customCodeCtrl.text.trim();
    final customQty = _qtyOf(_customQtyCtrl);
    if (_showCustomCode && customCode.isNotEmpty && customQty > 0) {
      items.add({'item_code': customCode, 'quantity': customQty});
    }
    if (items.isEmpty) {
      setState(
        () => syncError = ApiFailure(
          'VALIDATION_ERROR',
          'Set a quantity above zero for at least one menu item.',
        ),
      );
      return;
    }

    setState(() {
      busy = true;
      syncError = null;
    });
    try {
      final result = await appState.syncPos(items);
      if (mounted) setState(() => syncResponse = result);
    } catch (e) {
      if (mounted) setState(() => syncError = asFailure(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  List<(String state, List<Map<String, dynamic>> items)> _groupedBins() {
    final byState = <String, List<Map<String, dynamic>>>{};
    for (final bin in appState.bins) {
      final s = bin['state']?.toString() ?? 'UNKNOWN';
      byState.putIfAbsent(s, () => []).add(bin);
    }
    final ordered = <(String, List<Map<String, dynamic>>)>[];
    for (final state in _stateGroupOrder) {
      final group = byState.remove(state);
      if (group != null && group.isNotEmpty) {
        ordered.add((state, group));
      }
    }
    for (final rest in byState.entries) {
      if (rest.value.isNotEmpty) ordered.add((rest.key, rest.value));
    }
    return ordered;
  }

  Widget _buildPosItemRow({
    required String itemCode,
    required String label,
    required String category,
    required TextEditingController controller,
    required double ratioKgPerItem,
    String? fieldError,
  }) {
    final qty = _qtyOf(controller);
    final predictedKg = qty * ratioKgPerItem;
    final catPalette = LKColors.forCategory(category);
    return Container(
      padding: const EdgeInsets.all(LKSpace.s12),
      decoration: BoxDecoration(
        color: surface1,
        borderRadius: BorderRadius.circular(LKRadius.card),
        border: Border.all(color: hairline),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _CategoryDot(category: category),
              const SizedBox(width: LKSpace.s8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label,
                      style: lkUiText(
                        size: 13,
                        weight: FontWeight.w600,
                        color: primaryText,
                      ),
                    ),
                    Text(
                      itemCode,
                      style: lkMonoText(size: 11, color: muted),
                    ),
                  ],
                ),
              ),
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: LKSpace.s8,
                  vertical: LKSpace.s4,
                ),
                decoration: BoxDecoration(
                  color: catPalette.tint,
                  borderRadius: BorderRadius.circular(LKRadius.chip),
                ),
                child: Text(
                  '${fixed2(predictedKg)} kg predicted',
                  style: lkMonoText(
                    size: 11,
                    weight: FontWeight.w600,
                    color: catPalette.color,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: LKSpace.s12),
          Row(
            children: [
              IconButton.outlined(
                visualDensity: VisualDensity.compact,
                tooltip: 'Decrease $label',
                onPressed: qty > 0 ? () => _stepQty(controller, -1) : null,
                icon: const Icon(Icons.remove, size: 16),
              ),
              const SizedBox(width: LKSpace.s8),
              Expanded(
                child: TextField(
                  controller: controller,
                  keyboardType: TextInputType.number,
                  style: lkMonoText(size: 14, color: primaryText),
                  decoration: InputDecoration(
                    fillColor: surface2,
                    labelText: '$label quantity',
                    suffixText: 'items',
                    errorText: fieldError,
                  ),
                ),
              ),
              const SizedBox(width: LKSpace.s8),
              IconButton.outlined(
                visualDensity: VisualDensity.compact,
                tooltip: 'Increase $label',
                onPressed: qty < 5000 ? () => _stepQty(controller, 1) : null,
                icon: const Icon(Icons.add, size: 16),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildSyncResultBlock(Map<String, dynamic> res) {
    final c = _c;
    final updated = (res['bins_updated'] as List? ?? const [])
        .whereType<Map>()
        .map(Map<String, dynamic>.from)
        .toList();
    final skipped = (res['skipped'] as List? ?? const [])
        .whereType<Map>()
        .map(Map<String, dynamic>.from)
        .toList();
    final ignored = (res['ignored_items'] as List? ?? const [])
        .map((e) => e.toString())
        .toList();
    final replayed = res['replayed'] == true;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (replayed) ...[
          Container(
            padding: const EdgeInsets.symmetric(
              horizontal: LKSpace.s12,
              vertical: LKSpace.s8,
            ),
            decoration: BoxDecoration(
              color: accentSurface,
              borderRadius: BorderRadius.circular(LKRadius.chip),
              border: Border.all(color: brand.withValues(alpha: 0.35)),
            ),
            child: Row(
              children: [
                Icon(Icons.replay_outlined, size: 15, color: accentText),
                const SizedBox(width: LKSpace.s8),
                Expanded(
                  child: Text(
                    'Safe replay — the same idempotency key returned the original result',
                    style: lkUiText(
                      size: 12,
                      weight: FontWeight.w600,
                      color: accentText,
                    ),
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: LKSpace.s12),
        ],
        Container(
          padding: const EdgeInsets.all(LKSpace.s12),
          decoration: BoxDecoration(
            color: surface1,
            borderRadius: BorderRadius.circular(LKRadius.card),
            border: Border.all(color: hairline),
          ),
          child: updated.isEmpty
              ? Text(
                  'No bins updated in this sync.',
                  style: lkMonoText(size: 12, color: muted),
                )
              : Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'BINS UPDATED',
                      style: lkUiText(
                        size: 11,
                        weight: FontWeight.w600,
                        letterSpacing: 0.6,
                        color: muted,
                      ),
                    ),
                    const SizedBox(height: LKSpace.s8),
                    for (var i = 0; i < updated.length; i++) ...[
                      if (i > 0)
                        Divider(height: 1, thickness: 1, color: hairline),
                      Padding(
                        padding:
                            const EdgeInsets.symmetric(vertical: LKSpace.s8),
                        child: Wrap(
                          spacing: LKSpace.s8,
                          runSpacing: LKSpace.s4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            _CategoryDot(
                              category:
                                  updated[i]['category']?.toString() ?? '',
                            ),
                            Text(
                              categoryName(updated[i]['category']),
                              style: lkUiText(
                                size: 13,
                                weight: FontWeight.w600,
                                color: primaryText,
                              ),
                            ),
                            Text(
                              '+${kg(updated[i]['added_kg'])}',
                              style: lkMonoText(
                                size: 12,
                                weight: FontWeight.w600,
                                color: c.verified,
                              ),
                            ),
                            Text(
                              '→ ${kg(updated[i]['weight_kg'])}',
                              style: lkMonoText(size: 12, color: inkMuted),
                            ),
                            _StatePill(
                              text: updated[i]['state']?.toString() ?? '—',
                            ),
                          ],
                        ),
                      ),
                    ],
                  ],
                ),
        ),
        if (skipped.isNotEmpty) ...[
          const SizedBox(height: LKSpace.s12),
          Container(
            padding: const EdgeInsets.all(LKSpace.s12),
            decoration: BoxDecoration(
              color: c.pendingTint,
              borderRadius: BorderRadius.circular(LKRadius.card),
              border: Border.all(color: c.pending.withValues(alpha: 0.35)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Not added',
                  style: lkUiText(
                    size: 13,
                    weight: FontWeight.w600,
                    color: c.pending,
                  ),
                ),
                const SizedBox(height: LKSpace.s8),
                for (final item in skipped)
                  Padding(
                    padding: const EdgeInsets.only(bottom: LKSpace.s4),
                    child: Text(
                      '${categoryName(item['category'])} · ${item['reason'] ?? '—'} (blocking state: ${item['state'] ?? 'NONE'})',
                      style: lkMonoText(size: 12, color: primaryText),
                    ),
                  ),
              ],
            ),
          ),
        ],
        if (ignored.isNotEmpty) ...[
          const SizedBox(height: LKSpace.s12),
          Container(
            padding: const EdgeInsets.all(LKSpace.s12),
            decoration: BoxDecoration(
              color: c.pendingTint,
              borderRadius: BorderRadius.circular(LKRadius.card),
              border: Border.all(color: c.pending.withValues(alpha: 0.35)),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Unrecognised item codes',
                  style: lkUiText(
                    size: 13,
                    weight: FontWeight.w600,
                    color: c.pending,
                  ),
                ),
                const SizedBox(height: LKSpace.s8),
                Wrap(
                  spacing: LKSpace.s8,
                  runSpacing: LKSpace.s4,
                  children: [
                    for (final code in ignored)
                      Chip(
                        label: Text(
                          code,
                          style: lkMonoText(size: 11, color: primaryText),
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final valErrors = fieldErrors(syncError);
    final groups = _groupedBins();

    final selectedPreset = LoopKitchenState.seededKitchens.any((k) => k.id == appState.kitchenId)
        ? appState.kitchenId
        : null;

    return PageFrame(
      eyebrow: 'Kitchen supply · Step 1',
      title: 'Turn sales into supply.',
      subtitle:
          'POS provider: simulated · waste weights are BOM predictions, not physical measurements.',
      headerAction: SizedBox(
        width: 260,
        child: DropdownButtonFormField<String>(
          initialValue: selectedPreset,
          isExpanded: true,
          decoration: const InputDecoration(
            labelText: 'Active kitchen',
            prefixIcon: Icon(Icons.storefront_outlined, size: 18),
          ),
          items: [
            for (final k in LoopKitchenState.seededKitchens)
              DropdownMenuItem(
                value: k.id,
                child: Text(k.name, overflow: TextOverflow.ellipsis),
              ),
          ],
          onChanged: (v) {
            if (v != null) appState.switchKitchen(v);
          },
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (appState.connected)
            _MetricStrip(
              items: [
                (
                  label: 'Your bins',
                  value: '${appState.bins.length}',
                  caption: 'Digital twins',
                  icon: Icons.inventory_2_outlined,
                ),
                (
                  label: 'Filling',
                  value: _sumBins(
                    appState.bins
                        .where((b) => b['state'] == 'FILLING')
                        .toList(),
                  ),
                  caption: 'POS predicted kg',
                  icon: Icons.scale_outlined,
                ),
                (
                  label: 'Verified',
                  value:
                      '${appState.bins.where((b) => b['state'] == 'VERIFIED_PURE').length}',
                  caption: 'In buyer pool',
                  icon: Icons.verified_outlined,
                ),
              ],
            )
          else if (appState.loading)
            const SkeletonRows(rows: 1, rowHeight: 84)
          else
            const EmptyConnect(label: 'kitchen bins'),
          const SizedBox(height: LKSpace.s24),
          LayoutBuilder(
            builder: (context, c) {
              final horizontal = c.maxWidth > 840;
              return Flex(
                direction: horizontal ? Axis.horizontal : Axis.vertical,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _expandedOrFull(
                    wide: horizontal,
                    child: Panel(
                      title: 'Your smart bins',
                      subtitle: appState.kitchen == null
                          ? 'Configured kitchen'
                          : (appState.kitchen!['name']?.toString() ??
                              'Configured kitchen'),
                      trailing: IconButton(
                        tooltip: 'Refresh kitchen bins',
                        onPressed: appState.connected
                            ? appState.refreshKitchen
                            : null,
                        icon: Icon(Icons.refresh, size: 18, color: muted),
                      ),
                      child: appState.loading && !appState.kitchenLoaded
                          ? const SkeletonRows(rows: 3, rowHeight: 148)
                          : appState.connected
                              ? Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    for (var g = 0; g < groups.length; g++) ...[
                                      if (g > 0)
                                        const SizedBox(height: LKSpace.s16),
                                      Row(
                                        children: [
                                          _StatePill(text: groups[g].$1),
                                          const SizedBox(width: LKSpace.s8),
                                          Text(
                                            '${groups[g].$2.length}',
                                            style: lkMonoText(
                                              size: 11,
                                              color: muted,
                                            ),
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: LKSpace.s8),
                                      for (var i = 0;
                                          i < groups[g].$2.length;
                                          i++) ...[
                                        if (i > 0)
                                          const SizedBox(height: LKSpace.s12),
                                        BinTile(bin: groups[g].$2[i]),
                                      ],
                                    ],
                                  ],
                                )
                              : const EmptyConnect(
                                  label: 'GET /kitchens/{id}/bins data',
                                ),
                    ),
                  ),
                  const SizedBox(width: LKSpace.s16, height: LKSpace.s16),
                  _expandedOrFull(
                    wide: horizontal,
                    child: Panel(
                      title: 'Sync simulated POS',
                      trailing: Container(
                        padding: const EdgeInsets.symmetric(
                          horizontal: LKSpace.s8,
                          vertical: LKSpace.s4,
                        ),
                        decoration: BoxDecoration(
                          color: surface2,
                          borderRadius: BorderRadius.circular(LKRadius.chip),
                          border: Border.all(color: hairline),
                        ),
                        child: Text(
                          'SIMULATED POS',
                          style: lkMonoText(
                            size: 10,
                            weight: FontWeight.w600,
                            color: muted,
                          ),
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Wrap(
                            spacing: LKSpace.s8,
                            runSpacing: LKSpace.s8,
                            crossAxisAlignment: WrapCrossAlignment.center,
                            children: [
                              ActionChip(
                                avatar: Icon(Icons.bolt, size: 15, color: brand),
                                label: const Text('Demo: 94 orange juices (15.04 kg)'),
                                onPressed: (busy || appState.rateLimited)
                                    ? null
                                    : () {
                                        _orangeCtrl.text = '94';
                                        _coffeeCtrl.text = '0';
                                        setState(() {});
                                        if (appState.connected) sync();
                                      },
                              ),
                              ActionChip(
                                label: const Text('40 coffee + 94 OJ'),
                                onPressed: () {
                                  _orangeCtrl.text = '94';
                                  _coffeeCtrl.text = '40';
                                  setState(() {});
                                },
                              ),
                            ],
                          ),
                          const SizedBox(height: LKSpace.s16),
                          Container(
                            padding: const EdgeInsets.all(LKSpace.s16),
                            decoration: BoxDecoration(
                              color: surface2,
                              borderRadius:
                                  BorderRadius.circular(LKRadius.card),
                              border: Border.all(color: hairlineStrong),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                _buildPosItemRow(
                                  itemCode: 'fresh_orange_juice',
                                  label: 'Fresh orange juice',
                                  category: 'CITRUS_PEEL',
                                  controller: _orangeCtrl,
                                  ratioKgPerItem: _orangePredictedRatio,
                                  fieldError: valErrors['quantity'],
                                ),
                                const SizedBox(height: LKSpace.s12),
                                _buildPosItemRow(
                                  itemCode: 'espresso_coffee',
                                  label: 'Espresso coffee',
                                  category: 'COFFEE_GROUNDS',
                                  controller: _coffeeCtrl,
                                  ratioKgPerItem: _coffeePredictedRatio,
                                ),
                                const SizedBox(height: LKSpace.s12),
                                Align(
                                  alignment: Alignment.centerLeft,
                                  child: TextButton.icon(
                                    onPressed: () => setState(
                                      () => _showCustomCode = !_showCustomCode,
                                    ),
                                    icon: Icon(
                                      _showCustomCode
                                          ? Icons.remove_circle_outline
                                          : Icons.add_circle_outline,
                                      size: 16,
                                      color: inkMuted,
                                    ),
                                    label: Text(
                                      _showCustomCode
                                          ? 'Hide custom item code'
                                          : 'Test custom item code',
                                      style: lkUiText(
                                        size: 12,
                                        weight: FontWeight.w600,
                                        color: inkMuted,
                                      ),
                                    ),
                                  ),
                                ),
                                if (_showCustomCode) ...[
                                  const SizedBox(height: LKSpace.s8),
                                  Row(
                                    children: [
                                      Expanded(
                                        flex: 3,
                                        child: TextField(
                                          controller: _customCodeCtrl,
                                          style: lkMonoText(
                                            size: 13,
                                            color: primaryText,
                                          ),
                                          decoration: InputDecoration(
                                            fillColor: surface1,
                                            labelText: 'Custom item_code',
                                            hintText: 'unknown_sku',
                                            errorText: valErrors['item_code'],
                                          ),
                                        ),
                                      ),
                                      const SizedBox(width: LKSpace.s8),
                                      Expanded(
                                        flex: 2,
                                        child: TextField(
                                          controller: _customQtyCtrl,
                                          keyboardType: TextInputType.number,
                                          style: lkMonoText(
                                            size: 13,
                                            color: primaryText,
                                          ),
                                          decoration: InputDecoration(
                                            fillColor: surface1,
                                            labelText: 'Qty',
                                            suffixText: 'items',
                                          ),
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                                const SizedBox(height: LKSpace.s16),
                                _PressScale(
                                  child: FilledButton.icon(
                                    onPressed: (busy || appState.rateLimited)
                                        ? null
                                        : sync,
                                    icon: const Icon(Icons.sync, size: 16),
                                    label: Text(
                                      busy
                                          ? 'Syncing…'
                                          : (appState.rateLimited
                                              ? 'Retry in ${appState.rateLimitSecondsLeft}s'
                                              : 'Sync POS sales'),
                                    ),
                                  ),
                                ),
                                if (syncError != null) ...[
                                  const SizedBox(height: LKSpace.s16),
                                  ErrorNotice(
                                    syncError!,
                                    state: appState,
                                    onRetry: sync,
                                  ),
                                ],
                                if (syncResponse != null) ...[
                                  const SizedBox(height: LKSpace.s16),
                                  _buildSyncResultBlock(syncResponse!),
                                ],
                              ],
                            ),
                          ),
                          const SizedBox(height: LKSpace.s12),
                          Text(
                            'On-screen weights are predicted estimates; the backend calculate_waste BOM conversion is authoritative. Unknown item codes are returned in ignored_items.',
                            style: lkUiText(
                              size: 11,
                              weight: FontWeight.w500,
                              letterSpacing: 0.3,
                              height: 1.4,
                              color: muted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class BinTile extends StatefulWidget {
  const BinTile({super.key, required this.bin});

  final Map<String, dynamic> bin;

  @override
  State<BinTile> createState() => _BinTileState();
}

class _BinTileState extends State<BinTile> {
  bool _hovered = false;

  void _openScanRoute(BuildContext context, String qrUrl) {
    final parsed = Uri.parse(qrUrl);
    context.push(
      parsed.path + (parsed.hasQuery ? '?${parsed.query}' : ''),
    );
  }

  void _openQrModal(BuildContext context, String qrUrl, String titleLabel) {
    _openMobileQrModal(context, rawQrUrl: qrUrl, titleLabel: titleLabel);
  }

  @override
  Widget build(BuildContext context) {
    final bin = widget.bin;
    final qr = bin['qr_url']?.toString();
    final category = bin['category']?.toString() ?? '';
    final catPalette = LKColors.forCategory(category);
    final stateText = bin['state']?.toString() ?? '—';
    final labelText = '${bin['label'] ?? 'Bin'}';
    final sourceCaption = verdictSourceLabel(bin['verdict_source']);
    final updatedAt = bin['updated_at'];
    final contaminants = (bin['contaminants'] is List)
        ? (bin['contaminants'] as List).map((e) => e.toString()).toList()
        : const <String>[];
    final fixHint = bin['fix_hint']?.toString();

    return MouseRegion(
      onEnter: (_) => setState(() => _hovered = true),
      onExit: (_) => setState(() => _hovered = false),
      child: AnimatedContainer(
        duration: _motion(context, 120),
        curve: Curves.easeOut,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: _hovered ? surface2 : surface1,
          borderRadius: BorderRadius.circular(LKRadius.card),
          border: Border.all(
            color: _hovered ? hairlineStrong : hairline,
            width: 1,
          ),
        ),
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ColoredBox(
                color: catPalette.color,
                child: const SizedBox(width: 4),
              ),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.all(LKSpace.s16),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          GestureDetector(
                            onTap: qr == null
                                ? null
                                : () => _openQrModal(
                                      context,
                                      qr,
                                      '$labelText · ${categoryName(category)}',
                                    ),
                            child: MouseRegion(
                              cursor: qr != null
                                  ? SystemMouseCursors.click
                                  : MouseCursor.defer,
                              child: Tooltip(
                                message: qr != null
                                    ? 'Tap to enlarge QR (320 px)'
                                    : 'No QR available',
                                child: Container(
                                  width: 128,
                                  height: 128,
                                  padding: const EdgeInsets.all(LKSpace.s4),
                                  decoration: BoxDecoration(
                                    color: qr != null
                                        ? LKColors.light.surface1
                                        : surface2,
                                    borderRadius:
                                        BorderRadius.circular(LKRadius.chip),
                                    border: Border.all(
                                      color: hairlineStrong,
                                      width: 1,
                                    ),
                                  ),
                                  child: qr != null
                                      ? QrImageView(
                                          data: appState.buildMobileQrUrl(qr),
                                          size: 120,
                                          padding: EdgeInsets.zero,
                                          eyeStyle: const QrEyeStyle(
                                            eyeShape: QrEyeShape.square,
                                            color: Color(0xFF16150F),
                                          ),
                                          dataModuleStyle:
                                              const QrDataModuleStyle(
                                            dataModuleShape:
                                                QrDataModuleShape.square,
                                            color: Color(0xFF16150F),
                                          ),
                                        )
                                      : Icon(
                                          Icons.qr_code_2,
                                          size: 32,
                                          color: muted,
                                        ),
                                ),
                              ),
                            ),
                          ),
                          const SizedBox(width: LKSpace.s16),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Wrap(
                                  spacing: LKSpace.s8,
                                  runSpacing: LKSpace.s4,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    Text(
                                      labelText,
                                      style: lkMonoText(
                                        size: 15,
                                        weight: FontWeight.w600,
                                        color: primaryText,
                                      ),
                                    ),
                                    Container(
                                      padding: const EdgeInsets.symmetric(
                                        horizontal: LKSpace.s8,
                                        vertical: 2,
                                      ),
                                      decoration: BoxDecoration(
                                        color: catPalette.tint,
                                        borderRadius: BorderRadius.circular(
                                          LKRadius.chip,
                                        ),
                                        border: Border.all(
                                          color: catPalette.color
                                              .withValues(alpha: 0.30),
                                        ),
                                      ),
                                      child: Text(
                                        categoryName(category),
                                        style: lkUiText(
                                          size: 11,
                                          weight: FontWeight.w600,
                                          color: catPalette.color,
                                        ),
                                      ),
                                    ),
                                    _StatePill(text: stateText),
                                  ],
                                ),
                                const SizedBox(height: LKSpace.s12),
                                Wrap(
                                  spacing: LKSpace.s16,
                                  runSpacing: LKSpace.s4,
                                  crossAxisAlignment: WrapCrossAlignment.center,
                                  children: [
                                    NumText(
                                      kg(bin['weight_kg']),
                                      size: 22,
                                      weight: FontWeight.w600,
                                      color: primaryText,
                                    ),
                                    if (bin['purity_score'] != null)
                                      Text(
                                        '${fixed2(bin['purity_score'])}% purity${bin['grade'] != null ? ' · ${bin['grade']}' : ''}',
                                        style: lkMonoText(
                                          size: 13,
                                          weight: FontWeight.w500,
                                          color: inkMuted,
                                        ),
                                      ),
                                  ],
                                ),
                                if (sourceCaption != null) ...[
                                  const SizedBox(height: LKSpace.s8),
                                  Text(
                                    sourceCaption,
                                    style: lkMonoText(
                                      size: 11,
                                      weight: FontWeight.w600,
                                      color: muted,
                                    ),
                                  ),
                                ],
                                if (contaminants.isNotEmpty) ...[
                                  const SizedBox(height: LKSpace.s8),
                                  Wrap(
                                    spacing: LKSpace.s8,
                                    runSpacing: LKSpace.s4,
                                    children: [
                                      for (final item in contaminants)
                                        Chip(
                                          backgroundColor: _c.errorTint,
                                          side: BorderSide(
                                            color: _c.error
                                                .withValues(alpha: 0.35),
                                          ),
                                          label: Text(
                                            item,
                                            style: lkMonoText(
                                              size: 11,
                                              color: _c.error,
                                            ),
                                          ),
                                        ),
                                    ],
                                  ),
                                ],
                              ],
                            ),
                          ),
                          if (qr != null)
                            FilledButton.tonalIcon(
                              onPressed: () => _openScanRoute(context, qr),
                              icon: const Icon(Icons.qr_code_scanner, size: 15),
                              label: Text(
                                stateText == 'LOCKED_IN_POOL'
                                    ? 'Driver Pickup'
                                    : (stateText == 'FILLING' || stateText == 'CONTAMINATED_LOCKED'
                                        ? 'Scan & Verify'
                                        : 'Open Scan'),
                              ),
                            ),
                        ],
                      ),
                    ),
                    if (fixHint != null && fixHint.isNotEmpty)
                      Container(
                        width: double.infinity,
                        padding: const EdgeInsets.symmetric(
                          horizontal: LKSpace.s16,
                          vertical: LKSpace.s12,
                        ),
                        decoration: BoxDecoration(
                          color: _c.errorTint,
                          border: Border(
                            top: BorderSide(color: hairline, width: 1),
                            left: BorderSide(color: _c.error, width: 3),
                          ),
                        ),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                fixHint,
                                style: lkUiText(
                                  size: 13,
                                  weight: FontWeight.w500,
                                  height: 1.45,
                                  color: primaryText,
                                ),
                              ),
                            ),
                            if (qr != null) ...[
                              const SizedBox(width: LKSpace.s12),
                              OutlinedButton.icon(
                                onPressed: () => _openScanRoute(context, qr),
                                icon: const Icon(
                                  Icons.qr_code_scanner,
                                  size: 15,
                                ),
                                label: const Text('Rescan'),
                              ),
                            ],
                          ],
                        ),
                      ),
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.symmetric(
                        horizontal: LKSpace.s16,
                        vertical: LKSpace.s8,
                      ),
                      decoration: BoxDecoration(
                        color: surface2,
                        border: Border(
                          top: BorderSide(color: hairline, width: 1),
                        ),
                      ),
                      child: Row(
                        children: [
                          Text(
                            'updated ${relTime(updatedAt)}',
                            style: lkMonoText(size: 11, color: muted),
                          ),
                          const Spacer(),
                          if (qr != null)
                            Text(
                              'Tap QR to enlarge',
                              style: lkUiText(size: 11, color: muted),
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class BuyerPage extends StatefulWidget {
  const BuyerPage({super.key});

  @override
  State<BuyerPage> createState() => _BuyerPageState();
}

class _BuyerPageState extends State<BuyerPage> with _AppStateRebuild {
  String category = 'CITRUS_PEEL';
  final TextEditingController quantity = TextEditingController();
  Object? orderError;
  String? clientFieldError;
  bool busy = false;

  @override
  void initState() {
    super.initState();
    quantity.addListener(_onQuantityChanged);
  }

  void _onQuantityChanged() {
    if (mounted) {
      setState(() {
        clientFieldError = null;
      });
    }
  }

  @override
  void dispose() {
    quantity.removeListener(_onQuantityChanged);
    quantity.dispose();
    super.dispose();
  }

  Map<String, dynamic>? _selectedPoolSummary() {
    for (final item in appState.categories) {
      if (item['category']?.toString() == category) return item;
    }
    return null;
  }

  Future<void> submit() async {
    if (!appState.connected) {
      setState(
        () => orderError = ApiFailure(
          'NOT_CONFIGURED',
          'Connect the backend to check availability or place an order.',
        ),
      );
      return;
    }
    final parsedKg = double.tryParse(quantity.text.trim());
    if (parsedKg == null || !parsedKg.isFinite || parsedKg <= 0 || parsedKg > 500) {
      setState(
        () => clientFieldError =
            'Quantity must be greater than 0 and at most 500.00 kg.',
      );
      return;
    }
    setState(() {
      busy = true;
      orderError = null;
      clientFieldError = null;
    });
    try {
      final r = await appState.placeOrder(category, parsedKg);
      if (mounted) context.go('/orders/${(r['order'] as Map)['id']}');
    } catch (e) {
      final fail = asFailure(e);
      if (fail.code == 'INSUFFICIENT_SUPPLY') {
        appState.markShortageTested();
      }
      if (mounted) setState(() => orderError = fail);
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget _buildOrderFormFields() {
    final pool = _selectedPoolSummary();
    final poolAvail = toNum(pool?['available_kg']);
    final enteredKg = double.tryParse(quantity.text.trim());
    final exceedsPool = appState.connected &&
        poolAvail != null &&
        enteredKg != null &&
        enteredKg > poolAvail;
    final valErrors = fieldErrors(orderError);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        DropdownButtonFormField<String>(
          initialValue: category,
          decoration: InputDecoration(
            labelText: 'Material category',
            errorText: valErrors['category'],
          ),
          items: const [
            DropdownMenuItem(
              value: 'CITRUS_PEEL',
              child: Text('Citrus peel'),
            ),
            DropdownMenuItem(
              value: 'COFFEE_GROUNDS',
              child: Text('Spent coffee grounds'),
            ),
            DropdownMenuItem(
              value: 'USED_OIL',
              child: Text('Used cooking oil'),
            ),
          ],
          onChanged: (v) => setState(() {
            category = v ?? category;
            orderError = null;
          }),
        ),
        const SizedBox(height: LKSpace.s12),
        TextField(
          controller: quantity,
          style: lkMonoText(size: 14, color: primaryText),
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            labelText: 'Required quantity',
            hintText: 'e.g. 50',
            suffixText: 'kg',
            helperText:
                'Allowed range: greater than 0 and up to 500.00 kg per order.',
            errorText: clientFieldError ?? valErrors['required_kg'],
          ),
        ),
        const SizedBox(height: LKSpace.s8),
        Wrap(
          spacing: LKSpace.s8,
          runSpacing: LKSpace.s8,
          children: [
            for (final preset in [15, 35, 50, 75])
              ActionChip(
                label: Text(preset == 50 ? '50 kg (Demo)' : '$preset kg'),
                onPressed: () => setState(() {
                  quantity.text = '$preset';
                  orderError = null;
                }),
              ),
          ],
        ),
        if (exceedsPool) ...[
          const SizedBox(height: LKSpace.s12),
          _WarningStrip(
            text:
                'Pool currently shows ${kg(poolAvail)} · advisory hint only; the backend checks live lockable supply on submit.',
          ),
        ],
        const SizedBox(height: LKSpace.s16),
        _PressScale(
          child: FilledButton.icon(
            onPressed: (busy || appState.rateLimited) ? null : submit,
            icon: const Icon(Icons.search, size: 16),
            label: Text(
              busy
                  ? 'Finding verified supply…'
                  : (appState.rateLimited
                      ? 'Retry in ${appState.rateLimitSecondsLeft}s'
                      : 'Find verified supply'),
            ),
          ),
        ),
        if (busy) ...[
          const SizedBox(height: LKSpace.s16),
          const SkeletonRows(rows: 3, rowHeight: 48),
        ],
        if (orderError != null) ...[
          const SizedBox(height: LKSpace.s16),
          ErrorNotice(
            orderError!,
            state: appState,
            onRetry: submit,
            onPrefillAvailable: (avail) {
              setState(() {
                quantity.text = fixed2(avail);
                orderError = null;
              });
            },
          ),
          if (orderError is ApiFailure && (orderError as ApiFailure).code == 'INSUFFICIENT_SUPPLY') ...[
            const SizedBox(height: LKSpace.s8),
            FilledButton.tonalIcon(
              onPressed: () => context.go('/kitchen'),
              icon: const Icon(Icons.inventory_2_outlined, size: 16),
              label: const Text('Step 1: Sync & verify more supply in Kitchen'),
            ),
          ],
        ],
        const SizedBox(height: LKSpace.s12),
        Text(
          'Unit pricing is owned by the backend and shown on the order once supply is pooled. When supply is short, no bins are locked.',
          style: lkUiText(
            size: 11,
            weight: FontWeight.w500,
            letterSpacing: 0.3,
            height: 1.4,
            color: muted,
          ),
        ),
      ],
    );
  }

  Widget _buildSummaryColumn() {
    final catPalette = LKColors.forCategory(category);
    final parsed = double.tryParse(quantity.text.trim());
    final pool = _selectedPoolSummary();
    return Container(
      width: 280,
      padding: const EdgeInsets.all(LKSpace.s16),
      decoration: BoxDecoration(
        color: surface2,
        borderRadius: BorderRadius.circular(LKRadius.card),
        border: Border.all(color: hairline, width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              _CategoryDot(category: category, size: 8),
              const SizedBox(width: LKSpace.s8),
              Expanded(
                child: Text(
                  categoryName(category),
                  style: lkUiText(
                    size: 14,
                    weight: FontWeight.w600,
                    color: catPalette.color,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: LKSpace.s16),
          Divider(height: 1, thickness: 1, color: hairline),
          const SizedBox(height: LKSpace.s12),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'REQUIRED QUANTITY',
                style: lkUiText(
                  size: 11,
                  weight: FontWeight.w600,
                  letterSpacing: 0.6,
                  color: muted,
                ),
              ),
              NumText(
                parsed == null ? '—' : kg(parsed),
                size: 15,
                weight: FontWeight.w600,
                color: primaryText,
              ),
            ],
          ),
          const SizedBox(height: LKSpace.s12),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                'POOL AVAILABLE',
                style: lkUiText(
                  size: 11,
                  weight: FontWeight.w600,
                  letterSpacing: 0.6,
                  color: muted,
                ),
              ),
              NumText(
                appState.connected && pool != null
                    ? kg(pool['available_kg'])
                    : '—',
                size: 14,
                weight: FontWeight.w600,
                color: inkMuted,
              ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final screenWidth = MediaQuery.sizeOf(context).width;
    return PageFrame(
      eyebrow: 'Bulk buyer · Step 3',
      title: 'Source verified materials.',
      subtitle:
          'Select a material card below, enter kg (or tap 50 kg Demo), and lock verified whole bins.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: LKSpace.s8,
            runSpacing: LKSpace.s8,
            children: [
              for (final buyer in LoopKitchenState.seededBuyers)
                ChoiceChip(
                  label: Text('${buyer.name} · ${buyer.subtitle}'),
                  selected: appState.buyerId == buyer.id,
                  onSelected: (_) {
                    appState.switchBuyer(buyer.id);
                    if (buyer.recommendedCategory != null) {
                      setState(() {
                        category = buyer.recommendedCategory!;
                        orderError = null;
                      });
                    }
                  },
                ),
            ],
          ),
          const SizedBox(height: LKSpace.s16),
          if (appState.loading && !appState.poolLoaded)
            const SkeletonRows(rows: 3, rowHeight: 112)
          else if (appState.connected)
            LayoutBuilder(
              builder: (context, box) {
                final cols = box.maxWidth >= 780 ? 3 : 1;
                if (cols == 1) {
                  return Column(
                    children: [
                      for (var i = 0; i < appState.categories.length; i++) ...[
                        if (i > 0) const SizedBox(height: LKSpace.s12),
                        _BuyerPoolCard(
                          data: appState.categories[i],
                          selected: appState.categories[i]['category'] == category,
                          onTap: () => setState(() {
                            category = appState.categories[i]['category']?.toString() ?? category;
                            orderError = null;
                          }),
                        ),
                      ],
                    ],
                  );
                }
                return Wrap(
                  spacing: LKSpace.s16,
                  runSpacing: LKSpace.s16,
                  children: appState.categories
                      .map(
                        (x) => SizedBox(
                          width: (box.maxWidth - LKSpace.s16 * 2) / 3,
                          child: _BuyerPoolCard(
                            data: x,
                            selected: x['category'] == category,
                            onTap: () => setState(() {
                              category = x['category']?.toString() ?? category;
                              orderError = null;
                            }),
                          ),
                        ),
                      )
                      .toList(),
                );
              },
            )
          else
            const EmptyConnect(label: 'GET /pool/summary categories'),
          const SizedBox(height: LKSpace.s24),
          Panel(
            title: 'Create a bulk order',
            subtitle: 'Whole bins · spatial pooling · no online payment',
            child: screenWidth >= 1024
                ? Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(child: _buildOrderFormFields()),
                      const SizedBox(width: LKSpace.s24),
                      _buildSummaryColumn(),
                    ],
                  )
                : _buildOrderFormFields(),
          ),
          const SizedBox(height: LKSpace.s24),
          const _RecentOrdersCard(),
        ],
      ),
    );
  }
}

class _BuyerPoolCard extends StatelessWidget {
  const _BuyerPoolCard({required this.data, this.selected = false, this.onTap});

  final Map<String, dynamic> data;
  final bool selected;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final rawCat = data['category']?.toString() ?? '';
    final catPalette = LKColors.forCategory(rawCat);
    final updatedAt = data['updated_at'];
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(LKRadius.card),
      child: Container(
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: catPalette.tint,
          borderRadius: BorderRadius.circular(LKRadius.card),
          border: Border.all(
            color: selected
                ? catPalette.color
                : catPalette.color.withValues(alpha: 0.30),
            width: selected ? 2 : 1,
          ),
        ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          ColoredBox(
            color: catPalette.color,
            child: const SizedBox(width: double.infinity, height: 3),
          ),
          Padding(
            padding: const EdgeInsets.all(LKSpace.s16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    _CategoryDot(category: rawCat, size: 8),
                    const SizedBox(width: LKSpace.s8),
                    Expanded(
                      child: Text(
                        categoryName(rawCat).toUpperCase(),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: lkUiText(
                          size: 11,
                          weight: FontWeight.w600,
                          letterSpacing: 0.6,
                          height: 1.2,
                          color: catPalette.color,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: LKSpace.s12),
                NumText(
                  kg(data['available_kg'] ?? 0),
                  size: 28,
                  weight: FontWeight.w600,
                  color: primaryText,
                  animateChange: true,
                ),
                const SizedBox(height: LKSpace.s8),
                Text(
                  '${data['bin_count'] ?? 0} bins · ${data['kitchen_count'] ?? 0} kitchens',
                  style: lkMonoText(
                    size: 13,
                    weight: FontWeight.w500,
                    color: inkMuted,
                  ),
                ),
                const SizedBox(height: LKSpace.s4),
                Text(
                  updatedAt != null
                      ? 'updated ${relTime(updatedAt)}'
                      : 'updated —',
                  style: lkMonoText(size: 11, color: muted),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
    );
  }
}

class _WarningStrip extends StatelessWidget {
  const _WarningStrip({required this.text});

  final String text;

  @override
  Widget build(BuildContext context) {
    final c = _c;
    return Container(
      width: double.infinity,
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: c.pendingTint,
        borderRadius: BorderRadius.circular(LKRadius.card),
        border: Border.all(color: c.pending.withValues(alpha: 0.30), width: 1),
      ),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            ColoredBox(
              color: c.pending,
              child: const SizedBox(width: 3),
            ),
            Expanded(
              child: Padding(
                padding: const EdgeInsets.all(LKSpace.s12),
                child: Text(
                  text,
                  style: lkMonoText(
                    size: 13,
                    weight: FontWeight.w500,
                    height: 1.45,
                    color: c.pending,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

enum _PurityInputMode { photo, sample }

class ScanPage extends StatefulWidget {
  const ScanPage({
    super.key,
    required this.binId,
    required this.signature,
    this.apiHint = '',
    this.kitchenHint = '',
  });

  final String binId, signature, apiHint, kitchenHint;

  @override
  State<ScanPage> createState() => _ScanPageState();
}

class _ScanPageState extends State<ScanPage> with _AppStateRebuild {
  bool busy = false;
  bool loadingScan = false;
  _PurityInputMode _mode = _PurityInputMode.photo;
  XFile? pickedPhoto;
  Uint8List? pickedPhotoBytes;
  String? sample;
  Map<String, dynamic>? verifyResult;
  Map<String, dynamic>? pickupResult;
  Object? scanError;
  final TextEditingController _pasteQrCtrl = TextEditingController();

  DateTime? _waitStartedAt;
  Timer? _waitPollTimer;
  Timer? _waitTickTimer;
  bool _waitPollInFlight = false;

  @override
  void initState() {
    super.initState();
    appState.openScan(widget.binId, widget.signature);
    _autoConnectIfMobileAndLoad();
  }

  bool _isTrustedApiHint(Uri hintUri) {
    if ((hintUri.scheme != 'http' && hintUri.scheme != 'https') ||
        hintUri.host.isEmpty) {
      return false;
    }
    final h = hintUri.host;
    if (h == 'localhost' || h == '127.0.0.1') return true;
    if (Uri.base.host.isNotEmpty && h == Uri.base.host) return true;
    if (appState.mobilePublicHost.isNotEmpty && h == appState.mobilePublicHost) {
      return true;
    }
    final existingHost = Uri.tryParse(appState.api.baseUrl)?.host ?? '';
    if (existingHost.isNotEmpty && h == existingHost) return true;
    return false;
  }

  Future<void> _autoConnectIfMobileAndLoad() async {
    if (widget.binId != 'demo' && widget.signature.isNotEmpty) {
      final host = Uri.base.host;
      final browserIsRemote =
          host.isNotEmpty && host != 'localhost' && host != '127.0.0.1';
      final currentIsLocal = appState.api.baseUrl.isEmpty ||
          appState.api.baseUrl.contains('localhost') ||
          appState.api.baseUrl.contains('127.0.0.1');

      String? targetApi;
      if (widget.apiHint.isNotEmpty) {
        final hintUri = Uri.tryParse(widget.apiHint.trim());
        if (hintUri != null) {
          if (_isTrustedApiHint(hintUri)) {
            targetApi = hintUri.toString();
          } else if (mounted) {
            final allow = await showDialog<bool>(
              context: context,
              builder: (ctx) => AlertDialog(
                title: const Text('Connect to external API?'),
                content: Text(
                  'This QR link suggests connecting to ${hintUri.origin}. Only continue if you trust this server.',
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(ctx, false),
                    child: const Text('Cancel'),
                  ),
                  FilledButton(
                    onPressed: () => Navigator.pop(ctx, true),
                    child: const Text('Connect'),
                  ),
                ],
              ),
            );
            if (allow == true) {
              targetApi = hintUri.toString();
            }
          }
        }
      } else if (browserIsRemote && currentIsLocal) {
        targetApi = 'http://$host:8000';
      }

      if (targetApi != null &&
          (appState.api.baseUrl != targetApi || !appState.connected)) {
        await appState.configure(
          baseUrl: targetApi,
          kitchenUuid: widget.kitchenHint.isNotEmpty
              ? widget.kitchenHint
              : (appState.kitchenId.isNotEmpty
                  ? appState.kitchenId
                  : LoopKitchenState.defaultKitchenId),
          buyerUuid: appState.buyerId.isNotEmpty
              ? appState.buyerId
              : LoopKitchenState.defaultBuyerId,
        );
      }
    }
    if (mounted && widget.signature.isNotEmpty && appState.connected) {
      await _loadScan();
    }
  }

  @override
  void didUpdateWidget(covariant ScanPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.binId != widget.binId ||
        oldWidget.signature != widget.signature) {
      appState.closeScan(oldWidget.binId);
      appState.openScan(widget.binId, widget.signature);
      verifyResult = null;
      pickupResult = null;
      scanError = null;
      if (widget.signature.isNotEmpty && appState.connected) {
        _loadScan();
      }
    }
  }

  @override
  void dispose() {
    _stopWaitTimers();
    _pasteQrCtrl.dispose();
    appState.closeScan(widget.binId);
    super.dispose();
  }

  Future<void> _loadScan() async {
    if (!appState.connected || widget.signature.isEmpty) return;
    setState(() {
      loadingScan = true;
      scanError = null;
    });
    try {
      await appState.scanBin(widget.binId, widget.signature);
    } catch (e) {
      if (mounted) setState(() => scanError = asFailure(e));
    } finally {
      if (mounted) setState(() => loadingScan = false);
    }
    _syncWaitTimers();
  }

  void _syncWaitTimers() {
    if (!mounted) {
      _stopWaitTimers();
      return;
    }
    final scan = appState.scan;
    final matchesBin = (scan?['bin'] as Map?)?['id']?.toString() == widget.binId;
    final isWaiting = matchesBin &&
        scan != null &&
        (scan['action'] == 'WAIT' || scan['state'] == 'QC_PENDING');
    if (isWaiting && appState.connected && widget.signature.isNotEmpty) {
      _waitStartedAt ??= DateTime.now();
      _waitTickTimer ??= Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() {});
      });
      _waitPollTimer ??= Timer.periodic(const Duration(seconds: 3), (_) async {
        if (!mounted || !appState.connected || _waitPollInFlight) return;
        final reqBinId = widget.binId;
        final reqSig = widget.signature;
        _waitPollInFlight = true;
        try {
          final latest = await appState.scanBin(reqBinId, reqSig);
          if (!mounted || widget.binId != reqBinId || widget.signature != reqSig) {
            return;
          }
          if (latest['action'] != 'WAIT' && latest['state'] != 'QC_PENDING') {
            _stopWaitTimers();
          }
        } catch (_) {
        } finally {
          _waitPollInFlight = false;
        }
      });
    } else {
      _stopWaitTimers();
    }
  }

  void _stopWaitTimers() {
    _waitPollTimer?.cancel();
    _waitPollTimer = null;
    _waitTickTimer?.cancel();
    _waitTickTimer = null;
    _waitStartedAt = null;
  }

  List<(String, String)> _samplesFor(String c) {
    if (c == 'CITRUS_PEEL') {
      return const [
        ('citrus_clean', 'Citrus · clean'),
        ('citrus_contaminated', 'Citrus · contaminated'),
      ];
    }
    if (c == 'COFFEE_GROUNDS') {
      return const [('coffee_clean', 'Coffee · clean')];
    }
    if (c == 'USED_OIL') {
      return const [('oil_clean', 'Oil · clean')];
    }
    return const [];
  }

  Future<void> choosePhoto({bool preferCamera = false}) async {
    ImageSource? source;
    if (kIsWeb) {
      // Web camera capture via ImagePicker is unreliable across browsers.
      source = ImageSource.gallery;
    } else if (preferCamera) {
      source = ImageSource.camera;
    } else {
      source = await showModalBottomSheet<ImageSource>(
        context: context,
        builder: (c) => SafeArea(
          child: Wrap(
            children: [
              ListTile(
                leading: const Icon(Icons.camera_alt),
                title: const Text('Take a photo'),
                onTap: () => Navigator.pop(c, ImageSource.camera),
              ),
              ListTile(
                leading: const Icon(Icons.photo_library),
                title: const Text('Choose from gallery'),
                onTap: () => Navigator.pop(c, ImageSource.gallery),
              ),
            ],
          ),
        ),
      );
    }
    if (source == null) return;
    final x = await ImagePicker().pickImage(source: source, imageQuality: 85);
    if (x == null) return;
    final bytes = await x.readAsBytes();
    if (!mounted) return;
    if (bytes.length > 5 * 1024 * 1024) {
      setState(
        () => scanError = ApiFailure(
          'IMAGE_TOO_LARGE',
          'Selected image exceeds 5 MB. Please capture or choose a smaller photo.',
        ),
      );
      return;
    }
    setState(() {
      _mode = _PurityInputMode.photo;
      pickedPhoto = x;
      pickedPhotoBytes = bytes;
      sample = null;
      scanError = null;
    });
  }

  void _removePhoto() {
    setState(() {
      pickedPhoto = null;
      pickedPhotoBytes = null;
    });
  }

  Future<void> verify() async {
    if (!appState.connected || widget.signature.isEmpty) return;
    final usingSample = _mode == _PurityInputMode.sample;
    if (usingSample && sample == null) {
      setState(
        () => scanError = ApiFailure(
          'VALIDATION_ERROR',
          'Select one demo sample before submitting.',
        ),
      );
      return;
    }
    if (!usingSample && pickedPhoto == null) {
      setState(
        () => scanError = ApiFailure(
          'VALIDATION_ERROR',
          'Choose a photo before submitting.',
        ),
      );
      return;
    }

    setState(() {
      busy = true;
      scanError = null;
    });
    try {
      final bytes = usingSample
          ? null
          : (pickedPhotoBytes ?? await pickedPhoto!.readAsBytes());
      final verdict = await appState.verify(
        binId: widget.binId,
        signature: widget.signature,
        sampleId: usingSample ? sample : null,
        imageBytes: bytes,
        fileName: usingSample ? null : pickedPhoto!.name,
      );
      if (mounted) {
        setState(() => verifyResult = verdict);
        _syncWaitTimers();
      }
    } catch (e) {
      if (mounted) setState(() => scanError = asFailure(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> confirmAndPickup(Map<String, dynamic> ctx) async {
    if (!appState.connected || widget.signature.isEmpty) return;
    final confirmed = await showModalBottomSheet<bool>(
      context: context,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(LKSpace.s24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'CONFIRM IRREVERSIBLE PICKUP',
                style: lkUiText(
                  size: 11,
                  weight: FontWeight.w600,
                  letterSpacing: 0.6,
                  color: muted,
                ),
              ),
              const SizedBox(height: LKSpace.s8),
              Text(
                'Load this bin onto the collection vehicle?',
                style: lkUiText(
                  size: 19,
                  weight: FontWeight.w600,
                  color: primaryText,
                ),
              ),
              const SizedBox(height: LKSpace.s16),
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(LKSpace.s16),
                decoration: BoxDecoration(
                  color: surface2,
                  borderRadius: BorderRadius.circular(LKRadius.card),
                  border: Border.all(color: hairline),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _confirmDetailRow(
                      'Kitchen',
                      ctx['kitchen_name']?.toString() ?? '—',
                    ),
                    const SizedBox(height: LKSpace.s8),
                    _confirmDetailRow(
                      'Stop number',
                      '${ctx['stop_no'] ?? '—'}',
                    ),
                    const SizedBox(height: LKSpace.s8),
                    _confirmDetailRow('Weight', kg(ctx['weight_kg'])),
                    const SizedBox(height: LKSpace.s8),
                    _confirmDetailRow(
                      'Order ID',
                      ctx['order_id']?.toString() ?? '—',
                    ),
                  ],
                ),
              ),
              const SizedBox(height: LKSpace.s24),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => Navigator.pop(sheetContext, false),
                      child: const Text('Cancel'),
                    ),
                  ),
                  const SizedBox(width: LKSpace.s12),
                  Expanded(
                    child: FilledButton(
                      onPressed: () => Navigator.pop(sheetContext, true),
                      child: const Text('Confirm pickup'),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    if (confirmed != true) return;

    setState(() {
      busy = true;
      scanError = null;
    });
    try {
      final r = await appState.pickup(widget.binId, widget.signature);
      if (mounted) setState(() => pickupResult = r);
      try {
        await appState.scanBin(widget.binId, widget.signature);
      } catch (e) {
        if (mounted) setState(() => scanError = asFailure(e));
      }
    } catch (e) {
      if (mounted) setState(() => scanError = asFailure(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget _confirmDetailRow(String label, String value) => Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(label, style: lkUiText(size: 13, color: muted)),
          const SizedBox(width: LKSpace.s12),
          Flexible(
            child: Text(
              value,
              textAlign: TextAlign.right,
              overflow: TextOverflow.ellipsis,
              style: lkMonoText(
                size: 13,
                weight: FontWeight.w600,
                color: primaryText,
              ),
            ),
          ),
        ],
      );

  String _elapsedWaitLabel() {
    final started = _waitStartedAt;
    if (started == null) return '0s elapsed';
    final secs = DateTime.now().difference(started).inSeconds;
    if (secs < 60) return '${secs}s elapsed';
    final mins = secs ~/ 60;
    final rem = secs % 60;
    return '${mins}m ${rem}s elapsed';
  }

  String? _knownVerdictSourceForBin() {
    if (verifyResult?['source'] != null) {
      return verifyResult!['source']?.toString();
    }
    final fromEvent = appState.verdictSourceByBin[widget.binId];
    if (fromEvent != null) return fromEvent;
    for (final b in appState.bins) {
      if (b['id']?.toString() == widget.binId && b['verdict_source'] != null) {
        return b['verdict_source']?.toString();
      }
    }
    return null;
  }

  Widget _actionCard({
    required String actionKey,
    required String title,
    required String subtitle,
    required Widget child,
  }) {
    final stateColor = _c.forState(actionKey).color;
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: surface1,
        borderRadius: BorderRadius.circular(LKRadius.card),
        border: Border.all(color: hairline, width: 1),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ColoredBox(
            color: stateColor,
            child: const SizedBox(height: 2),
          ),
          Padding(
            padding: const EdgeInsets.all(LKSpace.s24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: lkUiText(
                    size: 19,
                    weight: FontWeight.w600,
                    letterSpacing: -0.3,
                    color: primaryText,
                  ),
                ),
                const SizedBox(height: LKSpace.s4),
                Text(
                  subtitle,
                  style: lkUiText(
                    size: 13,
                    height: 1.5,
                    color: muted,
                  ),
                ),
                const SizedBox(height: LKSpace.s16),
                child,
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _fullWidthPrimaryButton({
    required VoidCallback? onPressed,
    required String label,
    IconData? icon,
  }) =>
      _PressScale(
        child: SizedBox(
          width: double.infinity,
          height: 48,
          child: FilledButton(
            style: FilledButton.styleFrom(
              minimumSize: const Size(double.infinity, 48),
              maximumSize: const Size(double.infinity, 48),
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(LKRadius.card),
              ),
            ),
            onPressed: onPressed,
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (icon != null) ...[
                  Icon(icon, size: 18),
                  const SizedBox(width: LKSpace.s8),
                ],
                Text(
                  label,
                  style: lkUiText(
                    size: 14,
                    weight: FontWeight.w600,
                    color: onPressed == null ? muted : _c.onBrand,
                  ),
                ),
              ],
            ),
          ),
        ),
      );

  Widget _buildModeOption({
    required String label,
    required IconData icon,
    required bool active,
    required VoidCallback onTap,
  }) =>
      Expanded(
        child: GestureDetector(
          onTap: onTap,
          child: MouseRegion(
            cursor: SystemMouseCursors.click,
            child: Container(
              padding: const EdgeInsets.symmetric(
                horizontal: LKSpace.s12,
                vertical: LKSpace.s12,
              ),
              decoration: BoxDecoration(
                color: active ? accentSurface : surface2,
                borderRadius: BorderRadius.circular(LKRadius.card),
                border: Border.all(
                  color: active ? brand : hairline,
                  width: active ? 1.5 : 1,
                ),
              ),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(
                    icon,
                    size: 16,
                    color: active ? accentText : muted,
                  ),
                  const SizedBox(width: LKSpace.s8),
                  Flexible(
                    child: Text(
                      label,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: lkUiText(
                        size: 13,
                        weight: active ? FontWeight.w600 : FontWeight.w500,
                        color: active ? accentText : inkMuted,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final matchesBin =
        (appState.scan?['bin'] as Map?)?['id']?.toString() == widget.binId;
    final scan = matchesBin ? (appState.scan ?? {}) : <String, dynamic>{};
    final bin = scan['bin'] is Map
        ? Map<String, dynamic>.from(scan['bin'])
        : <String, dynamic>{};
    final action = scan['action']?.toString() ?? '';
    final ctx = scan['context'] is Map
        ? Map<String, dynamic>.from(scan['context'])
        : <String, dynamic>{};
    final state = scan['state']?.toString() ?? '—';
    final c = bin['category']?.toString() ?? '';
    final statePalette = _c.forState(state);
    final weightVal = ctx['predicted_kg'] ?? ctx['weight_kg'] ?? bin['weight_kg'];

    if (action == 'WAIT' || state == 'QC_PENDING') {
      _waitStartedAt ??= DateTime.now();
    }

    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 680),
        child: ListView(
          padding: const EdgeInsets.all(LKSpace.s16),
          children: [
            Container(
              padding: const EdgeInsets.all(LKSpace.s24),
              decoration: BoxDecoration(
                color: surface1,
                borderRadius: BorderRadius.circular(LKRadius.modal),
                border: Border.all(color: hairline, width: 1),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'STATE-AWARE BIN SCAN',
                    style: lkUiText(
                      size: 11,
                      weight: FontWeight.w600,
                      letterSpacing: 0.6,
                      height: 1.2,
                      color: muted,
                    ),
                  ),
                  const SizedBox(height: LKSpace.s8),
                  Row(
                    children: [
                      if (c.isNotEmpty) ...[
                        _CategoryDot(category: c, size: 10),
                        const SizedBox(width: LKSpace.s8),
                      ],
                      Expanded(
                        child: Text(
                          '${bin['label'] ?? 'Bin'} · ${c.isEmpty ? 'Awaiting scan' : categoryName(c)}',
                          style: lkUiText(
                            size: 24,
                            weight: FontWeight.w600,
                            letterSpacing: -0.5,
                            height: 1.2,
                            color: primaryText,
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: LKSpace.s8),
                  Text(
                    scan['message']?.toString() ??
                        (appState.connected
                            ? (widget.signature.isEmpty
                                ? 'Missing signed QR token.'
                                : 'Loading signed scan…')
                            : 'Connect the backend and open a valid QR link.'),
                    style: lkUiText(
                      size: 14,
                      height: 1.55,
                      color: inkMuted,
                    ),
                  ),
                  const SizedBox(height: LKSpace.s16),
                  Divider(height: 1, thickness: 1, color: hairline),
                  const SizedBox(height: LKSpace.s12),
                  Wrap(
                    spacing: LKSpace.s24,
                    runSpacing: LKSpace.s8,
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      Text(
                        'STATE · $state',
                        style: lkMonoText(
                          size: 14,
                          weight: FontWeight.w600,
                          letterSpacing: 0.4,
                          color: statePalette.color,
                        ),
                      ),
                      Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(
                            'WEIGHT · ',
                            style: lkMonoText(
                              size: 13,
                              weight: FontWeight.w500,
                              color: muted,
                            ),
                          ),
                          NumText(
                            kg(weightVal),
                            size: 14,
                            weight: FontWeight.w600,
                            color: primaryText,
                          ),
                        ],
                      ),
                    ],
                  ),
                ],
              ),
            ),
            const SizedBox(height: LKSpace.s16),
            if (scanError != null) ...[
              ErrorNotice(
                scanError!,
                state: appState,
                onRetry: _loadScan,
                onReloadBin: _loadScan,
                onRetakePhoto: () => choosePhoto(preferCamera: !kIsWeb),
                onChoosePhoto: () => choosePhoto(preferCamera: false),
              ),
              const SizedBox(height: LKSpace.s16),
            ],
            if (widget.binId == 'demo') ...[
              Panel(
                title: 'Bin picker · select a bin to scan',
                subtitle: appState.connected
                    ? 'Tap any bin to open its signed QR link for AI purity verification (Step 2) or driver pickup (Step 4).'
                    : 'Connect the backend first to load your kitchen bins.',
                child: !appState.connected
                    ? const EmptyConnect(label: 'signed bin QR links')
                    : Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          if (appState.bins.isEmpty)
                            Text(
                              'No bins loaded for this kitchen.',
                              style: lkUiText(size: 13, color: muted),
                            )
                          else
                            Wrap(
                              spacing: LKSpace.s12,
                              runSpacing: LKSpace.s12,
                              children: [
                                for (final b in appState.bins)
                                  Builder(
                                    builder: (context) {
                                      final qr = b['qr_url']?.toString() ?? '';
                                      final loc = LoopKitchenState.extractScanLocation(qr);
                                      final st = b['state']?.toString() ?? '—';
                                      return InkWell(
                                        onTap: loc == null ? null : () => context.push(loc),
                                        borderRadius: BorderRadius.circular(LKRadius.card),
                                        child: Container(
                                          width: 280,
                                          padding: const EdgeInsets.all(LKSpace.s12),
                                          decoration: BoxDecoration(
                                            color: surface2,
                                            borderRadius: BorderRadius.circular(LKRadius.card),
                                            border: Border.all(
                                              color: (st == 'FILLING' || st == 'CONTAMINATED_LOCKED' || st == 'LOCKED_IN_POOL')
                                                  ? brand.withValues(alpha: 0.45)
                                                  : hairline,
                                            ),
                                          ),
                                          child: Column(
                                            crossAxisAlignment: CrossAxisAlignment.start,
                                            children: [
                                              Row(
                                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                                children: [
                                                  Text(
                                                    '${b['label'] ?? 'Bin'}',
                                                    style: lkMonoText(size: 14, weight: FontWeight.w600, color: primaryText),
                                                  ),
                                                  _StatePill(text: st),
                                                ],
                                              ),
                                              const SizedBox(height: LKSpace.s4),
                                              Text(
                                                '${categoryName(b['category'])} · ${kg(b['weight_kg'])}',
                                                style: lkUiText(size: 12, color: inkMuted),
                                              ),
                                              const SizedBox(height: LKSpace.s8),
                                              Row(
                                                children: [
                                                  Icon(Icons.qr_code_scanner, size: 15, color: brand),
                                                  const SizedBox(width: 6),
                                                  Text(
                                                    st == 'LOCKED_IN_POOL'
                                                        ? 'Open Driver Pickup'
                                                        : (st == 'FILLING' || st == 'CONTAMINATED_LOCKED'
                                                            ? 'Run AI Purity Check'
                                                            : 'Open Signed QR'),
                                                    style: lkUiText(size: 12, weight: FontWeight.w600, color: brand),
                                                  ),
                                                ],
                                              ),
                                            ],
                                          ),
                                        ),
                                      );
                                    },
                                  ),
                              ],
                            ),
                          const SizedBox(height: LKSpace.s16),
                          Row(
                            children: [
                              Expanded(
                                child: TextField(
                                  controller: _pasteQrCtrl,
                                  style: lkMonoText(size: 12, color: primaryText),
                                  decoration: const InputDecoration(
                                    labelText: 'Or paste a scanned QR URL (/scan/...)',
                                    hintText: 'http://.../scan/...?sig=...',
                                  ),
                                ),
                              ),
                              const SizedBox(width: LKSpace.s8),
                              OutlinedButton(
                                onPressed: () {
                                  final loc = LoopKitchenState.extractScanLocation(_pasteQrCtrl.text);
                                  if (loc == null) {
                                    _snack(context, 'Paste a valid signed /scan/{bin_id}?sig=... URL.');
                                    return;
                                  }
                                  context.push(loc);
                                },
                                child: const Text('Open'),
                              ),
                            ],
                          ),
                        ],
                      ),
              ),
            ] else if (!appState.connected)
              ErrorNotice(
                ApiFailure(
                  'NOT_CONFIGURED',
                  'Scan actions are unavailable until a backend is connected.',
                ),
                state: appState,
              )
            else if (widget.signature.isEmpty)
              ErrorNotice(
                ApiFailure(
                  'INVALID_QR_SIGNATURE',
                  'Missing sig query parameter.',
                ),
                state: appState,
              )
            else if (loadingScan && scan.isEmpty)
              const SkeletonRows(rows: 2, rowHeight: 96)
            else if (action == 'UPLOAD_PHOTO')
              _actionCard(
                actionKey: 'UPLOAD_PHOTO',
                title: 'Purity check',
                subtitle:
                    'Choose either a real photo or a category-matched demo sample — never both.',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    if (state == 'CONTAMINATED_LOCKED' &&
                        (ctx['fix_hint'] != null ||
                            ctx['contaminants'] != null)) ...[
                      VerdictCard(
                        data: {
                          'approved': false,
                          'purity_score': ctx['purity_score'],
                          'contaminants': ctx['contaminants'],
                          'fix_hint': ctx['fix_hint'],
                          'source': _knownVerdictSourceForBin(),
                        },
                      ),
                      const SizedBox(height: LKSpace.s16),
                    ],
                    Row(
                      children: [
                        _buildModeOption(
                          label: 'Take or upload a photo',
                          icon: kIsWeb
                              ? Icons.upload_file_outlined
                              : Icons.camera_alt_outlined,
                          active: _mode == _PurityInputMode.photo,
                          onTap: () => setState(() {
                            _mode = _PurityInputMode.photo;
                            sample = null;
                          }),
                        ),
                        const SizedBox(width: LKSpace.s8),
                        _buildModeOption(
                          label: 'Use a demo sample',
                          icon: Icons.science_outlined,
                          active: _mode == _PurityInputMode.sample,
                          onTap: () => setState(() {
                            _mode = _PurityInputMode.sample;
                            pickedPhoto = null;
                            pickedPhotoBytes = null;
                          }),
                        ),
                      ],
                    ),
                    const SizedBox(height: LKSpace.s16),
                    if (_mode == _PurityInputMode.photo) ...[
                      if (pickedPhoto != null && pickedPhotoBytes != null)
                        Container(
                          padding: const EdgeInsets.all(LKSpace.s12),
                          decoration: BoxDecoration(
                            color: surface2,
                            borderRadius: BorderRadius.circular(LKRadius.card),
                            border: Border.all(color: hairlineStrong),
                          ),
                          child: Row(
                            children: [
                              ClipRRect(
                                borderRadius:
                                    BorderRadius.circular(LKRadius.chip),
                                child: Image.memory(
                                  pickedPhotoBytes!,
                                  width: 64,
                                  height: 64,
                                  fit: BoxFit.cover,
                                  errorBuilder: (_, __, ___) => Container(
                                    width: 64,
                                    height: 64,
                                    color: surface3,
                                    child: Icon(
                                      Icons.image_outlined,
                                      color: muted,
                                    ),
                                  ),
                                ),
                              ),
                              const SizedBox(width: LKSpace.s12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      pickedPhoto!.name,
                                      maxLines: 1,
                                      overflow: TextOverflow.ellipsis,
                                      style: lkMonoText(
                                        size: 13,
                                        weight: FontWeight.w600,
                                        color: primaryText,
                                      ),
                                    ),
                                    const SizedBox(height: 2),
                                    Text(
                                      'Ready to upload',
                                      style: lkUiText(size: 12, color: muted),
                                    ),
                                  ],
                                ),
                              ),
                              TextButton.icon(
                                onPressed: busy ? null : _removePhoto,
                                icon: const Icon(Icons.close, size: 15),
                                label: const Text('Remove'),
                              ),
                            ],
                          ),
                        )
                      else
                        GestureDetector(
                          onTap: busy ? null : choosePhoto,
                          child: MouseRegion(
                            cursor: SystemMouseCursors.click,
                            child: Container(
                              width: double.infinity,
                              padding: const EdgeInsets.all(LKSpace.s16),
                              decoration: BoxDecoration(
                                color: surface2,
                                borderRadius:
                                    BorderRadius.circular(LKRadius.card),
                                border: Border.all(color: hairlineStrong),
                              ),
                              child: Row(
                                children: [
                                  Icon(
                                    kIsWeb
                                        ? Icons.photo_library_outlined
                                        : Icons.camera_alt_outlined,
                                    size: 18,
                                    color: inkMuted,
                                  ),
                                  const SizedBox(width: LKSpace.s12),
                                  Expanded(
                                    child: Text(
                                      kIsWeb
                                          ? 'Take photo or choose image'
                                          : 'Take or upload a photo',
                                      style: lkUiText(
                                        size: 14,
                                        weight: FontWeight.w500,
                                        color: primaryText,
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                    ] else ...[
                      Wrap(
                        spacing: LKSpace.s8,
                        runSpacing: LKSpace.s8,
                        children: _samplesFor(c)
                            .map(
                              (s) => ChoiceChip(
                                label: Text(s.$2),
                                selected: sample == s.$1,
                                onSelected: (_) => setState(() {
                                  sample = s.$1;
                                  pickedPhoto = null;
                                  pickedPhotoBytes = null;
                                }),
                              ),
                            )
                            .toList(),
                      ),
                    ],
                    const SizedBox(height: LKSpace.s16),
                    _fullWidthPrimaryButton(
                      onPressed: (busy || appState.rateLimited) ? null : verify,
                      label: busy
                          ? 'Checking purity…'
                          : (appState.rateLimited
                              ? 'Retry in ${appState.rateLimitSecondsLeft}s'
                              : 'Submit for purity check'),
                    ),
                    if (verifyResult != null) ...[
                      const SizedBox(height: LKSpace.s16),
                      VerdictCard(data: verifyResult!),
                      if (verifyResult!['approved'] == true) ...[
                        const SizedBox(height: LKSpace.s12),
                        _fullWidthPrimaryButton(
                          onPressed: () => context.go('/buyer'),
                          icon: Icons.shopping_bag_outlined,
                          label: 'Next: Go to Buyer Marketplace (Step 3)',
                        ),
                      ],
                    ],
                  ],
                ),
              )
            else if (action == 'CONFIRM_PICKUP')
              _actionCard(
                actionKey: 'CONFIRM_PICKUP',
                title: 'Driver pickup',
                subtitle:
                    'Assigned to a buyer order. Review stop details before confirming pickup.',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      padding: const EdgeInsets.all(LKSpace.s16),
                      decoration: BoxDecoration(
                        color: surface2,
                        borderRadius: BorderRadius.circular(LKRadius.card),
                        border: Border.all(color: hairline),
                      ),
                      child: Row(
                        children: [
                          Icon(
                            Icons.local_shipping_outlined,
                            size: 19,
                            color: muted,
                          ),
                          const SizedBox(width: LKSpace.s12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  ctx['kitchen_name']?.toString() ??
                                      'Kitchen stop',
                                  style: lkUiText(
                                    size: 15,
                                    weight: FontWeight.w600,
                                    color: primaryText,
                                  ),
                                ),
                                const SizedBox(height: LKSpace.s4),
                                Text(
                                  'Stop ${ctx['stop_no'] ?? '—'} · ${kg(ctx['weight_kg'])} · order ${ctx['order_id'] ?? '—'}',
                                  style: lkMonoText(
                                    size: 13,
                                    color: inkMuted,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: LKSpace.s16),
                    _fullWidthPrimaryButton(
                      onPressed: (busy || appState.rateLimited)
                          ? null
                          : () => confirmAndPickup(ctx),
                      icon: Icons.check,
                      label: busy
                          ? 'Confirming…'
                          : (appState.rateLimited
                              ? 'Retry in ${appState.rateLimitSecondsLeft}s'
                              : 'Confirm pickup'),
                    ),
                  ],
                ),
              )
            else if (action == 'VIEW_STATUS')
              _actionCard(
                actionKey: 'VIEW_STATUS',
                title: 'Verified status',
                subtitle: 'Listed in the buyer pool.',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    VerdictCard(
                      data: {
                        'approved': true,
                        'purity_score':
                            verifyResult?['purity_score'] ?? ctx['purity_score'],
                        'grade': verifyResult?['grade'] ?? ctx['grade'],
                        'contaminants': verifyResult?['contaminants'] ?? const [],
                        'source': _knownVerdictSourceForBin(),
                      },
                    ),
                    const SizedBox(height: LKSpace.s16),
                    _fullWidthPrimaryButton(
                      onPressed: () => context.go('/buyer'),
                      icon: Icons.shopping_bag_outlined,
                      label: 'View buyer marketplace',
                    ),
                  ],
                ),
              )
            else if (action == 'WAIT')
              _actionCard(
                actionKey: 'WAIT',
                title: 'Verification in progress',
                subtitle: 'Waiting for the backend verdict · ${_elapsedWaitLabel()}',
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    ClipRRect(
                      borderRadius: BorderRadius.circular(LKRadius.pill),
                      child: LinearProgressIndicator(
                        minHeight: 4,
                        backgroundColor: surface3,
                        color: _c.pending,
                      ),
                    ),
                    const SizedBox(height: LKSpace.s12),
                    Text(
                      'The server sweeps stuck verifications automatically.',
                      style: lkUiText(size: 13, color: inkMuted),
                    ),
                  ],
                ),
              )
            else if (scan.isNotEmpty)
              _actionCard(
                actionKey: state,
                title: 'Scan status',
                subtitle: scan['message']?.toString() ??
                    'No action is available for this bin.',
                child: _StatePill(text: state),
              ),
            if (pickupResult != null) ...[
              const SizedBox(height: LKSpace.s16),
              Container(
                padding: const EdgeInsets.all(LKSpace.s16),
                decoration: BoxDecoration(
                  color: pickupResult!['out_of_sequence'] == true
                      ? _c.pendingTint
                      : _c.verifiedTint,
                  borderRadius: BorderRadius.circular(LKRadius.card),
                  border: Border.all(
                    color: (pickupResult!['out_of_sequence'] == true
                            ? _c.pending
                            : _c.verified)
                        .withValues(alpha: 0.35),
                  ),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Pickup confirmed · ${pickupResult!['remaining_stops'] ?? 0} stops remaining',
                      style: lkUiText(
                        size: 14,
                        weight: FontWeight.w600,
                        color: primaryText,
                      ),
                    ),
                    if (pickupResult!['out_of_sequence'] == true) ...[
                      const SizedBox(height: LKSpace.s4),
                      Text(
                        'Out of advised sequence — pickup recorded regardless.',
                        style: lkMonoText(size: 12, color: _c.pending),
                      ),
                    ],
                    const SizedBox(height: LKSpace.s12),
                    Wrap(
                      spacing: LKSpace.s8,
                      runSpacing: LKSpace.s8,
                      children: [
                        if ((pickupResult!['remaining_stops'] ?? 0) == 0)
                          FilledButton.icon(
                            onPressed: () => context.go('/impact'),
                            icon: const Icon(Icons.query_stats, size: 16),
                            label: const Text('Step 5: View Earnings & ESG Proof'),
                          ),
                        OutlinedButton.icon(
                          onPressed: () => context.go(
                            '/orders/${pickupResult!['order_id'] ?? appState.activeOrderId ?? 'demo'}',
                          ),
                          icon: const Icon(Icons.local_shipping_outlined, size: 16),
                          label: const Text('Back to Order & Route'),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: LKSpace.s16),
            Text(
              'Signed QR value is used only for API requests and is never displayed.',
              style: lkUiText(
                size: 11,
                weight: FontWeight.w500,
                letterSpacing: 0.3,
                height: 1.4,
                color: muted,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class VerdictCard extends StatelessWidget {
  const VerdictCard({super.key, required this.data});

  final Map<String, dynamic> data;

  @override
  Widget build(BuildContext context) {
    final approved = data['approved'] == true;
    final stateColor = approved ? _c.verified : _c.error;
    final rawScore = toNum(data['purity_score'])?.toDouble();
    final barFraction =
        rawScore == null ? 0.0 : (rawScore / 100.0).clamp(0.0, 1.0);
    final contaminants = (data['contaminants'] is List)
        ? (data['contaminants'] as List).map((e) => e.toString()).toList()
        : const <String>[];
    final sourceLabel = verdictSourceLabel(data['source']);
    final fixHint = data['fix_hint']?.toString();

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(LKSpace.s16),
      decoration: BoxDecoration(
        color: surface1,
        borderRadius: BorderRadius.circular(LKRadius.card),
        border: Border.all(
          color: stateColor.withValues(alpha: 0.35),
          width: 1,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  approved ? 'VERIFIED PURE' : 'CONTAMINATION FOUND',
                  style: lkUiText(
                    size: 26,
                    weight: FontWeight.w600,
                    letterSpacing: -0.6,
                    height: 1.15,
                    color: stateColor,
                  ),
                ),
              ),
              if (sourceLabel != null)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: LKSpace.s8,
                    vertical: LKSpace.s4,
                  ),
                  decoration: BoxDecoration(
                    color: surface2,
                    borderRadius: BorderRadius.circular(LKRadius.chip),
                    border: Border.all(color: hairlineStrong),
                  ),
                  child: Text(
                    sourceLabel,
                    style: lkMonoText(
                      size: 11,
                      weight: FontWeight.w600,
                      color: inkMuted,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: LKSpace.s12),
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              NumText(
                rawScore != null ? '${fixed2(rawScore)}%' : '—',
                size: 40,
                weight: FontWeight.w600,
                color: primaryText,
              ),
              const SizedBox(width: LKSpace.s12),
              Text(
                '${data['grade'] ?? 'No grade'}',
                style: lkMonoText(
                  size: 14,
                  weight: FontWeight.w600,
                  color: inkMuted,
                ),
              ),
            ],
          ),
          const SizedBox(height: LKSpace.s12),
          Container(
            width: double.infinity,
            height: 6,
            decoration: BoxDecoration(
              color: surface3,
              borderRadius: BorderRadius.circular(LKRadius.pill),
            ),
            child: FractionallySizedBox(
              alignment: Alignment.centerLeft,
              widthFactor: barFraction,
              child: Container(
                decoration: BoxDecoration(
                  color: stateColor,
                  borderRadius: BorderRadius.circular(LKRadius.pill),
                ),
              ),
            ),
          ),
          if (contaminants.isNotEmpty) ...[
            const SizedBox(height: LKSpace.s12),
            Wrap(
              spacing: LKSpace.s8,
              runSpacing: LKSpace.s4,
              children: [
                for (final item in contaminants)
                  Chip(
                    backgroundColor: _c.errorTint,
                    side: BorderSide(
                      color: _c.error.withValues(alpha: 0.35),
                    ),
                    label: Text(
                      item,
                      style: lkMonoText(size: 11, color: _c.error),
                    ),
                  ),
              ],
            ),
          ],
          if (fixHint != null && fixHint.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: LKSpace.s12),
              child: Container(
                width: double.infinity,
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  color: _c.errorTint,
                  borderRadius: BorderRadius.circular(LKRadius.chip),
                  border: Border.all(
                    color: _c.error.withValues(alpha: 0.35),
                    width: 1,
                  ),
                ),
                child: IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      ColoredBox(
                        color: _c.error,
                        child: const SizedBox(width: 3),
                      ),
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.all(LKSpace.s12),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'NEXT ACTION',
                                style: lkUiText(
                                  size: 10,
                                  weight: FontWeight.w600,
                                  letterSpacing: 0.6,
                                  color: _c.error,
                                ),
                              ),
                              const SizedBox(height: 2),
                              Text(
                                fixHint,
                                style: lkUiText(
                                  size: 13,
                                  weight: FontWeight.w500,
                                  height: 1.5,
                                  color: primaryText,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class OrderPage extends StatefulWidget {
  const OrderPage({super.key, required this.orderId});

  final String orderId;

  @override
  State<OrderPage> createState() => _OrderPageState();
}

class _OrderPageState extends State<OrderPage> with _AppStateRebuild {
  Object? error;
  bool fetching = false;
  String? busyStopBinId;

  Future<void> _openStopScan(String kitchenUuid, String binUuid) async {
    if (kitchenUuid.isEmpty || binUuid.isEmpty) return;
    setState(() => busyStopBinId = binUuid);
    try {
      final loc = await appState.fetchSignedScanRouteForBin(
        kitchenUuid: kitchenUuid,
        binUuid: binUuid,
      );
      if (!mounted) return;
      if (loc == null) {
        _snack(context, 'Signed QR URL not found for this stop.');
        return;
      }
      context.push(loc);
    } catch (e) {
      if (mounted) _snack(context, asFailure(e).message);
    } finally {
      if (mounted) setState(() => busyStopBinId = null);
    }
  }

  Future<void> _showStopQrModal(
    String kitchenUuid,
    String binUuid,
    String titleLabel,
  ) async {
    if (kitchenUuid.isEmpty || binUuid.isEmpty) return;
    setState(() => busyStopBinId = binUuid);
    try {
      final loc = await appState.fetchSignedScanRouteForBin(
        kitchenUuid: kitchenUuid,
        binUuid: binUuid,
      );
      if (!mounted) return;
      if (loc == null) {
        _snack(context, 'Signed QR URL not found for this stop.');
        return;
      }
      final origin = Uri(
        scheme: Uri.base.scheme.isNotEmpty ? Uri.base.scheme : 'http',
        host: Uri.base.host.isNotEmpty ? Uri.base.host : 'localhost',
        port: (Uri.base.hasPort && Uri.base.port != 80 && Uri.base.port != 443)
            ? Uri.base.port
            : null,
      ).toString();
      _openMobileQrModal(
        context,
        rawQrUrl: '$origin$loc',
        titleLabel: titleLabel,
      );
    } catch (e) {
      if (mounted) _snack(context, asFailure(e).message);
    } finally {
      if (mounted) setState(() => busyStopBinId = null);
    }
  }

  @override
  void initState() {
    super.initState();
    appState.addListener(_maybeLoadOnConnect);
    _load();
  }

  @override
  void dispose() {
    appState.removeListener(_maybeLoadOnConnect);
    super.dispose();
  }

  void _maybeLoadOnConnect() {
    if (!mounted || !appState.connected || widget.orderId == 'demo' || fetching) {
      return;
    }
    final o = appState.order;
    final currentLoadedId =
        (o?['order'] as Map?)?['id']?.toString() ?? o?['id']?.toString();
    if (currentLoadedId != widget.orderId && error == null) {
      _load();
    }
  }

  @override
  void didUpdateWidget(covariant OrderPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.orderId != widget.orderId) {
      _load();
    }
  }

  Future<void> _load() async {
    if (!appState.connected || widget.orderId == 'demo') return;
    setState(() {
      fetching = true;
      error = null;
    });
    try {
      await appState.refreshOrder(widget.orderId);
    } catch (e) {
      if (mounted) setState(() => error = asFailure(e));
    } finally {
      if (mounted) setState(() => fetching = false);
    }
  }

  Widget _buildDataGrid(
    List<({String label, String value})> cells,
    double maxWidth,
  ) {
    final cols = maxWidth >= 860 ? 4 : (maxWidth >= 560 ? 2 : 1);
    final rowCount = (cells.length / cols).ceil();
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: surface1,
        borderRadius: BorderRadius.circular(LKRadius.card),
        border: Border.all(color: hairline, width: 1),
      ),
      child: Column(
        children: [
          for (var r = 0; r < rowCount; r++) ...[
            if (r > 0) Divider(height: 1, thickness: 1, color: hairline),
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var c = 0; c < cols; c++) ...[
                    if (c > 0)
                      VerticalDivider(width: 1, thickness: 1, color: hairline),
                    Expanded(
                      child: r * cols + c < cells.length
                          ? Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: LKSpace.s16,
                                vertical: LKSpace.s12,
                              ),
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                mainAxisAlignment: MainAxisAlignment.center,
                                children: [
                                  Text(
                                    cells[r * cols + c].label.toUpperCase(),
                                    style: lkUiText(
                                      size: 11,
                                      weight: FontWeight.w600,
                                      letterSpacing: 0.6,
                                      height: 1.2,
                                      color: muted,
                                    ),
                                  ),
                                  const SizedBox(height: LKSpace.s4),
                                  NumText(
                                    cells[r * cols + c].value,
                                    size: 16,
                                    weight: FontWeight.w600,
                                    color: primaryText,
                                  ),
                                ],
                              ),
                            )
                          : const SizedBox.shrink(),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  List<Map<String, dynamic>> _mergedStops(
    Map<String, dynamic> orderDetail,
    Map<String, dynamic> routeDetail,
  ) {
    final breakdown = (orderDetail['breakdown'] as List? ?? const [])
        .whereType<Map>()
        .map(Map<String, dynamic>.from)
        .toList();
    final routeStops = (routeDetail['stops'] as List? ?? const [])
        .whereType<Map>()
        .map(Map<String, dynamic>.from)
        .toList();

    if (routeStops.isEmpty) return breakdown;

    final breakdownByBin = <String, Map<String, dynamic>>{
      for (final b in breakdown)
        if (b['bin_id'] != null) b['bin_id'].toString(): b,
    };

    return [
      for (final rs in routeStops)
        {
          ...?breakdownByBin[rs['bin_id']?.toString() ?? ''],
          ...rs,
          'payout_inr':
              breakdownByBin[rs['bin_id']?.toString() ?? '']?['payout_inr'] ??
                  rs['payout_inr'],
          'out_of_sequence': breakdownByBin[rs['bin_id']?.toString() ?? '']
                  ?['out_of_sequence'] ??
              rs['out_of_sequence'] ??
              false,
          'picked_up_at': rs['picked_up_at'] ??
              breakdownByBin[rs['bin_id']?.toString() ?? '']?['picked_up_at'],
        },
    ];
  }

  @override
  Widget build(BuildContext context) {
    if (!appState.connected) {
      return PageFrame(
        eyebrow: 'Orders & routes',
        title: 'Collection orders.',
        subtitle: 'Connect the backend to load pooled orders and routes.',
        child: Column(
          children: const [
            EmptyConnect(label: 'pooled order details and route geometry'),
            SizedBox(height: LKSpace.s24),
            _RecentOrdersCard(),
          ],
        ),
      );
    }

    if (widget.orderId == 'demo') {
      return PageFrame(
        eyebrow: 'Orders & routes',
        title: 'Select or create an order.',
        subtitle:
            'Place an order in the buyer marketplace or reopen one visited in this session.',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const _RecentOrdersCard(),
            const SizedBox(height: LKSpace.s16),
            OutlinedButton.icon(
              onPressed: () => context.go('/buyer'),
              icon: const Icon(Icons.shopping_bag_outlined, size: 16),
              label: const Text('Go to buyer marketplace'),
            ),
          ],
        ),
      );
    }

    if (error != null) {
      return PageFrame(
        eyebrow: 'Order',
        title: 'Order unavailable',
        subtitle: 'Refresh or return to the buyer marketplace.',
        child: Column(
          children: [
            ErrorNotice(
              error!,
              state: appState,
              onRetry: _load,
            ),
            const SizedBox(height: LKSpace.s24),
            const _RecentOrdersCard(),
          ],
        ),
      );
    }

    final o = appState.order;
    final r = appState.route;
    final currentLoadedId =
        (o?['order'] as Map?)?['id']?.toString() ?? o?['id']?.toString();
    final hasMatchingOrder =
        o != null && r != null && currentLoadedId == widget.orderId;

    if (!hasMatchingOrder) {
      return PageFrame(
        eyebrow: 'Order tracking',
        title: 'Loading order…',
        subtitle: 'Fetching authoritative order details and route geometry.',
        child: const Column(
          children: [
            SkeletonRows(rows: 2, rowHeight: 68),
            SizedBox(height: LKSpace.s24),
            SkeletonRows(rows: 1, rowHeight: 220),
            SizedBox(height: LKSpace.s16),
            SkeletonRows(rows: 3, rowHeight: 64),
          ],
        ),
      );
    }

    final order =
        o['order'] is Map ? Map<String, dynamic>.from(o['order']) : o;
    final totals = o['totals'] is Map
        ? Map<String, dynamic>.from(o['totals'])
        : <String, dynamic>{};
    final telemetry = o['engine_telemetry'] is Map
        ? Map<String, dynamic>.from(o['engine_telemetry'])
        : <String, dynamic>{};
    final stops = _mergedStops(o, r);
    final geometry = r['geometry'] is Map
        ? Map<String, dynamic>.from(r['geometry'])
        : (o['route'] is Map && (o['route'] as Map)['geometry'] is Map
            ? Map<String, dynamic>.from((o['route'] as Map)['geometry'])
            : null);

    final rawCat = order['category']?.toString() ?? '';
    final statusStr = order['status']?.toString() ?? '—';
    final collectedCount =
        stops.where((s) => s['picked_up_at'] != null).length;

    final summaryCells = <({String label, String value})>[
      (label: 'Requested', value: kg(order['required_kg'])),
      (label: 'Pooled', value: kg(order['pooled_kg'])),
      (
        label: 'Buyer price',
        value: totals['buyer_price_per_kg'] != null
            ? '${money(totals['buyer_price_per_kg'])}/kg'
            : '—',
      ),
      (
        label: 'Kitchen rate',
        value: totals['kitchen_payout_per_kg'] != null
            ? '${money(totals['kitchen_payout_per_kg'])}/kg'
            : '—',
      ),
      (label: 'Buyer total', value: money(totals['buyer_total_inr'])),
      (
        label: 'Kitchen payout',
        value: money(totals['kitchen_payout_total_inr']),
      ),
      (label: 'Platform margin', value: money(totals['platform_margin_inr'])),
      (label: 'Stops', value: '${order['bin_count'] ?? stops.length}'),
    ];

    final engineCards = <({String label, String value, String caption, IconData icon})>[
      (
        label: 'Bins considered',
        value: '${telemetry['bins_considered'] ?? '—'}',
        caption: 'Candidate verified bins',
        icon: Icons.filter_alt_outlined,
      ),
      (
        label: 'Bins locked',
        value: '${telemetry['bins_locked'] ?? '—'}',
        caption: 'Atomically reserved',
        icon: Icons.lock_outline,
      ),
      (
        label: 'Search radius',
        value: telemetry['radius_km'] != null
            ? '${fixed2(telemetry['radius_km'])} km'
            : '—',
        caption: 'Spatial pooling radius',
        icon: Icons.radar_outlined,
      ),
      (
        label: 'Lock time',
        value: telemetry['lock_ms'] != null
            ? '${telemetry['lock_ms']} ms'
            : '—',
        caption: 'Transaction lock duration',
        icon: Icons.timer_outlined,
      ),
    ];

    final routeSource = r['source']?.toString() ?? '—';

    return PageFrame(
      eyebrow: 'Order tracking',
      title: '${categoryName(rawCat)} collection',
      subtitle: 'Order ${widget.orderId} · $statusStr',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: LKSpace.s8,
            runSpacing: LKSpace.s8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              _CategoryDot(category: rawCat, size: 10),
              Text(
                widget.orderId,
                style: lkMonoText(size: 13, color: muted),
              ),
              _StatePill(text: statusStr),
            ],
          ),
          const SizedBox(height: LKSpace.s16),
          LayoutBuilder(
            builder: (context, box) =>
                _buildDataGrid(summaryCells, box.maxWidth),
          ),
          const SizedBox(height: LKSpace.s24),
          Panel(
            title: 'Pooling engine',
            subtitle: 'Values reported by the pooling engine for this order.',
            child: LayoutBuilder(
              builder: (context, box) {
                final cols = box.maxWidth >= 820
                    ? 4
                    : (box.maxWidth >= 480 ? 2 : 1);
                final width =
                    (box.maxWidth - LKSpace.s12 * (cols - 1)) / cols;
                return Wrap(
                  spacing: LKSpace.s12,
                  runSpacing: LKSpace.s12,
                  children: [
                    for (final card in engineCards)
                      SizedBox(
                        width: width,
                        child: MetricCard(
                          card.label,
                          card.value,
                          card.caption,
                          icon: card.icon,
                        ),
                      ),
                  ],
                );
              },
            ),
          ),
          const SizedBox(height: LKSpace.s16),
          Panel(
            title: 'Milk-run route',
            subtitle:
                '${r['distance_km'] != null ? '${fixed2(r['distance_km'])} km' : '—'} · ${r['duration_min'] != null ? '${toNum(r['duration_min'])?.toStringAsFixed(1)} min' : '—'} · $routeSource',
            trailing: _StatePill(text: routeSource),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                RouteSchematic(
                  geometry: geometry,
                  stops: stops,
                ),
                const SizedBox(height: LKSpace.s12),
                Wrap(
                  spacing: LKSpace.s16,
                  runSpacing: LKSpace.s4,
                  children: [
                    Text(
                      'Source: $routeSource',
                      style: lkMonoText(
                        size: 11,
                        weight: FontWeight.w600,
                        color: inkMuted,
                      ),
                    ),
                    Text(
                      'CO₂ saved ${r['co2_saved_kg_estimated'] != null ? kg(r['co2_saved_kg_estimated']) : '—'} estimated.${routeSource == 'LOCAL_FALLBACK' ? ' Approximate local route fallback.' : ''}',
                      style: lkMonoText(
                        size: 11,
                        weight: FontWeight.w400,
                        color: muted,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: LKSpace.s16),
          if (statusStr == 'COMPLETED') ...[
            Container(
              width: double.infinity,
              margin: const EdgeInsets.only(bottom: LKSpace.s16),
              padding: const EdgeInsets.all(LKSpace.s16),
              decoration: BoxDecoration(
                color: _c.verifiedTint,
                borderRadius: BorderRadius.circular(LKRadius.card),
                border: Border.all(color: _c.verified.withValues(alpha: 0.4)),
              ),
              child: Wrap(
                spacing: LKSpace.s12,
                runSpacing: LKSpace.s8,
                crossAxisAlignment: WrapCrossAlignment.center,
                alignment: WrapAlignment.spaceBetween,
                children: [
                  Text(
                    'All stops collected! Kitchen payouts credited and bins reset to Empty · Ready for POS.',
                    style: lkUiText(size: 13, weight: FontWeight.w600, color: primaryText),
                  ),
                  FilledButton.icon(
                    onPressed: () => context.go('/impact'),
                    icon: const Icon(Icons.query_stats, size: 16),
                    label: const Text('Step 5: View Wallet & ESG Proof'),
                  ),
                ],
              ),
            ),
          ],
          Panel(
            title: 'Collection stops',
            subtitle:
                'Tap Driver: Scan & Pickup on any stop to confirm collection, or show QR for a phone.',
            trailing: Text(
              '$collectedCount of ${stops.length} stops collected',
              style: lkMonoText(
                size: 13,
                weight: FontWeight.w600,
                color: collectedCount == stops.length && stops.isNotEmpty
                    ? _c.verified
                    : inkMuted,
              ),
            ),
            child: Column(
              children: [
                for (var i = 0; i < stops.length; i++)
                  _OrderStopRow(
                    stop: stops[i],
                    category: rawCat,
                    isLast: i == stops.length - 1,
                    orderCompleted: statusStr == 'COMPLETED',
                    busy: busyStopBinId == stops[i]['bin_id']?.toString(),
                    onScanPickup: () => _openStopScan(
                      stops[i]['kitchen_id']?.toString() ?? '',
                      stops[i]['bin_id']?.toString() ?? '',
                    ),
                    onShowQr: () => _showStopQrModal(
                      stops[i]['kitchen_id']?.toString() ?? '',
                      stops[i]['bin_id']?.toString() ?? '',
                      'Stop ${stops[i]['sequence_no'] ?? i + 1} · ${stops[i]['kitchen_name'] ?? 'Kitchen'}',
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _OrderStopRow extends StatelessWidget {
  const _OrderStopRow({
    required this.stop,
    required this.category,
    required this.isLast,
    this.orderCompleted = false,
    this.busy = false,
    this.onScanPickup,
    this.onShowQr,
  });

  final Map<String, dynamic> stop;
  final String category;
  final bool isLast;
  final bool orderCompleted;
  final bool busy;
  final VoidCallback? onScanPickup;
  final VoidCallback? onShowQr;

  @override
  Widget build(BuildContext context) {
    final pickedUpAt = stop['picked_up_at'];
    final collected = pickedUpAt != null;
    final stateLabel = collected ? 'Collected' : 'Awaiting pickup';
    final seq = stop['sequence_no'] ?? stop['stop_no'] ?? '·';

    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SizedBox(
            width: 28,
            child: Column(
              children: [
                Container(
                  width: 24,
                  height: 24,
                  decoration: BoxDecoration(
                    color: collected ? _c.verifiedTint : surface2,
                    shape: BoxShape.circle,
                    border: Border.all(
                      color: collected ? _c.verified : hairlineStrong,
                      width: 1,
                    ),
                  ),
                  child: Center(
                    child: Text(
                      '$seq',
                      style: lkMonoText(
                        size: 11,
                        weight: FontWeight.w600,
                        color: primaryText,
                      ),
                    ),
                  ),
                ),
                if (!isLast)
                  Expanded(
                    child: Container(
                      width: 1,
                      color: hairline,
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: LKSpace.s12),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(
                bottom: isLast ? 0 : LKSpace.s16,
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          stop['kitchen_name']?.toString() ?? 'Kitchen',
                          style: lkUiText(
                            size: 14,
                            weight: FontWeight.w600,
                            color: primaryText,
                          ),
                        ),
                        const SizedBox(height: LKSpace.s4),
                        Wrap(
                          spacing: LKSpace.s8,
                          runSpacing: LKSpace.s4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            _CategoryDot(category: category, size: 7),
                            Text(
                              categoryName(category),
                              style: lkUiText(size: 13, color: inkMuted),
                            ),
                            Text('·', style: lkMonoText(size: 13, color: muted)),
                            NumText(
                              kg(stop['weight_kg']),
                              size: 13,
                              weight: FontWeight.w600,
                              color: primaryText,
                            ),
                            if (stop['payout_inr'] != null) ...[
                              Text(
                                '·',
                                style: lkMonoText(size: 13, color: muted),
                              ),
                              Text(
                                'Payout ${money(stop['payout_inr'])}',
                                style: lkMonoText(
                                  size: 13,
                                  weight: FontWeight.w600,
                                  color: inkMuted,
                                ),
                              ),
                            ],
                            _StatePill(text: stateLabel),
                            if (collected)
                              Text(
                                relTime(pickedUpAt),
                                style: lkMonoText(size: 11, color: muted),
                              ),
                            if (stop['out_of_sequence'] == true)
                              Text(
                                'out of advised sequence',
                                style: lkMonoText(
                                  size: 11,
                                  color: _c.pending,
                                ),
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(width: LKSpace.s12),
                  if (!collected && !orderCompleted && onScanPickup != null)
                    Wrap(
                      spacing: LKSpace.s4,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        if (onShowQr != null)
                          IconButton(
                            tooltip: 'Show Stop QR for Mobile Phone',
                            onPressed: busy ? null : onShowQr,
                            icon: Icon(Icons.qr_code_2, size: 19, color: inkMuted),
                          ),
                        FilledButton.tonalIcon(
                          onPressed: busy ? null : onScanPickup,
                          icon: busy
                              ? const SizedBox(
                                  width: 14,
                                  height: 14,
                                  child: CircularProgressIndicator(strokeWidth: 2),
                                )
                              : const Icon(Icons.qr_code_scanner, size: 15),
                          label: const Text('Driver: Scan & Pickup'),
                        ),
                      ],
                    )
                  else
                    Icon(
                      collected ? Icons.check_circle : Icons.radio_button_unchecked,
                      size: 18,
                      color: collected ? _c.verified : muted,
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class ImpactPage extends StatefulWidget {
  const ImpactPage({super.key});

  @override
  State<ImpactPage> createState() => _ImpactPageState();
}

class _ImpactPageState extends State<ImpactPage> with _AppStateRebuild {
  bool busy = false;
  bool loadingReport = false;
  Object? error;

  @override
  void initState() {
    super.initState();
    if (appState.connected) {
      _load();
    }
  }

  Future<void> _load() async {
    setState(() {
      loadingReport = true;
      error = null;
    });
    try {
      await appState.refreshWalletAndReport();
      appState.markImpactVisited();
    } catch (e) {
      if (mounted) setState(() => error = asFailure(e));
    } finally {
      if (mounted) setState(() => loadingReport = false);
    }
  }

  Future<void> pdf() async {
    if (!appState.connected) return;
    setState(() => busy = true);
    try {
      final d = appState.report;
      final doc = pw.Document();
      doc.addPage(
        pw.Page(
          build: (c) => pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Text(
                'AFTRSTOK · SAMPLE IMPACT REPORT',
                style: pw.TextStyle(
                  fontSize: 18,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
              pw.SizedBox(height: 10),
              pw.Text(
                d['disclaimer']?.toString() ??
                    'Sample only; not an official certification.',
              ),
              pw.SizedBox(height: 16),
              pw.Text('Waste diverted: ${kg(d['kg_diverted_total'])}'),
              pw.Text('Kitchen earnings: ${money(d['total_earned_inr'])}'),
              pw.Text(
                'Disposal fees saved: ${money(d['disposal_fees_saved_inr'])}',
              ),
              pw.Text(
                'Estimated CO₂: ${kg(d['co2_diverted_kg_estimated'])}',
              ),
              pw.SizedBox(height: 14),
              pw.Text(
                'Figures are estimates; this document is not audited or a certification.',
              ),
            ],
          ),
        ),
      );
      await Printing.layoutPdf(onLayout: (_) => doc.save());
    } catch (e) {
      if (mounted) setState(() => error = asFailure(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Widget _buildTransactionsTable(List<dynamic> rawTransactions) {
    if (rawTransactions.isEmpty) {
      return Padding(
        padding: const EdgeInsets.all(LKSpace.s16),
        child: Text(
          'No wallet transactions recorded yet.',
          style: lkUiText(size: 13, color: muted),
        ),
      );
    }
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(LKRadius.chip),
        border: Border.all(color: hairline, width: 1),
      ),
      child: Column(
        children: [
          Container(
            color: surface4,
            padding: const EdgeInsets.symmetric(
              horizontal: LKSpace.s12,
              vertical: LKSpace.s8,
            ),
            child: Row(
              children: [
                Expanded(
                  flex: 3,
                  child: Text(
                    'DATE',
                    style: lkUiText(
                      size: 11,
                      weight: FontWeight.w600,
                      letterSpacing: 0.6,
                      color: muted,
                    ),
                  ),
                ),
                Expanded(
                  flex: 3,
                  child: Text(
                    'TYPE',
                    style: lkUiText(
                      size: 11,
                      weight: FontWeight.w600,
                      letterSpacing: 0.6,
                      color: muted,
                    ),
                  ),
                ),
                Expanded(
                  flex: 2,
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: Text(
                      'KG',
                      style: lkUiText(
                        size: 11,
                        weight: FontWeight.w600,
                        letterSpacing: 0.6,
                        color: muted,
                      ),
                    ),
                  ),
                ),
                Expanded(
                  flex: 2,
                  child: Align(
                    alignment: Alignment.centerRight,
                    child: Text(
                      'AMOUNT',
                      style: lkUiText(
                        size: 11,
                        weight: FontWeight.w600,
                        letterSpacing: 0.6,
                        color: muted,
                      ),
                    ),
                  ),
                ),
              ],
            ),
          ),
          for (var i = 0; i < rawTransactions.length; i++) ...[
            Divider(height: 1, thickness: 1, color: hairline),
            Builder(
              builder: (context) {
                final t = Map<String, dynamic>.from(rawTransactions[i] as Map);
                return Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: LKSpace.s12,
                    vertical: LKSpace.s12,
                  ),
                  child: Row(
                    children: [
                      Expanded(
                        flex: 3,
                        child: Text(
                          relTime(t['created_at']),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: lkMonoText(
                            size: 13,
                            weight: FontWeight.w400,
                            color: muted,
                          ),
                        ),
                      ),
                      Expanded(
                        flex: 3,
                        child: Text(
                          t['type'] == 'PAYOUT'
                              ? 'Kitchen payout'
                              : 'Disposal saving',
                          style: lkUiText(
                            size: 13,
                            weight: FontWeight.w500,
                            color: primaryText,
                          ),
                        ),
                      ),
                      Expanded(
                        flex: 2,
                        child: Align(
                          alignment: Alignment.centerRight,
                          child: NumText(
                            kg(t['kg']),
                            size: 13,
                            weight: FontWeight.w500,
                            color: inkMuted,
                          ),
                        ),
                      ),
                      Expanded(
                        flex: 2,
                        child: Align(
                          alignment: Alignment.centerRight,
                          child: NumText(
                            money(t['amount_inr']),
                            size: 13,
                            weight: FontWeight.w600,
                            color: primaryText,
                          ),
                        ),
                      ),
                    ],
                  ),
                );
              },
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final wideDoc = MediaQuery.sizeOf(context).width >= 600;
    final firstWalletLoad =
        (appState.loading || loadingReport) && !appState.walletLoaded;
    final selectedPreset =
        LoopKitchenState.seededKitchens.any((k) => k.id == appState.kitchenId)
            ? appState.kitchenId
            : null;
    final orderStops = (appState.order?['breakdown'] as List?) ??
        (appState.route?['stops'] as List?) ??
        const [];
    final participatingKitchens = <String, String>{};
    for (final raw in orderStops) {
      if (raw is Map) {
        final kid = raw['kitchen_id']?.toString() ?? '';
        final kname = raw['kitchen_name']?.toString() ?? 'Kitchen';
        if (kid.isNotEmpty) participatingKitchens[kid] = kname;
      }
    }
    final currentEarned =
        num.tryParse('${appState.wallet['total_earned_inr'] ?? 0}') ?? 0;
    final showSwitchHint = appState.connected &&
        currentEarned == 0 &&
        participatingKitchens.isNotEmpty &&
        !participatingKitchens.containsKey(appState.kitchenId);
    final reportReadyForKitchen = appState.connected &&
        !busy &&
        appState.reportLoaded &&
        appState.reportKitchenId == appState.kitchenId &&
        appState.report.isNotEmpty;

    return PageFrame(
      eyebrow: 'Wallet & impact · Step 5',
      title: 'Proof behind every kilogram.',
      subtitle:
          'Wallet and report values are read from the backend; switch kitchens above to inspect any order stop.',
      headerAction: SizedBox(
        width: 260,
        child: DropdownButtonFormField<String>(
          initialValue: selectedPreset,
          isExpanded: true,
          decoration: const InputDecoration(
            labelText: 'Inspect kitchen wallet',
            prefixIcon: Icon(Icons.storefront_outlined, size: 18),
          ),
          items: [
            for (final k in LoopKitchenState.seededKitchens)
              DropdownMenuItem(
                value: k.id,
                child: Text(k.name, overflow: TextOverflow.ellipsis),
              ),
          ],
          onChanged: (v) async {
            if (v != null && v != appState.kitchenId) {
              setState(() {
                loadingReport = true;
                error = null;
              });
              try {
                await appState.switchKitchen(v);
                appState.markImpactVisited();
              } catch (e) {
                if (mounted) setState(() => error = asFailure(e));
              } finally {
                if (mounted) setState(() => loadingReport = false);
              }
            }
          },
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (participatingKitchens.isNotEmpty) ...[
            Panel(
              title: 'Credited kitchens in active order',
              subtitle: showSwitchHint
                  ? 'Currently viewing a kitchen with ₹0.00 from this order. Tap a kitchen chip below to inspect its payout & audit proof.'
                  : 'Switch between kitchens that supplied this order.',
              child: Wrap(
                spacing: LKSpace.s8,
                runSpacing: LKSpace.s8,
                children: [
                  for (final entry in participatingKitchens.entries)
                    ChoiceChip(
                      label: Text(entry.value),
                      selected: appState.kitchenId == entry.key,
                      onSelected: (_) async {
                        setState(() {
                          loadingReport = true;
                          error = null;
                        });
                        try {
                          await appState.switchKitchen(entry.key);
                          appState.markImpactVisited();
                        } catch (e) {
                          if (mounted) setState(() => error = asFailure(e));
                        } finally {
                          if (mounted) setState(() => loadingReport = false);
                        }
                      },
                    ),
                ],
              ),
            ),
            const SizedBox(height: LKSpace.s16),
          ],
          if (error != null) ...[
            ErrorNotice(
              error!,
              state: appState,
              onRetry: _load,
            ),
            const SizedBox(height: LKSpace.s16),
          ],
          _MetricStrip(
            items: [
              (
                label: 'Wallet balance',
                value: appState.connected
                    ? money(appState.wallet['balance_inr'])
                    : '—',
                caption: 'Payout transactions',
                icon: Icons.account_balance_wallet_outlined,
              ),
              (
                label: 'Total earned',
                value: appState.connected
                    ? money(appState.wallet['total_earned_inr'])
                    : '—',
                caption: 'MVP has no withdrawals',
                icon: Icons.payments_outlined,
              ),
              (
                label: 'Disposal savings',
                value: appState.connected
                    ? money(appState.wallet['disposal_fees_saved_inr'])
                    : '—',
                caption: 'Not wallet cash',
                icon: Icons.savings_outlined,
              ),
              (
                label: 'Diverted',
                value: appState.connected
                    ? kg(appState.wallet['kg_diverted_total'])
                    : '—',
                caption: 'Verified and completed',
                icon: Icons.scale_outlined,
              ),
            ],
          ),
          const SizedBox(height: LKSpace.s24),
          Panel(
            title: 'Wallet transactions',
            subtitle:
                'Recent ledger entries · payout is credited at order completion',
            child: firstWalletLoad
                ? const SkeletonRows(rows: 3, rowHeight: 48)
                : appState.connected
                    ? _buildTransactionsTable(
                        (appState.wallet['transactions'] as List?) ?? const [],
                      )
                    : const EmptyConnect(label: 'wallet data'),
          ),
          const SizedBox(height: LKSpace.s24),
          Container(
            width: double.infinity,
            padding: EdgeInsets.all(wideDoc ? LKSpace.s32 : LKSpace.s24),
            decoration: BoxDecoration(
              color: surface1,
              borderRadius: BorderRadius.circular(LKRadius.card),
              border: Border.all(color: hairline, width: 1),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Sample ESG / compliance report',
                            style: lkUiText(
                              size: 19,
                              weight: FontWeight.w600,
                              letterSpacing: -0.3,
                              color: primaryText,
                            ),
                          ),
                          const SizedBox(height: LKSpace.s4),
                          Text(
                            'Rendered from backend report data only.',
                            style: lkUiText(size: 13, color: muted),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: LKSpace.s12),
                    _PressScale(
                      child: OutlinedButton(
                        onPressed: reportReadyForKitchen ? pdf : null,
                        child: const Text('Save as PDF'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: LKSpace.s24),
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: LKSpace.s8,
                        vertical: LKSpace.s4,
                      ),
                      decoration: BoxDecoration(
                        color: surface2,
                        borderRadius: BorderRadius.circular(LKRadius.chip),
                        border: Border.all(color: hairlineStrong),
                      ),
                      child: Text(
                        'SAMPLE · NOT OFFICIAL',
                        style: lkMonoText(
                          size: 10,
                          weight: FontWeight.w600,
                          letterSpacing: 0.4,
                          color: inkMuted,
                        ),
                      ),
                    ),
                    const SizedBox(width: LKSpace.s12),
                    Expanded(
                      child: Divider(height: 1, thickness: 1, color: hairline),
                    ),
                  ],
                ),
                const SizedBox(height: LKSpace.s16),
                Text(
                  appState.report['disclaimer']?.toString() ??
                      'Connect the backend to load report totals and disclaimer.',
                  style: lkUiText(
                    size: 13,
                    weight: FontWeight.w400,
                    height: 1.5,
                    color: inkMuted,
                  ),
                ),
                const SizedBox(height: LKSpace.s8),
                Text(
                  'Ledger claims are tamper-evident, not tamper-proof or blockchain-certified.',
                  style: lkUiText(
                    size: 11,
                    weight: FontWeight.w500,
                    letterSpacing: 0.3,
                    height: 1.4,
                    color: muted,
                  ),
                ),
                const SizedBox(height: LKSpace.s24),
                const LedgerProofPanel(),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class LedgerProofPanel extends StatefulWidget {
  const LedgerProofPanel({super.key});

  @override
  State<LedgerProofPanel> createState() => _LedgerProofPanelState();
}

class _LedgerProofPanelState extends State<LedgerProofPanel>
    with _AppStateRebuild {
  String? binId;
  Map<String, dynamic>? result;
  Object? ledgerError;
  bool busy = false;
  bool copied = false;

  Future<void> verify() async {
    final targetBin = binId;
    if (targetBin == null) return;
    setState(() {
      busy = true;
      copied = false;
      ledgerError = null;
      result = null;
    });
    try {
      final fetched = await appState.verifyLedger(targetBin);
      if (!mounted || binId != targetBin) return;
      setState(() => result = fetched);
    } catch (e) {
      if (mounted && binId == targetBin) {
        setState(() => ledgerError = asFailure(e));
      }
    } finally {
      if (mounted && binId == targetBin) {
        setState(() => busy = false);
      }
    }
  }

  String _truncateHash(String raw) {
    if (raw.length <= 24) return raw;
    return '${raw.substring(0, 11)}…${raw.substring(raw.length - 10)}';
  }

  Future<void> _copyHash(String hash) async {
    await Clipboard.setData(ClipboardData(text: hash));
    if (!mounted) return;
    setState(() => copied = true);
  }

  @override
  Widget build(BuildContext context) {
    final validBinSelection = appState.bins.any((b) => b['id'] == binId);
    final displayResult = validBinSelection ? result : null;
    final valid = displayResult?['valid'] == true;
    final stateColor = valid ? _c.verified : _c.error;
    final latestHash = displayResult?['latest_hash']?.toString() ?? '';

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        DropdownButtonFormField<String>(
          initialValue: validBinSelection ? binId : null,
          decoration: const InputDecoration(labelText: 'Verify bin audit chain'),
          items: appState.bins
              .map(
                (b) => DropdownMenuItem(
                  value: b['id']?.toString(),
                  child: Text(
                    '${b['label'] ?? 'Bin'} · ${categoryName(b['category'])}',
                    style: lkMonoText(size: 13, color: primaryText),
                  ),
                ),
              )
              .toList(),
          onChanged: (v) => setState(() {
            binId = v;
            result = null;
            ledgerError = null;
            copied = false;
          }),
        ),
        const SizedBox(height: LKSpace.s12),
        _PressScale(
          child: OutlinedButton.icon(
            onPressed: appState.connected &&
                    !busy &&
                    !appState.rateLimited &&
                    appState.bins.isNotEmpty
                ? verify
                : null,
            icon: const Icon(Icons.verified_outlined, size: 16),
            label: Text(busy ? 'Checking…' : 'Verify ledger'),
          ),
        ),
        if (ledgerError != null) ...[
          const SizedBox(height: LKSpace.s12),
          ErrorNotice(
            ledgerError!,
            state: appState,
            onRetry: verify,
          ),
        ],
        if (displayResult != null) ...[
          const SizedBox(height: LKSpace.s16),
          Container(
            padding: const EdgeInsets.all(LKSpace.s12),
            decoration: BoxDecoration(
              color: surface2,
              borderRadius: BorderRadius.circular(LKRadius.card),
              border: Border.all(color: hairline, width: 1),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      valid ? Icons.check_circle_outline : Icons.error_outline,
                      size: 16,
                      color: stateColor,
                    ),
                    const SizedBox(width: LKSpace.s8),
                    Text(
                      valid ? 'Valid tamper-evident chain' : 'Chain invalid',
                      style: lkUiText(
                        size: 13,
                        weight: FontWeight.w600,
                        color: stateColor,
                      ),
                    ),
                    const SizedBox(width: LKSpace.s12),
                    NumText(
                      '${displayResult['entry_count'] ?? 0} entries',
                      size: 13,
                      weight: FontWeight.w500,
                      color: inkMuted,
                    ),
                  ],
                ),
                if (latestHash.isNotEmpty) ...[
                  const SizedBox(height: LKSpace.s8),
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          _truncateHash(latestHash),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: lkMonoText(
                            size: 13,
                            weight: FontWeight.w400,
                            color: muted,
                          ),
                        ),
                      ),
                      IconButton(
                        visualDensity: VisualDensity.compact,
                        tooltip: copied ? 'Copied' : 'Copy hash',
                        onPressed: () => _copyHash(latestHash),
                        icon: Icon(
                          copied ? Icons.check : Icons.copy_rounded,
                          size: 14,
                          color: copied ? _c.verified : inkMuted,
                        ),
                      ),
                    ],
                  ),
                ],
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class OpsPage extends StatefulWidget {
  const OpsPage({super.key});

  @override
  State<OpsPage> createState() => _OpsPageState();
}

class _OpsPageState extends State<OpsPage> with _AppStateRebuild {
  late final TextEditingController base;
  late final TextEditingController kitchen;
  late final TextEditingController buyer;
  late final TextEditingController mobileHost;
  bool busy = false;
  Object? opsError;

  @override
  void initState() {
    super.initState();
    base = TextEditingController(
      text: appState.api.baseUrl.isNotEmpty
          ? appState.api.baseUrl
          : const String.fromEnvironment('API_BASE_URL'),
    )..addListener(_onStepEdited);
    kitchen = TextEditingController(
      text: appState.kitchenId.isNotEmpty
          ? appState.kitchenId
          : const String.fromEnvironment('DEMO_KITCHEN_ID'),
    )..addListener(_onStepEdited);
    buyer = TextEditingController(
      text: appState.buyerId.isNotEmpty
          ? appState.buyerId
          : const String.fromEnvironment('DEMO_BUYER_ID'),
    )..addListener(_onStepEdited);
    mobileHost = TextEditingController(text: appState.mobilePublicHost);
  }

  void _onStepEdited() {
    if (mounted) setState(() {});
  }

  @override
  void dispose() {
    base.removeListener(_onStepEdited);
    kitchen.removeListener(_onStepEdited);
    buyer.removeListener(_onStepEdited);
    base.dispose();
    kitchen.dispose();
    buyer.dispose();
    mobileHost.dispose();
    super.dispose();
  }

  bool get _step1Done {
    final text = base.text.trim();
    if (text.isEmpty) return false;
    final uri = Uri.tryParse(text);
    return uri != null &&
        (uri.scheme == 'http' || uri.scheme == 'https') &&
        uri.host.isNotEmpty;
  }

  bool get _step2Done => kitchen.text.trim().isNotEmpty;
  bool get _step3Done => buyer.text.trim().isNotEmpty;

  Future<void> connect() async {
    setState(() {
      busy = true;
      opsError = null;
    });
    if (mobileHost.text.trim().isNotEmpty) {
      appState.setMobilePublicHost(mobileHost.text);
    }
    try {
      await appState.configure(
        baseUrl: base.text,
        kitchenUuid: kitchen.text,
        buyerUuid: buyer.text,
      );
      if (!appState.connected && appState.lastFailure != null) {
        setState(() => opsError = appState.lastFailure);
      }
    } catch (e) {
      if (mounted) setState(() => opsError = asFailure(e));
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  Future<void> reset() async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Reset demo data?'),
        content: const Text(
          'The backend will restore the seeded dataset. This cannot be undone for current demo changes.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Reset'),
          ),
        ],
      ),
    );
    if (ok != true) return;
    setState(() => opsError = null);
    try {
      await appState.resetDemo();
      if (mounted) _snack(context, 'Backend demo reset complete.');
    } catch (e) {
      if (mounted) setState(() => opsError = asFailure(e));
    }
  }

  Widget _buildStepField({
    required int stepNumber,
    required String stepTitle,
    required bool complete,
    required Widget field,
  }) {
    final c = _c;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: const EdgeInsets.only(top: LKSpace.s8),
          child: Container(
            width: 26,
            height: 26,
            decoration: BoxDecoration(
              color: complete ? c.verifiedTint : surface2,
              shape: BoxShape.circle,
              border: Border.all(
                color: complete ? c.verified : hairlineStrong,
              ),
            ),
            child: Center(
              child: complete
                  ? Icon(Icons.check, size: 15, color: c.verified)
                  : Text(
                      '$stepNumber',
                      style: lkMonoText(
                        size: 11,
                        weight: FontWeight.w600,
                        color: inkMuted,
                      ),
                    ),
            ),
          ),
        ),
        const SizedBox(width: LKSpace.s12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                stepTitle,
                style: lkUiText(
                  size: 12,
                  weight: FontWeight.w600,
                  color: complete ? c.verified : inkMuted,
                ),
              ),
              const SizedBox(height: LKSpace.s4),
              field,
            ],
          ),
        ),
      ],
    );
  }

  @override
  Widget build(BuildContext context) {
    final resetEnabled = appState.health['reset_enabled'] == true;
    final activeError = opsError ?? appState.lastFailure;
    const healthKeys = ['db', 'ai', 'routing', 'reset_enabled'];

    return PageFrame(
      eyebrow: 'Demo operations',
      title: 'Everything ready for the next run.',
      subtitle:
          'Backend health, realtime streams and one-click seed reset.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (activeError != null) ...[
            ErrorNotice(
              activeError,
              state: appState,
              onRetry: connect,
            ),
            const SizedBox(height: LKSpace.s16),
          ],
          Panel(
            title: 'Connect to Aftrstok backend',
            subtitle:
                '1. API base URL → 2. Kitchen UUID → 3. Buyer UUID · no sign-in or server secrets in the client.',
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _buildStepField(
                  stepNumber: 1,
                  stepTitle: 'Step 1 · API base URL',
                  complete: _step1Done,
                  field: TextField(
                    controller: base,
                    style: lkMonoText(size: 13, color: primaryText),
                    decoration: const InputDecoration(
                      labelText: 'API base URL',
                      hintText: 'https://api.example.com',
                    ),
                  ),
                ),
                const SizedBox(height: LKSpace.s16),
                _buildStepField(
                  stepNumber: 2,
                  stepTitle: 'Step 2 · Kitchen UUID',
                  complete: _step2Done,
                  field: TextField(
                    controller: kitchen,
                    style: lkMonoText(size: 13, color: primaryText),
                    decoration: const InputDecoration(
                      labelText: 'Seeded kitchen UUID',
                    ),
                  ),
                ),
                const SizedBox(height: LKSpace.s16),
                _buildStepField(
                  stepNumber: 3,
                  stepTitle: 'Step 3 · Buyer UUID',
                  complete: _step3Done,
                  field: TextField(
                    controller: buyer,
                    style: lkMonoText(size: 13, color: primaryText),
                    decoration: const InputDecoration(
                      labelText: 'Seeded buyer UUID',
                    ),
                  ),
                ),
                const SizedBox(height: LKSpace.s16),
                TextField(
                  controller: mobileHost,
                  onChanged: (v) => appState.setMobilePublicHost(v),
                  style: lkMonoText(size: 13, color: primaryText),
                  decoration: const InputDecoration(
                    labelText: 'Optional PC Wi-Fi IP for phone QR scans (e.g. 192.168.1.25)',
                    hintText: 'Leave blank if running on mobile or deployed domain',
                  ),
                ),
                const SizedBox(height: LKSpace.s16),
                Wrap(
                  spacing: LKSpace.s8,
                  runSpacing: LKSpace.s8,
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    _PressScale(
                      child: FilledButton.icon(
                        onPressed:
                            (busy || appState.rateLimited) ? null : connect,
                        icon: const Icon(Icons.link, size: 16),
                        label: Text(
                          busy
                              ? 'Connecting…'
                              : (appState.rateLimited
                                  ? 'Retry in ${appState.rateLimitSecondsLeft}s'
                                  : 'Save & connect'),
                        ),
                      ),
                    ),
                    OutlinedButton.icon(
                      onPressed: (busy || appState.rateLimited)
                          ? null
                          : () {
                              base.text = LoopKitchenState.suggestedDefaultApiUrl;
                              kitchen.text = LoopKitchenState.defaultKitchenId;
                              buyer.text = LoopKitchenState.defaultBuyerId;
                              connect();
                            },
                      icon: const Icon(Icons.bolt, size: 16),
                      label: const Text('Quick-fill & Connect Sandbox'),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: LKSpace.s16),
          Panel(
            title: 'System health',
            subtitle: 'Exact provider state returned by GET /system/health',
            trailing: appState.configured
                ? IconButton(
                    tooltip: 'Refresh health',
                    onPressed: appState.refreshHealth,
                    icon: Icon(Icons.refresh, size: 18, color: muted),
                  )
                : null,
            child: Container(
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(LKRadius.chip),
                border: Border.all(color: hairline, width: 1),
              ),
              child: Column(
                children: [
                  for (var i = 0; i < healthKeys.length; i++) ...[
                    if (i > 0)
                      Divider(height: 1, thickness: 1, color: hairline),
                    Builder(
                      builder: (context) {
                        final key = healthKeys[i];
                        final hasVal = appState.health.containsKey(key);
                        final valStr =
                            hasVal ? '${appState.health[key]}' : '—';
                        final st = _c.forState(hasVal ? valStr : '');
                        return Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: LKSpace.s12,
                            vertical: LKSpace.s12,
                          ),
                          child: Row(
                            children: [
                              Container(
                                width: 8,
                                height: 8,
                                decoration: BoxDecoration(
                                  shape: BoxShape.circle,
                                  color: st.color,
                                ),
                              ),
                              const SizedBox(width: LKSpace.s12),
                              Expanded(
                                child: Text(
                                  key,
                                  style: lkMonoText(
                                    size: 13,
                                    weight: FontWeight.w500,
                                    color: inkMuted,
                                  ),
                                ),
                              ),
                              Text(
                                valStr,
                                style: lkMonoText(
                                  size: 13,
                                  weight: FontWeight.w600,
                                  color: primaryText,
                                ),
                              ),
                            ],
                          ),
                        );
                      },
                    ),
                  ],
                ],
              ),
            ),
          ),
          const SizedBox(height: LKSpace.s16),
          Panel(
            title: 'Network activity',
            subtitle:
                'Inbound domain events from /api/v1/ws/events (capped at 50)',
            child: Container(
              width: double.infinity,
              constraints: const BoxConstraints(maxHeight: 280),
              decoration: BoxDecoration(
                color: surface2,
                borderRadius: BorderRadius.circular(LKRadius.card),
                border: Border.all(color: hairline, width: 1),
              ),
              child: ActivityFeedList(
                items: appState.activity,
                scrollable: appState.activity.length > 5,
              ),
            ),
          ),
          const SizedBox(height: LKSpace.s16),
          Panel(
            title: 'Live telemetry',
            subtitle:
                'Plain text messages only; never render logs as HTML.',
            child: Container(
              height: 320,
              width: double.infinity,
              decoration: BoxDecoration(
                color: surface2,
                borderRadius: BorderRadius.circular(LKRadius.card),
                border: Border.all(color: hairline, width: 1),
              ),
              child: appState.telemetry.isEmpty
                  ? Padding(
                      padding: const EdgeInsets.all(LKSpace.s16),
                      child: Text(
                        'No telemetry events yet.',
                        style: lkMonoText(size: 13, color: muted),
                      ),
                    )
                  : ListView.separated(
                      padding: const EdgeInsets.all(LKSpace.s12),
                      itemCount: math.min(25, appState.telemetry.length),
                      separatorBuilder: (_, __) =>
                          const SizedBox(height: LKSpace.s8),
                      itemBuilder: (context, index) {
                        final e = appState.telemetry[index];
                        final ts = e['ts']?.toString() ?? '';
                        final comp = e['component']?.toString() ?? 'sys';
                        final msg = e['message']?.toString() ?? '';
                        return Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            if (ts.isNotEmpty) ...[
                              Text(
                                ts,
                                style: lkMonoText(
                                  size: 13,
                                  weight: FontWeight.w400,
                                  color: muted,
                                ),
                              ),
                              const SizedBox(width: LKSpace.s8),
                            ],
                            Text(
                              '[$comp]',
                              style: lkMonoText(
                                size: 13,
                                weight: FontWeight.w600,
                                color: primaryText,
                              ),
                            ),
                            const SizedBox(width: LKSpace.s8),
                            Expanded(
                              child: Text(
                                msg,
                                style: lkMonoText(
                                  size: 13,
                                  weight: FontWeight.w400,
                                  color: inkMuted,
                                ),
                              ),
                            ),
                          ],
                        );
                      },
                    ),
            ),
          ),
          const SizedBox(height: LKSpace.s16),
          Panel(
            title: 'Reset demo workspace',
            subtitle:
                'Backend enforces RESET_ENABLED, rate limits and transaction locking.',
            trailing: Wrap(
              spacing: LKSpace.s8,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                if (!resetEnabled)
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: LKSpace.s8,
                      vertical: LKSpace.s4,
                    ),
                    decoration: BoxDecoration(
                      color: surface2,
                      borderRadius: BorderRadius.circular(LKRadius.chip),
                      border: Border.all(color: hairlineStrong),
                    ),
                    child: Text(
                      'RESET DISABLED',
                      style: lkMonoText(
                        size: 10,
                        weight: FontWeight.w600,
                        letterSpacing: 0.4,
                        color: muted,
                      ),
                    ),
                  ),
                _PressScale(
                  child: OutlinedButton(
                    onPressed: (appState.connected &&
                            resetEnabled &&
                            !appState.rateLimited)
                        ? reset
                        : null,
                    child: const Text('Reset demo'),
                  ),
                ),
              ],
            ),
            child: Text(
              'A confirmation is required. All clients refetch automatically after DEMO_RESET.',
              style: lkUiText(
                size: 11,
                weight: FontWeight.w500,
                letterSpacing: 0.3,
                height: 1.4,
                color: muted,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

double _sumPool() => appState.categories.fold(
      0.0,
      (a, x) => a + (double.tryParse('${x['available_kg']}') ?? 0),
    );

String _sumBins(List<Map<String, dynamic>> bins) => kg(
      bins.fold<double>(
        0,
        (a, b) => a + (double.tryParse('${b['weight_kg']}') ?? 0),
      ),
    );

void _snack(BuildContext context, String message) =>
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
