import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import 'api_client.dart';
import 'error_copy.dart';
import 'format.dart';

/// One inbound realtime event rendered as a human sentence built only from
/// the payload fields the socket actually sent.
class ActivityItem {
  ActivityItem({required this.ts, required this.event, required this.sentence});
  final DateTime ts;
  final String event;
  final String sentence;
}

/// One step in the simplified 5-step circular workflow (plus Step 0 setup).
class LoopStepGuide {
  const LoopStepGuide({
    required this.step,
    required this.role,
    required this.title,
    required this.instruction,
    required this.ctaLabel,
    required this.route,
    required this.completed,
  });

  final int step;
  final String role;
  final String title;
  final String instruction;
  final String ctaLabel;
  final String route;
  final bool completed;
}

class SeededPersona {
  const SeededPersona({
    required this.id,
    required this.name,
    required this.subtitle,
    this.recommendedCategory,
  });

  final String id;
  final String name;
  final String subtitle;
  final String? recommendedCategory;
}

/// An order visited in this browser session. There is no backend list
/// endpoint, so this lives in memory only and resets on reload.
class RecentOrder {
  RecentOrder({required this.id, this.category, this.requiredKg, this.status});
  final String id;
  final String? category;
  final num? requiredKg;
  final String? status;
}

class LoopKitchenState extends ChangeNotifier {
  LoopKitchenState() : api = ApiClient(baseUrl: const String.fromEnvironment('API_BASE_URL')) {
    kitchenId = const String.fromEnvironment('DEMO_KITCHEN_ID');
    buyerId = const String.fromEnvironment('DEMO_BUYER_ID');
    api.onFailure = _onApiFailure;
  }

  static const String defaultKitchenId = 'eb9ee234-af51-57d9-8e70-8023cdba780b';
  static const String defaultBuyerId = '1b307bc6-4056-5c66-a14f-5dc1691f4d09';

  static const List<SeededPersona> seededKitchens = [
    SeededPersona(id: 'eb9ee234-af51-57d9-8e70-8023cdba780b', name: 'FreshPressery Cafe', subtitle: 'Koramangala · Demo K01'),
    SeededPersona(id: '9e24af0a-28e5-5554-b97a-8ce23dd04930', name: 'Zest Juice Bar', subtitle: 'Indiranagar · 12 kg citrus'),
    SeededPersona(id: 'ab6ba056-9fd0-5e68-a3db-2cad29f16092', name: 'Pulp & Co. Juicery', subtitle: 'HSR Layout · 11 kg citrus'),
    SeededPersona(id: '12177ac4-3ada-5894-a49a-926e3aefb6cd', name: 'Citrus Lane Cafe', subtitle: 'Jayanagar · Citrus + Coffee'),
    SeededPersona(id: '563260e2-fd28-541b-a4a6-5b9dbbdc12e4', name: 'Bean Theory Roasters', subtitle: 'MG Road · Coffee'),
    SeededPersona(id: 'd894b54e-74e5-5e98-ad01-91245d8445fd', name: 'The Daily Grind', subtitle: 'Malleshwaram · Coffee'),
    SeededPersona(id: 'ee8864d5-91f1-5140-a033-4173cb46f692', name: 'Third Wave Corner', subtitle: 'BTM Layout · Coffee'),
    SeededPersona(id: '464f156f-3d13-51c4-9091-aaaddb508b1e', name: 'Brew Bunker', subtitle: 'Bellandur · Coffee'),
    SeededPersona(id: 'b4ed8964-6baf-504f-bbff-e0c941d5a158', name: 'Spice Route Kitchen', subtitle: 'Whitefield · Used Oil'),
    SeededPersona(id: '59e2b756-30e9-5178-aaa4-d69225fe877a', name: 'Dosa Junction', subtitle: 'Basavanagudi · Used Oil'),
    SeededPersona(id: '73e7d757-6fea-53ed-895c-3fa071ba8fd1', name: 'Grand Hebbal Hotel', subtitle: 'Hebbal · 2 filling bins'),
    SeededPersona(id: 'ba22f255-5c3f-5bfe-ab7c-556338d978dd', name: 'TechPark Canteen', subtitle: 'Electronic City · Contaminated'),
  ];

  static const List<SeededPersona> seededBuyers = [
    SeededPersona(id: '1b307bc6-4056-5c66-a14f-5dc1691f4d09', name: 'GreenPeel Naturals', subtitle: 'Cosmetics · Peenya', recommendedCategory: 'CITRUS_PEEL'),
    SeededPersona(id: 'a8378dc5-cb0a-5ade-ac4c-10a54aa72f85', name: 'BioFuel Bengaluru', subtitle: 'Biodiesel · Hosur Road', recommendedCategory: 'USED_OIL'),
    SeededPersona(id: 'f5e4d3a0-0c43-5eec-8df7-2544a6015864', name: 'Myco Farms', subtitle: 'Mushroom Farm · Yelahanka', recommendedCategory: 'COFFEE_GROUNDS'),
  ];

