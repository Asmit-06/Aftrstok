import 'dart:async' show unawaited;

import 'package:material_ui/material_ui.dart';

import 'app.dart';
import 'core/tokens.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  unawaited(ensureWebFontsLoaded());
  runApp(const LoopKitchenApp());
  appState.bootIfConfigured();
}
