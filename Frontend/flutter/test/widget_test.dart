import 'package:flutter_test/flutter_test.dart';
import 'package:loopkitchen_frontend/app.dart';
import 'package:loopkitchen_frontend/core/api_client.dart';
import 'package:loopkitchen_frontend/core/app_state.dart';
import 'package:loopkitchen_frontend/core/error_copy.dart';
import 'package:loopkitchen_frontend/core/format.dart';
import 'package:loopkitchen_frontend/core/tokens.dart';
import 'package:loopkitchen_frontend/widgets/route_schematic.dart';
import 'package:loopkitchen_frontend/widgets/ticker_band.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  setUp(() {
    appState.resetSessionForTest();
  });

  testWidgets('cold start without API_BASE_URL lands on /ops connect flow',
      (tester) async {
    await tester.pumpWidget(const LoopKitchenApp());
    await tester.pumpAndSettle();

    expect(find.text('Connect to Aftrstok backend'), findsOneWidget);
    expect(find.text('Save & connect'), findsOneWidget);

    // Navigating to / afterwards is never trapped and shows Overview.
    appRouter.go('/');
    await tester.pumpAndSettle();

    expect(find.text('Aftrstok'), findsWidgets);
    expect(find.text('Choose a workspace'), findsOneWidget);
    expect(
      find.text(
        'Preview only. Connect the backend in Demo Operations; the client does not fabricate AI verdicts, supply changes, orders, payouts, or reset results.',
      ),
      findsOneWidget,
    );
    expect(find.byType(TickerBand), findsOneWidget);
  });

  testWidgets('hides ticker band on /scan/:binId and toggles themes cleanly',
      (tester) async {
    await tester.pumpWidget(const LoopKitchenApp());
    await tester.pumpAndSettle();

    expect(appState.darkMode, isFalse);
    appState.toggleTheme();
    await tester.pumpAndSettle();
    expect(appState.darkMode, isTrue);

    appRouter.go('/scan/demo');
    await tester.pumpAndSettle();
    expect(find.byType(TickerBand), findsNothing);
    expect(find.text('STATE-AWARE BIN SCAN'), findsOneWidget);
    expect(find.text('Back to kitchen'), findsOneWidget);

    appRouter.go('/');
    await tester.pumpAndSettle();
  });

  test('category colours never fall through to brand green', () {
    for (final dark in [false, true]) {
      final palette = LKColors.of(dark);
      for (final key in ['CITRUS_PEEL', 'COFFEE_GROUNDS', 'USED_OIL', 'OTHER']) {
        final cat = LKColors.forCategory(key, isDark: dark);
        expect(cat.color, isNot(equals(palette.brand)));
      }
      expect(
        LKColors.forCategory('UNKNOWN', isDark: dark).color,
        equals(palette.muted),
      );
      expect(palette.verified, isNot(equals(palette.brand)));
    }
  });

  testWidgets('ticker band freezes to three items when reduced motion is active',
      (tester) async {
    await tester.pumpWidget(
      const MediaQuery(
        data: MediaQueryData(disableAnimations: true, size: Size(1280, 800)),
        child: Directionality(
          textDirection: TextDirection.ltr,
          child: TickerBand(animateInWidgetTests: true),
        ),
      ),
    );
    await tester.pump();

    expect(find.text('VERIFIED SUPPLY'), findsOneWidget);
    expect(find.text('CITRUS PEEL'), findsOneWidget);
    expect(find.text('SPENT COFFEE GROUNDS'), findsOneWidget);
    expect(find.text('DEMO SANDBOX'), findsNothing);
  });

  test('all 20 backend error codes have plain-English copy', () {
    const backendCodes = [
      'VALIDATION_ERROR',
      'IDEMPOTENCY_KEY_REQUIRED',
      'IDEMPOTENCY_KEY_REUSED',
      'INVALID_QR_SIGNATURE',
      'KITCHEN_NOT_FOUND',
      'BIN_NOT_FOUND',
      'BUYER_NOT_FOUND',
      'ORDER_NOT_FOUND',
      'ILLEGAL_STATE_TRANSITION',
      'STALE_STATE',
      'STALE_VERIFICATION',
      'CATEGORY_MISMATCH',
      'INSUFFICIENT_SUPPLY',
      'UNSUPPORTED_IMAGE_TYPE',
      'IMAGE_TOO_LARGE',
      'AI_UNAVAILABLE',
      'RATE_LIMITED',
      'RESET_DISABLED',
      'NOT_FOUND',
      'METHOD_NOT_ALLOWED',
      'INTERNAL_ERROR',
    ];
    for (final code in backendCodes) {
      expect(isMappedCode(code), isTrue, reason: '$code should be mapped');
      expect(copyFor(code).title, isNotEmpty);
      expect(copyFor(code).body, isNotEmpty);
    }
  });

  testWidgets('unmapped ErrorNotice shows raw code and request_id',
      (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: ErrorNotice(
            ApiFailure(
              'FUTURE_BACKEND_CODE',
              'Developer detail message',
              requestId: 'req-abc-123',
            ),
          ),
        ),
      ),
    );
    expect(find.text('Something went wrong'), findsOneWidget);
    expect(find.text('FUTURE_BACKEND_CODE'), findsOneWidget);
    expect(find.text('request_id: req-abc-123'), findsOneWidget);
  });

  test('money uses Indian grouping and two decimals', () {
    expect(money(12345.6), equals('₹12,345.60'));
    expect(money(null), equals('—'));
    expect(kg(15.04), equals('15.04 kg'));
    expect(verdictSourceLabel('LIVE'), equals('AI verdict'));
    expect(verdictSourceLabel('FALLBACK_CACHE'), equals('Deterministic fallback'));
  });

  test('RealRoutePainter projects different geometries to different paths', () {
    final p1 = RealRoutePainter.project(
      size: const Size(400, 220),
      lineCoords: const [(77.59, 12.97), (77.62, 12.99), (77.65, 12.95)],
      stopCoords: const [
        (lng: 77.59, lat: 12.97, seq: 1, collected: false),
        (lng: 77.62, lat: 12.99, seq: 2, collected: true),
      ],
    );
    final p2 = RealRoutePainter.project(
      size: const Size(400, 220),
      lineCoords: const [(77.59, 12.97), (77.62, 12.92), (77.65, 12.95)],
      stopCoords: const [
        (lng: 77.59, lat: 12.97, seq: 1, collected: false),
        (lng: 77.62, lat: 12.92, seq: 2, collected: false),
      ],
    );
    expect(p1.line.length, equals(3));
    expect(p1.line[1], isNot(equals(p2.line[1])));
  });

  test('activity feed records inbound events with payload-derived sentences',
      () {
    appState.handleInboundEventForTest({
      'event': 'BIN_STATE_CHANGED',
      'ts': '2026-12-12T00:00:00Z',
      'data': {
        'bin_id': '7f3a1b2c-0000-0000-0000-000000000000',
        'from': 'FILLING',
        'to': 'QC_PENDING',
        'weight_kg': 15.04,
      },
    });
    expect(appState.activity.length, equals(1));
    expect(appState.unreadActivity, equals(1));
    expect(
      appState.activity.first.sentence,
      contains('FILLING → QC_PENDING'),
    );
  });

  test('buildMobileQrUrl rewrites localhost for phone LAN scanning cleanly', () {
    appState.api.baseUrl = 'http://127.0.0.1:8000';
    appState.kitchenId = LoopKitchenState.defaultKitchenId;
    appState.setMobilePublicHost('192.168.1.42');

    final rewritten = appState.buildMobileQrUrl(
      'http://localhost:3000/scan/11111111-1111-1111-1111-111111111111?sig=abc123',
    );
    final parsed = Uri.parse(rewritten);
    expect(parsed.host, equals('192.168.1.42'));
    expect(parsed.queryParameters['sig'], equals('abc123'));
    expect(parsed.queryParameters['api'], equals('http://192.168.1.42:8000'));
    expect(
      parsed.queryParameters['kid'],
      equals(LoopKitchenState.defaultKitchenId),
    );
    expect(
      LoopKitchenState.extractScanLocation(rewritten),
      startsWith('/scan/11111111-1111-1111-1111-111111111111?'),
    );
    expect(
      LoopKitchenState.extractScanLocation(
        'http://192.168.1.6:3000/#/scan/11111111-1111-1111-1111-111111111111?sig=abc123',
      ),
      equals('/scan/11111111-1111-1111-1111-111111111111?sig=abc123'),
    );
  });

  test('step 5 does not mark LOOP COMPLETE when viewed kitchen has zero payouts', () {
    appState.connected = true;
    appState.activeOrderId = 'order-1';
    appState.order = {
      'order': {'id': 'order-1', 'status': 'COMPLETED'},
    };
    appState.wallet = {'total_earned_inr': 0, 'transactions': const []};
    appState.markImpactVisited();

    expect(appState.buildLoopSteps().last.completed, isFalse);

    appState.wallet = {
      'total_earned_inr': 225.60,
      'transactions': [
        {'type': 'PAYOUT', 'amount_inr': 225.60},
      ],
    };
    expect(appState.buildLoopSteps().last.completed, isTrue);
  });
}