  final ApiClient api;
  String kitchenId = '';
  String buyerId = '';
  /// Optional host/IP used when rendering QR codes for mobile phones on LAN
  /// (e.g. 192.168.1.25 when laptop browser is on localhost).
  String mobilePublicHost = _detectInitialLanHost();
  bool showGuideStrip = true;
  bool triedShortageCheck = false;
  bool visitedImpactAfterComplete = false;
  bool darkMode = false;
  void toggleTheme() {
    darkMode = !darkMode;
    notifyListeners();
  }

  void toggleGuideStrip([bool? value]) {
    showGuideStrip = value ?? !showGuideStrip;
    notifyListeners();
  }

  void setMobilePublicHost(String host) {
    final clean = host.trim().replaceAll(RegExp(r'^https?://'), '').split('/').first.split(':').first;
    if (mobilePublicHost != clean) {
      mobilePublicHost = clean;
      notifyListeners();
    }
  }

  static String _detectInitialLanHost() {
    final host = Uri.base.host;
    if (host.isEmpty || host == 'localhost' || host == '127.0.0.1' || host == '0.0.0.0') {
      return '';
    }
    return host;
  }

  static String get suggestedDefaultApiUrl {
    final host = Uri.base.host;
    if (host.isNotEmpty &&
        host != 'localhost' &&
        host != '127.0.0.1' &&
        host != '0.0.0.0' &&
        (Uri.base.scheme == 'http' || Uri.base.scheme == 'https')) {
      return 'http://$host:8000';
    }
    return 'http://127.0.0.1:8000';
  }

  /// True only for user-initiated fetches (connect, manual reload).
  bool loading = false;

  /// True while background (event-driven / fallback poll) refetches run.
  bool refreshing = false;
  bool connected = false;
  String? error;
  ApiFailure? lastFailure;
  Map<String, dynamic> health = {};
  List<Map<String, dynamic>> categories = [];
  Map<String, dynamic>? kitchen;
  List<Map<String, dynamic>> bins = [];
  Map<String, dynamic> wallet = {};
  Map<String, dynamic> report = {};
  String? reportKitchenId;
  bool reportLoaded = false;
  Map<String, dynamic>? scan;
  Map<String, dynamic>? order;
  Map<String, dynamic>? route;
  String? activeOrderId;
  bool poolLoaded = false;
  bool kitchenLoaded = false;
  bool walletLoaded = false;
  final List<Map<String, dynamic>> telemetry = [];

  /// Inbound realtime events, newest first, capped at 50.
  final List<ActivityItem> activity = [];
  int unreadActivity = 0;

  /// Orders visited during this session (in-memory only).
  final List<RecentOrder> recentOrders = [];

  /// `source` values carried by QC_COMPLETED events, keyed by bin id.
  final Map<String, String> verdictSourceByBin = {};

  DateTime? rateLimitedUntil;
  bool socketOpen = false;

  /// Session-only guards so the first-run `/` -> `/ops` and first-connect
  /// `/ops` -> `/` redirects each fire at most once per session and never trap
  /// the user.
  bool initialRedirectHandled = false;
  bool initialConnectRedirectHandled = false;

  /// Auto-connects on app boot only when `API_BASE_URL` was compiled in.
  void bootIfConfigured() {
    if (!configured) return;
    initialRedirectHandled = true;
    unawaited(refreshAll(userInitiated: true));
    _connectRealtime();
  }

  @visibleForTesting
  void handleInboundEventForTest(Map<String, dynamic> event) =>
      _handleEvent(event);

  @visibleForTesting
  void resetSessionForTest() {
    _reconnectTimer?.cancel();
    _reconnectTimer = null;
    _pollTimer?.cancel();
    _pollTimer = null;
    _warmTimer?.cancel();
    _warmTimer = null;
    _rateTimer?.cancel();
    _rateTimer = null;
    for (final t in _debounceTimers.values) {
      t.cancel();
    }
    _debounceTimers.clear();
    _debounceCompleters.clear();
    _eventSub?.cancel();
    _eventSub = null;
    _logSub?.cancel();
    _logSub = null;
    _events?.sink.close();
    _events = null;
    _logs?.sink.close();
    _logs = null;
    _openScanBinId = null;
    _openScanSig = null;

    darkMode = false;
    loading = false;
    refreshing = false;
    connected = false;
    error = null;
    lastFailure = null;
    health = {};
    categories = [];
    kitchen = null;
    bins = [];
    wallet = {};
    report = {};
    reportKitchenId = null;
    reportLoaded = false;
    scan = null;
    order = null;
    route = null;
    activeOrderId = null;
    poolLoaded = false;
    kitchenLoaded = false;
    walletLoaded = false;
    telemetry.clear();
    activity.clear();
    unreadActivity = 0;
    recentOrders.clear();
    verdictSourceByBin.clear();
    rateLimitedUntil = null;
    socketOpen = false;
    initialRedirectHandled = false;
    initialConnectRedirectHandled = false;
    mobilePublicHost = _detectInitialLanHost();
    showGuideStrip = true;
    triedShortageCheck = false;
    visitedImpactAfterComplete = false;
    api.baseUrl = const String.fromEnvironment('API_BASE_URL');
    kitchenId = const String.fromEnvironment('DEMO_KITCHEN_ID');
    buyerId = const String.fromEnvironment('DEMO_BUYER_ID');
  }

