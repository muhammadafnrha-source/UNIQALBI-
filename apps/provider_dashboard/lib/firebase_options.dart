import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;
import 'package:flutter/foundation.dart' show kIsWeb;

class DefaultFirebaseOptions {
  static FirebaseOptions get currentPlatform {
    if (kIsWeb) return web;
    throw UnsupportedError('Provider dashboard is web-only');
  }

  static const FirebaseOptions web = FirebaseOptions(
    apiKey: 'AIzaSyANI_AuvMK1ONgYqqJG6kEWHco8MK5C10A',
    appId: '1:942711889257:web:be95b52922cbdfd90131f8',
    messagingSenderId: '942711889257',
    projectId: 'uniqalbi-dev',
    authDomain: 'uniqalbi-dev.firebaseapp.com',
    storageBucket: 'uniqalbi-dev.firebasestorage.app',
  );
}
