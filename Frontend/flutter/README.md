# Flutter Web implementation

This directory is the Flutter Web source implementation aligned to the supplied frontend documents. The lightweight root-level `index.html`/`app.js` site remains available as the runnable browser preview; the Flutter source is the documented target client.

## Run / build

With Flutter 3.24+ installed:

```bash
cd loopkitchen-frontend/flutter
flutter pub get
flutter run -d chrome \
  --dart-define=API_BASE_URL=https://your-api-host \
  --dart-define=DEMO_KITCHEN_ID=<seeded-kitchen-uuid> \
  --dart-define=DEMO_BUYER_ID=<seeded-buyer-uuid>
```

For a web release build, use `flutter build web --release` with the same `--dart-define` values. Configure your static host to rewrite deep links to `index.html`, enable HTTPS for camera access, and configure API CORS and WebSocket origins.

Seed IDs must be copied from the backend seed output. No IDs or signing secrets are guessed or compiled into the app. `API_BASE_URL` is the only non-identity build config described by the original architecture; the two optional IDs select the seeded demo workspace.

## Implemented areas

- `go_router` deep links for the overview, kitchen, buyer, signed scan, order, impact and ops screens.
- Shared REST client and standard API error parsing.
- Kitchen bin list with QR rendering from backend `qr_url`, POS sync with idempotency key, image/sample verification and server-driven scan action.
- Buyer verified-supply summary and backend order request with structured shortage handling.
- Order and route reads, pickup flow, wallet/ESG PDF rendering, ledger verification and reset.
- Separate domain-event and telemetry WebSockets; REST refresh after events/reconnect and periodic pool/bin polling.
- Responsive navigation, mobile-first scan, camera/gallery selection, backend-only mutation results, and honest simulation/report language.

Flutter and Dart CLIs are not installed in this workspace, so this source was not compiled here. Run `flutter pub get`, `dart format lib`, `flutter analyze`, and `flutter test` in a Flutter environment before deployment, then validate against the live `/openapi.json` and seeded demo data.