  void markShortageTested() {
    if (!triedShortageCheck) {
      triedShortageCheck = true;
      notifyListeners();
    }
  }

  void markImpactVisited() {
    final status = (order?['order'] as Map?)?['status']?.toString() ?? order?['status']?.toString();
    if (status == 'COMPLETED' && !visitedImpactAfterComplete) {
      visitedImpactAfterComplete = true;
      notifyListeners();
    }
  }

  Future<void> connectQuickSandbox() => configure(
        baseUrl: api.baseUrl.isNotEmpty ? api.baseUrl : suggestedDefaultApiUrl,
        kitchenUuid: kitchenId.isNotEmpty ? kitchenId : defaultKitchenId,
        buyerUuid: buyerId.isNotEmpty ? buyerId : defaultBuyerId,
      );

  Future<void> switchKitchen(String newKitchenId) async {
    final nextId = newKitchenId.trim();
    if (nextId.isEmpty) return;
    kitchenId = nextId;
    kitchen = null;
    bins = [];
    wallet = {};
    report = {};
    reportKitchenId = null;
    kitchenLoaded = false;
    walletLoaded = false;
    reportLoaded = false;
    notifyListeners();
    if (!connected) return;
    await Future.wait([refreshKitchen(), refreshWalletAndReport()]);
  }

  void switchBuyer(String newBuyerId) {
    buyerId = newBuyerId.trim();
    notifyListeners();
  }

  /// Extracts an internal GoRouter location `/scan/<binId>?sig=...` from a
  /// backend QR URL or user-pasted URL. Never exposes raw sig as UI text.
  static String? extractScanLocation(String rawUrl) {
    final trimmed = rawUrl.trim();
    if (trimmed.isEmpty) return null;
    final parsed = Uri.tryParse(trimmed);
    if (parsed == null) return null;
    var path = parsed.path;
    if ((path.isEmpty || path == '/') && parsed.fragment.isNotEmpty) {
      final fragUri = Uri.tryParse(parsed.fragment);
      if (fragUri != null) {
        var fragPath = fragUri.path;
        if (!fragPath.startsWith('/')) fragPath = '/$fragPath';
        if (!fragPath.startsWith('/scan/')) return null;
        return fragPath + (fragUri.hasQuery ? '?${fragUri.query}' : '');
      }
    }
    if (!path.startsWith('/scan/')) return null;
    return path + (parsed.hasQuery ? '?${parsed.query}' : '');
  }

  /// Rewrites a backend-issued QR URL for real phone scanning on the LAN when
  /// [mobilePublicHost] (or a non-localhost `Uri.base.host`) is known, and
  /// embeds `api` and `kid` query parameters so a mobile browser auto-connects.
  String buildMobileQrUrl(String rawQrUrl) {
    final parsed = Uri.tryParse(rawQrUrl);
    if (parsed == null) return rawQrUrl;

    final targetHost = mobilePublicHost.isNotEmpty
        ? mobilePublicHost
        : ((Uri.base.host.isNotEmpty &&
                Uri.base.host != 'localhost' &&
                Uri.base.host != '127.0.0.1')
            ? Uri.base.host
            : parsed.host);

    final targetPort = Uri.base.hasPort && Uri.base.port != 0
        ? Uri.base.port
        : (parsed.hasPort ? parsed.port : 3000);
    final targetScheme = (Uri.base.scheme == 'https' || Uri.base.scheme == 'http')
        ? Uri.base.scheme
        : (parsed.scheme.isNotEmpty ? parsed.scheme : 'http');

    final params = Map<String, String>.from(parsed.queryParameters);
    if (api.baseUrl.isNotEmpty) {
      final apiUri = Uri.tryParse(api.baseUrl);
      if (apiUri != null) {
        final apiIsLocal = apiUri.host == 'localhost' || apiUri.host == '127.0.0.1';
        final phoneApi = (apiIsLocal && targetHost != 'localhost' && targetHost != '127.0.0.1')
            ? apiUri.replace(host: targetHost).toString()
            : api.baseUrl;
        params['api'] = phoneApi;
      }
    }
    if (kitchenId.isNotEmpty) {
      params['kid'] = kitchenId;
    }

    return parsed
        .replace(
          scheme: targetScheme,
          host: targetHost,
          port: targetPort,
          queryParameters: params,
        )
        .toString();
  }

  String? preferredScanRoute() {
    for (final b in bins) {
      final s = b['state']?.toString();
      if ((s == 'FILLING' || s == 'CONTAMINATED_LOCKED') && b['qr_url'] != null) {
        return extractScanLocation(b['qr_url'].toString());
      }
    }
    for (final b in bins) {
      if (b['category'] == 'CITRUS_PEEL' && b['qr_url'] != null) {
        return extractScanLocation(b['qr_url'].toString());
      }
    }
    for (final b in bins) {
      if (b['qr_url'] != null) {
        return extractScanLocation(b['qr_url'].toString());
      }
    }
    return null;
  }

