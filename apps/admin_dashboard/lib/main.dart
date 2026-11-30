import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/material.dart';
import 'package:uniqalbi_design_system/design_system.dart';

import 'app.dart';
import 'firebase_options.dart';

/// Initialize in a branded gate so the first frame is immediate on web and
/// Android, even when Firebase's platform channel is slow.
Future<void> _initializeFirebase() async {
  if (Firebase.apps.isEmpty) {
    await Firebase.initializeApp(options: DefaultFirebaseOptions.currentPlatform);
  }
}

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(StartupGate<void>(
    initializer: _initializeFirebase,
    message: 'Starting UniQalbi Admin…',
    ready: (_) => const AdminApp(),
  ));
}
