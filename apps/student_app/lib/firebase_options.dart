// lib/firebase_options.dart
import 'package:firebase_core/firebase_core.dart' show FirebaseOptions;
import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb, TargetPlatform;

class DefaultFirebaseOptions {
  static FirebaseOptions get currentPlatform {
    if (kIsWeb) return web;
    switch (defaultTargetPlatform) {
      case TargetPlatform.android: return android;
      case TargetPlatform.iOS: return ios;
      default: throw UnsupportedError('Unsupported platform');
    }
  }

  static const FirebaseOptions web = FirebaseOptions(
    apiKey: 'AIzaSyANI_AuvMK1ONgYqqJG6kEWHco8MK5C10A',
    appId: '1:942711889257:web:04a487c0d482053c0131f8',
    messagingSenderId: '942711889257',
    projectId: 'uniqalbi-dev',
    authDomain: 'uniqalbi-dev.firebaseapp.com',
    storageBucket: 'uniqalbi-dev.firebasestorage.app',
  );

  static const FirebaseOptions android = FirebaseOptions(
    apiKey: 'AIzaSyANI_AuvMK1ONgYqqJG6kEWHco8MK5C10A',
    appId: '1:942711889257:android:a7c5dd954c1ba7f70131f8',
    messagingSenderId: '942711889257',
    projectId: 'uniqalbi-dev',
    storageBucket: 'uniqalbi-dev.firebasestorage.app',
  );

  static const FirebaseOptions ios = FirebaseOptions(
    apiKey: 'AIzaSyANI_AuvMK1ONgYqqJG6kEWHco8MK5C10A',
    appId: '1:942711889257:ios:dbac9d919b7e8c350131f8',
    messagingSenderId: '942711889257',
    projectId: 'uniqalbi-dev',
    storageBucket: 'uniqalbi-dev.firebasestorage.app',
    iosBundleId: 'com.uniqalbi.student',
  );
}