  Future<String?> fetchSignedScanRouteForBin({
    required String kitchenUuid,
    required String binUuid,
  }) async {
    final data = await api.get('/kitchens/$kitchenUuid/bins');
    final list = _mapList(data['bins']);
    for (final b in list) {
      if (b['id']?.toString() == binUuid && b['qr_url'] != null) {
        return extractScanLocation(b['qr_url'].toString());
      }
    }
    return null;
  }

  List<LoopStepGuide> buildLoopSteps() {
    Map<String, dynamic>? citrusBin;
    for (final b in bins) {
      if (b['category'] == 'CITRUS_PEEL') {
        citrusBin = b;
        break;
      }
    }
    final binState = citrusBin?['state']?.toString() ?? 'EMPTY_SANITIZED';
    final hasFillingOrBeyond = bins.any((b) =>
        const {'FILLING', 'QC_PENDING', 'CONTAMINATED_LOCKED', 'VERIFIED_PURE', 'LOCKED_IN_POOL', 'IN_TRANSIT'}
            .contains(b['state']));
    final hasVerifiedBin = bins.any((b) =>
        const {'VERIFIED_PURE', 'LOCKED_IN_POOL', 'IN_TRANSIT'}.contains(b['state']));
    final activeStatus = (order?['order'] as Map?)?['status']?.toString() ?? order?['status']?.toString();
    final hasOrder = activeOrderId != null && order != null;
    final orderCompleted = activeStatus == 'COMPLETED';

    final step0Done = connected;
    final step1Done = connected && (hasOrder || hasFillingOrBeyond);
    final step2Done = connected && (hasOrder || hasVerifiedBin);
    final step3Done = connected && hasOrder;
    final step4Done = connected && orderCompleted;
    final earned = num.tryParse('${wallet['total_earned_inr'] ?? 0}') ?? 0;
    final hasTxns = wallet['transactions'] is List && (wallet['transactions'] as List).isNotEmpty;
    final step5Done = connected &&
        orderCompleted &&
        visitedImpactAfterComplete &&
        (earned > 0 || hasTxns);

    final scanLoc = preferredScanRoute() ?? '/scan/demo';
    final orderLoc = activeOrderId != null ? '/orders/$activeOrderId' : '/orders/demo';

    return [
      LoopStepGuide(
        step: 0,
        role: 'Operator',
        title: 'Connect backend',
        instruction: 'Connect API URL and seeded Kitchen & Buyer UUIDs (1-click quick connect ready).',
        ctaLabel: 'Open Demo Operations',
        route: '/ops',
        completed: step0Done,
      ),
      LoopStepGuide(
        step: 1,
        role: 'Kitchen Manager',
        title: 'Generate waste supply',
        instruction: 'Click "Demo: 94 orange juices" and Sync POS sales → moves ${citrusBin?['label'] ?? 'Bin #01'} from $binState to FILLING.',
        ctaLabel: 'Go to Kitchen Supply',
        route: '/kitchen',
        completed: step1Done,
      ),
      LoopStepGuide(
        step: 2,
        role: 'Kitchen Staff',
        title: 'Run AI purity check',
        instruction: 'Open the bin QR (on this screen or via phone camera) and submit a photo or clean sample (>=95%).',
        ctaLabel: 'Scan & Verify Bin',
        route: scanLoc,
        completed: step2Done,
      ),
      LoopStepGuide(
        step: 3,
        role: 'Bulk Buyer',
        title: 'Place a bulk order',
        instruction: 'Choose material & quantity (e.g. 50 kg Demo Citrus Peel) to lock whole bins and build a route.',
        ctaLabel: 'Open Buyer Marketplace',
        route: '/buyer',
        completed: step3Done,
      ),
      LoopStepGuide(
        step: 4,
        role: 'Driver',
        title: 'Confirm driver pickups',
        instruction: 'Tap "Driver: Scan & Pickup" on each collection stop (or scan stop QR on mobile) until complete.',
        ctaLabel: 'Open Orders & Routes',
        route: orderLoc,
        completed: step4Done,
      ),
      LoopStepGuide(
        step: 5,
        role: 'Auditor / Kitchen',
        title: 'View earnings & ESG proof',
        instruction: 'Check credited payouts, CO2 estimate, Save as PDF, and Verify SHA-256 ledger chain.',
        ctaLabel: 'Open Wallet & Impact',
        route: '/impact',
        completed: step5Done,
      ),
    ];
  }

  LoopStepGuide get activeLoopStep {
    final steps = buildLoopSteps();
    for (final s in steps) {
      if (!s.completed) return s;
    }
    return steps.last;
  }

  WebSocketChannel? _events;
  WebSocketChannel? _logs;
  StreamSubscription? _eventSub;
  StreamSubscription? _logSub;
  Timer? _reconnectTimer;
  Timer? _pollTimer;
  Timer? _warmTimer;
  Timer? _rateTimer;
  int _retrySeconds = 1;
  bool _resyncOnOpen = false;
  String? _openScanBinId;
  String? _openScanSig;
  final Map<String, Timer> _debounceTimers = {};
  final Map<String, Completer<void>> _debounceCompleters = {};

  bool get configured => api.baseUrl.isNotEmpty;

  int get rateLimitSecondsLeft {
    final until = rateLimitedUntil;
    if (until == null) return 0;
    final left = until.difference(DateTime.now()).inMilliseconds;
    return left <= 0 ? 0 : (left / 1000).ceil();
  }

  bool get rateLimited => rateLimitSecondsLeft > 0;

  Future<void> configure({required String baseUrl, required String kitchenUuid, required String buyerUuid}) async {
    api.baseUrl = baseUrl;
    kitchenId = kitchenUuid.trim();
    buyerId = buyerUuid.trim();
    await refreshAll(userInitiated: true);
    _resyncOnOpen = false;
    _connectRealtime();
  }

  /// Full refetch. Reserved for connect, manual reload, socket resync and
  /// DEMO_RESET — every other event refetches only what it affects.
  Future<void> refreshAll({bool userInitiated = false}) async {
    if (!configured) {
      connected = false;
      notifyListeners();
      return;
    }
    if (userInitiated) {
      loading = true;
    } else {
      refreshing = true;
    }
    error = null;
    lastFailure = null;
    notifyListeners();
    try {
      health = await api.get('/system/health');
      await Future.wait([
        _fetchPool(),
        if (kitchenId.isNotEmpty) _fetchKitchen(),
        if (kitchenId.isNotEmpty) _fetchWallet(),
      ]);
      if (activeOrderId != null) await _fetchOrder(activeOrderId!);
      connected = true;
      _scheduleWarmRetry();
    } on ApiFailure catch (e) {
      lastFailure = e;
      error = copyFor(e.code).title;
      connected = false;
      _scheduleWarmRetry();
    } catch (e) {
      lastFailure = asFailure(e);
      error = 'Could not reach the backend. It may be waking up; retry shortly.';
      connected = false;
      _scheduleWarmRetry();
    } finally {
      loading = false;
      refreshing = false;
      notifyListeners();
    }
  }

  Future<void> refreshHealth() async {
    if (!configured) return;
    try {
      health = await api.get('/system/health');
      notifyListeners();
    } catch (_) {}
    _scheduleWarmRetry();
  }

  void _scheduleWarmRetry() {
    _warmTimer?.cancel();
    if (health['status'] == 'warming_up') {
      _warmTimer = Timer(const Duration(seconds: 5), refreshHealth);
    }
  }

  Future<void> _fetchPool() async {
    final data = await api.get('/pool/summary');
    categories = _mapList(data['categories']);
    poolLoaded = true;
  }

  Future<void> _fetchKitchen() async {
    final targetKitchen = kitchenId;
    final targetBase = api.baseUrl;
    if (targetKitchen.isEmpty) return;
    final data = await api.get('/kitchens/$targetKitchen/bins');
    if (kitchenId != targetKitchen || api.baseUrl != targetBase) return;
    kitchen = data['kitchen'] is Map ? Map<String, dynamic>.from(data['kitchen']) : null;
    bins = _mapList(data['bins']);
    kitchenLoaded = true;
  }

  Future<void> _fetchWallet() async {
    final targetKitchen = kitchenId;
    final targetBase = api.baseUrl;
    if (targetKitchen.isEmpty) return;
    final data = await api.get('/kitchens/$targetKitchen/wallet');
    if (kitchenId != targetKitchen || api.baseUrl != targetBase) return;
    wallet = data;
    walletLoaded = true;
  }

  Future<void> _fetchOrder(String id) async {
    final targetBase = api.baseUrl;
    final data = await Future.wait([api.get('/orders/$id'), api.get('/orders/$id/route')]);
    if (activeOrderId != id || api.baseUrl != targetBase) return;
    order = data[0];
    route = data[1];
    _rememberOrder(id, data[0]);
  }

  Future<void> refreshPool() async {
    await _fetchPool();
    notifyListeners();
  }

  Future<void> refreshKitchen() async {
    if (kitchenId.isEmpty) return;
    await _fetchKitchen();
    notifyListeners();
  }

  Future<void> refreshWallet() async {
    if (kitchenId.isEmpty) return;
    await _fetchWallet();
    notifyListeners();
  }

  /// Collapses bursts: every call within 400ms of the last one for the same
  /// key shares a single request.
  Future<void> _debounced(String key, Future<void> Function() run) {
    _debounceTimers[key]?.cancel();
    final completer = _debounceCompleters.putIfAbsent(key, () => Completer<void>());
    _debounceTimers[key] = Timer(const Duration(milliseconds: 400), () async {
      _debounceTimers.remove(key);
      final c = _debounceCompleters.remove(key);
      try {
        await run();
        c?.complete();
      } catch (e, s) {
        c?.completeError(e, s);
      }
    });
    return completer.future;
  }

  Future<void> _pool() => _debounced('pool', refreshPool);
  Future<void> _kitchen() => _debounced('kitchen', refreshKitchen);
  Future<void> _wallet() => _debounced('wallet', refreshWallet);
  Future<void> _order(String id) {
    if (id != activeOrderId) return Future.value();
    return _debounced('order', () async {
      if (id != activeOrderId) return;
      await _fetchOrder(id);
      if (id == activeOrderId) notifyListeners();
    });
  }
  Future<void> _scanRefresh() {
    final id = _openScanBinId;
    final sig = _openScanSig;
    if (id == null || sig == null) return Future.value();
    return _debounced('scan', () async {
      await scanBin(id, sig);
    });
  }

  void _background(Future<void> future) {
    refreshing = true;
    future.catchError((_) {}).whenComplete(() {
      if (_debounceTimers.isEmpty) {
        refreshing = false;
        notifyListeners();
      }
    });
  }

  Future<Map<String, dynamic>> syncPos(List<Map<String, dynamic>> items, {String? retryKey}) async {
    final result = await api.syncPos(kitchenId: kitchenId, items: items, retryKey: retryKey);
    await Future.wait([_kitchen(), _pool()]).catchError((_) => <void>[]);
    return result;
  }

  /// The scan page registers the bin it is showing so QC_COMPLETED can
  /// refresh it. The signature stays in memory and is never logged.
  void openScan(String binId, String signature) {
    _openScanBinId = binId;
    _openScanSig = signature;
  }

  void closeScan(String binId) {
    if (_openScanBinId == binId) {
      _openScanBinId = null;
      _openScanSig = null;
    }
  }

  Future<Map<String, dynamic>> scanBin(String binId, String signature) async {
    final data = await api.get('/scan/$binId', query: {'sig': signature});
    if (_openScanBinId == null || _openScanBinId == binId) {
      scan = data;
      notifyListeners();
    }
    return data;
  }

  Future<Map<String, dynamic>> verify({required String binId, required String signature, String? sampleId, Uint8List? imageBytes, String? fileName}) async {
    final result = await api.verifyBin(binId: binId, signature: signature, sampleId: sampleId, imageBytes: imageBytes, fileName: fileName);
    final source = result['source']?.toString();
    if (source != null) verdictSourceByBin[binId] = source;
    await Future.wait([
      _kitchen(),
      _pool(),
      if (_openScanBinId == binId) _scanRefresh(),
    ]).catchError((_) => <void>[]);
    return result;
  }

  Future<Map<String, dynamic>> placeOrder(String category, double quantity) async {
    final result = await api.postJson('/orders', {'buyer_id': buyerId, 'category': category, 'required_kg': quantity});
    final id = (result['order'] as Map?)?['id']?.toString();
    if (id != null) _rememberOrder(id, result);
    unawaited(_pool().catchError((_) {}));
    return result;
  }

  Future<void> refreshOrder(String id) async {
    activeOrderId = id;
    await _fetchOrder(id);
    notifyListeners();
  }

  void _rememberOrder(String id, Map<String, dynamic> detail) {
    final header = detail['order'] is Map ? Map<String, dynamic>.from(detail['order']) : <String, dynamic>{};
    recentOrders.removeWhere((o) => o.id == id);
    recentOrders.insert(
      0,
      RecentOrder(
        id: id,
        category: header['category']?.toString(),
        requiredKg: toNum(header['required_kg']),
        status: header['status']?.toString(),
      ),
    );
    if (recentOrders.length > 10) recentOrders.removeLast();
  }

  Future<Map<String, dynamic>> pickup(String binId, String signature) async {
    final result = await api.confirmPickup(binId, signature);
    final orderId = result['order_id']?.toString();
    if (orderId != null && orderId.isNotEmpty) activeOrderId = orderId;
    await Future.wait([
      if (activeOrderId != null) _order(activeOrderId!),
      _kitchen(),
      _pool(),
      _wallet(),
    ]).catchError((_) => <void>[]);
    return result;
  }

  Future<void> refreshWalletAndReport() async {
    final targetKitchen = kitchenId;
    final targetBase = api.baseUrl;
    if (targetKitchen.isEmpty) return;
    final values = await Future.wait([
      api.get('/kitchens/$targetKitchen/wallet'),
      api.get('/kitchens/$targetKitchen/esg-report'),
    ]);
    if (kitchenId != targetKitchen || api.baseUrl != targetBase) return;
    wallet = values[0];
    walletLoaded = true;
    report = values[1];
    reportKitchenId = targetKitchen;
    reportLoaded = true;
    notifyListeners();
  }

  Future<Map<String, dynamic>> verifyLedger(String binId) => api.get('/bins/$binId/ledger/verify');

  Future<void> resetDemo() async {
    await api.postEmpty('/system/reset-demo');
    _clearOrders();
    await refreshAll(userInitiated: true);
  }

  void _clearOrders() {
    activeOrderId = null;
    order = null;
    route = null;
    recentOrders.clear();
    verdictSourceByBin.clear();
    triedShortageCheck = false;
    visitedImpactAfterComplete = false;
  }

  void markActivityRead() {
    if (unreadActivity == 0) return;
    unreadActivity = 0;
    notifyListeners();
  }

  void _onApiFailure(ApiFailure failure) {
    if (failure.code != 'RATE_LIMITED' && failure.statusCode != 429) return;
    final seconds = failure.retryAfterSeconds ?? 5;
    rateLimitedUntil = DateTime.now().add(Duration(seconds: seconds));
    _rateTimer?.cancel();
    _rateTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!rateLimited) {
        t.cancel();
        rateLimitedUntil = null;
      }
      notifyListeners();
    });
    notifyListeners();
  }

  // ---------------------------------------------------------------- realtime

  void _handleEvent(Map<String, dynamic> event) {
    final name = event['event']?.toString() ?? '';
    if (name == 'PING') {
      _events?.sink.add(jsonEncode({'event': 'PONG'}));
      return;
    }
    if (name.isEmpty) return;
    final data = event['data'] is Map ? Map<String, dynamic>.from(event['data']) : <String, dynamic>{};
    _recordActivity(name, data, event['ts']);

    switch (name) {
      case 'POS_SYNCED':
        _background(_kitchen());
      case 'BIN_STATE_CHANGED':
        _background(Future.wait([_kitchen(), _pool()]));
      case 'QC_COMPLETED':
        final binId = data['bin_id']?.toString();
        final source = data['source']?.toString();
        if (binId != null && source != null) verdictSourceByBin[binId] = source;
        _background(Future.wait([
          _kitchen(),
          _pool(),
          if (binId != null && binId == _openScanBinId) _scanRefresh(),
        ]));
      case 'POOL_UPDATED':
        _background(_pool());
      case 'ORDER_CREATED' || 'ORDER_ROUTED' || 'PICKUP_CONFIRMED' || 'ORDER_COMPLETED':
        _background(Future.wait([
          if (activeOrderId != null) _order(activeOrderId!),
          _pool(),
        ]));
      case 'WALLET_UPDATED':
        final kid = data['kitchen_id']?.toString();
        if (kid == null || kid == kitchenId) _background(_wallet());
      case 'DEMO_RESET':
        _clearOrders();
        refreshAll();
    }
  }

  void _recordActivity(String name, Map<String, dynamic> data, dynamic ts) {
    activity.insert(
      0,
      ActivityItem(
        ts: parseTs(ts) ?? DateTime.now(),
        event: name,
        sentence: describeEvent(name, data),
      ),
    );
    if (activity.length > 50) activity.removeLast();
    unreadActivity = (unreadActivity + 1).clamp(0, 99);
    notifyListeners();
  }

  String _binName(dynamic id) {
    final s = id?.toString();
    if (s == null || s.isEmpty) return 'Bin';
    for (final b in bins) {
      if (b['id']?.toString() == s && b['label'] != null) return b['label'].toString();
    }
    return 'Bin ${shortId(s)}';
  }

  /// Sentences use only fields present in the payload. When a payload has
  /// nothing but an id, only the id is shown.
  String describeEvent(String name, Map<String, dynamic> d) {
    switch (name) {
      case 'BIN_STATE_CHANGED':
        final from = d['from'];
        final to = d['to'];
        final arrow = from != null && to != null ? ' · $from → $to' : (to != null ? ' · $to' : '');
        final w = d['weight_kg'] != null ? ' · ${kg(d['weight_kg'])}' : '';
        return '${_binName(d['bin_id'])}$arrow$w';
      case 'QC_COMPLETED':
        final parts = <String>[_binName(d['bin_id'])];
        if (d['approved'] != null) parts.add(d['approved'] == true ? 'approved' : 'rejected');
        if (d['purity'] != null) parts.add('purity ${fixed2(d['purity'])}');
        final src = verdictSourceLabel(d['source']);
        if (src != null) parts.add(src);
        if (d['contaminants'] is List && (d['contaminants'] as List).isNotEmpty) {
          parts.add((d['contaminants'] as List).join(', '));
        }
        return parts.join(' · ');
      case 'POS_SYNCED':
        final cats = d['kg_by_category'];
        if (cats is Map && cats.isNotEmpty) {
          return 'POS sync · ${cats.entries.map((e) => '${categoryName(e.key)} +${kg(e.value)}').join(', ')}';
        }
        return d['kitchen_id'] != null ? 'POS sync · kitchen ${shortId(d['kitchen_id'])}' : 'POS sync';
      case 'POOL_UPDATED':
        final cat = d['category'] != null ? categoryName(d['category']) : 'Pool';
        return d['available_kg'] != null ? '$cat pool · ${kg(d['available_kg'])} available' : '$cat pool updated';
      case 'ORDER_CREATED':
        final parts = <String>['Order ${shortId(d['order_id'])} created'];
        if (d['kg'] != null) parts.add('${kg(d['kg'])} pooled');
        if (d['bin_count'] != null) parts.add('${d['bin_count']} bins');
        return parts.join(' · ');
      case 'ORDER_ROUTED':
        final parts = <String>['Order ${shortId(d['order_id'])} routed'];
        if (d['distance_km'] != null) parts.add('${fixed2(d['distance_km'])} km');
        if (d['source'] != null) parts.add('${d['source']}');
        return parts.join(' · ');
      case 'PICKUP_CONFIRMED':
        final parts = <String>['Pickup · ${_binName(d['bin_id'])}'];
        if (d['order_id'] != null) parts.add('order ${shortId(d['order_id'])}');
        if (d['remaining'] != null) parts.add('${d['remaining']} stops remaining');
        return parts.join(' · ');
      case 'ORDER_COMPLETED':
        return 'Order ${shortId(d['order_id'])} completed';
      case 'WALLET_UPDATED':
        if (d['balance_inr'] != null) {
          return 'Wallet · balance ${money(d['balance_inr'])}';
        }
        return d['kitchen_id'] != null
            ? 'Wallet · kitchen ${shortId(d['kitchen_id'])}'
            : 'Wallet';
      case 'SCAN_OPENED':
        return 'Scan opened · ${_binName(d['bin_id'])}';
      case 'DEMO_RESET':
        return 'Demo data reset to seed state';
      default:
        if (d.isEmpty) return name;
        final summary = d.entries
            .map((e) => '${e.key}: ${e.value}')
            .join(' · ');
        return '$name · $summary';
    }
  }

  void _connectRealtime() {
    if (!configured) return;
    _reconnectTimer?.cancel();
    final uri = Uri.parse(api.baseUrl);
    final wsScheme = uri.scheme == 'https' ? 'wss' : 'ws';
    final root = uri.replace(scheme: wsScheme, path: '', query: null, fragment: null).toString().replaceFirst(RegExp(r'/$'), '');
    _eventSub?.cancel();
    _logSub?.cancel();
    _events?.sink.close();
    _logs?.sink.close();
    try {
      _events = WebSocketChannel.connect(Uri.parse('$root/api/v1/ws/events'));
      _logs = WebSocketChannel.connect(Uri.parse('$root/api/v1/system/logs/stream'));
    } catch (_) {
      _onSocketDown();
      return;
    }
    _eventSub = _events!.stream.listen((message) {
      try {
        _handleEvent(Map<String, dynamic>.from(jsonDecode(message.toString()) as Map));
      } catch (_) {}
    }, onError: (_) => _onSocketDown(), onDone: _onSocketDown);
    _logSub = _logs!.stream.listen((message) {
      try {
        telemetry.insert(0, Map<String, dynamic>.from(jsonDecode(message.toString())));
        if (telemetry.length > 200) telemetry.removeLast();
        notifyListeners();
      } catch (_) {}
    }, onError: (_) {});
    final eventsChannel = _events;
    eventsChannel!.ready.then((_) {
      if (_events != eventsChannel) return;
      _retrySeconds = 1;
      socketOpen = true;
      _pollTimer?.cancel();
      _pollTimer = null;
      if (_resyncOnOpen) refreshAll();
      _resyncOnOpen = false;
      notifyListeners();
    }).catchError((_) {
      if (_events != eventsChannel) return;
      _onSocketDown();
    });
  }

  void _onSocketDown() {
    final wasOpen = socketOpen;
    socketOpen = false;
    _resyncOnOpen = true;
    _startFallbackPoll();
    _scheduleReconnect();
    if (wasOpen) notifyListeners();
  }

  /// Polling exists only as a 10s fallback while the events socket is down.
  void _startFallbackPoll() {
    if (_pollTimer != null || !configured) return;
    _pollTimer = Timer.periodic(const Duration(seconds: 10), (_) {
      if (socketOpen) {
        _pollTimer?.cancel();
        _pollTimer = null;
        return;
      }
      _background(Future.wait([_pool(), if (kitchenId.isNotEmpty) _kitchen()]));
    });
  }

  void _scheduleReconnect() {
    _reconnectTimer?.cancel();
    _reconnectTimer = Timer(Duration(seconds: _retrySeconds), _connectRealtime);
    _retrySeconds = (_retrySeconds * 2).clamp(1, 10).toInt();
  }

  List<Map<String, dynamic>> _mapList(dynamic value) => value is List ? value.whereType<Map>().map((e) => Map<String, dynamic>.from(e)).toList() : <Map<String, dynamic>>[];

  @override
  void dispose() {
    _reconnectTimer?.cancel();
    _pollTimer?.cancel();
    _warmTimer?.cancel();
    _rateTimer?.cancel();
    for (final t in _debounceTimers.values) {
      t.cancel();
    }
    _eventSub?.cancel();
    _logSub?.cancel();
    _events?.sink.close();
    _logs?.sink.close();
    super.dispose();
  }
}
