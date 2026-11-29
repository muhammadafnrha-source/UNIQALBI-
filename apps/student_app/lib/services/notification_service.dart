// apps/student_app/lib/services/notification_service.dart
import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart' show debugPrint, kIsWeb;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../utils/app_helpers.dart';

const _preferencesKey = 'uniqalbi.notification_preferences';

/// Notification preferences are a local device concern: the Worker contract
/// has no preferences endpoint yet. They are persisted and applied to the
/// foreground notification dispatcher immediately.
class NotificationPreferences {
  const NotificationPreferences({
    this.messages = true,
    this.orders = true,
    this.community = true,
    this.system = true,
  });

  final bool messages;
  final bool orders;
  final bool community;
  final bool system;

  bool enabledFor(String? type) {
    switch (type) {
      case 'message':
      case 'uniqsnap':
        return messages;
      case 'order':
      case 'booking':
      case 'payment':
        return orders;
      case 'community':
      case 'comment':
      case 'like':
        return community;
      default:
        return system;
    }
  }

  NotificationPreferences copyWith({
    bool? messages,
    bool? orders,
    bool? community,
    bool? system,
  }) {
    return NotificationPreferences(
      messages: messages ?? this.messages,
      orders: orders ?? this.orders,
      community: community ?? this.community,
      system: system ?? this.system,
    );
  }

  Map<String, dynamic> toJson() => {
        'messages': messages,
        'orders': orders,
        'community': community,
        'system': system,
      };

  factory NotificationPreferences.fromJson(Map<String, dynamic> json) {
    return NotificationPreferences(
      messages: json['messages'] as bool? ?? true,
      orders: json['orders'] as bool? ?? true,
      community: json['community'] as bool? ?? true,
      system: json['system'] as bool? ?? true,
    );
  }
}

class NotificationPreferencesStore {
  NotificationPreferencesStore({FlutterSecureStorage? storage})
      : _storage = storage ?? const FlutterSecureStorage();

  final FlutterSecureStorage _storage;

  Future<NotificationPreferences> read() async {
    try {
      final raw = await _storage.read(key: _preferencesKey);
      if (raw == null) return const NotificationPreferences();
      return NotificationPreferences.fromJson(_decode(raw));
    } catch (_) {
      return const NotificationPreferences();
    }
  }

  Map<String, dynamic> _decode(String raw) {
    // dart:convert-free decoding keeps this class easy to unit test.
    bool flag(String key) => raw.contains('"$key":true');
    return <String, dynamic>{
      'messages': flag('messages'),
      'orders': flag('orders'),
      'community': flag('community'),
      'system': flag('system'),
    };
  }

  Future<void> write(NotificationPreferences preferences) async {
    await _storage.write(key: _preferencesKey, value: _encode(preferences));
  }

  String _encode(NotificationPreferences p) =>
      '{"messages":${p.messages},"orders":${p.orders},"community":${p.community},"system":${p.system}}';
}

final notificationPreferencesStoreProvider = Provider<NotificationPreferencesStore>((ref) {
  return NotificationPreferencesStore();
});

final notificationPreferencesProvider = FutureProvider<NotificationPreferences>((ref) {
  return ref.watch(notificationPreferencesStoreProvider).read();
});

class NotificationPreferencesController {
  NotificationPreferencesController(this._ref);

  final Ref _ref;

  Future<void> update(NotificationPreferences preferences) async {
    await _ref.read(notificationPreferencesStoreProvider).write(preferences);
    _ref.invalidate(notificationPreferencesProvider);
  }
}

final notificationPreferencesControllerProvider =
    Provider<NotificationPreferencesController>((ref) => NotificationPreferencesController(ref));

class NotificationService {
  NotificationService({FirebaseMessaging? messaging, FlutterLocalNotificationsPlugin? localNotifications})
      : _messaging = messaging ?? FirebaseMessaging.instance,
        _local = localNotifications ?? FlutterLocalNotificationsPlugin(),
        _preferences = NotificationPreferencesStore();

  final FirebaseMessaging _messaging;
  final FlutterLocalNotificationsPlugin _local;
  final NotificationPreferencesStore _preferences;
  final StreamController<Map<String, dynamic>> _opened =
      StreamController<Map<String, dynamic>>.broadcast();
  final StreamController<RemoteMessage> _foreground =
      StreamController<RemoteMessage>.broadcast();
  String? _subscribedTopic;
  Future<void>? _initFuture;

  /// Notification opens (tap from terminated/background state) as plain data
  /// so the shell can route with GoRouter without a circular dependency.
  Stream<Map<String, dynamic>> get opened => _opened.stream;
  Stream<RemoteMessage> get foreground => _foreground.stream;

  /// Safe to call repeatedly: one shared future, and every failure (including
  /// permission prompts) is swallowed so the first frame is never held up.
  Future<void> init() {
    return _initFuture ??= _initialise();
  }

  Future<void> _initialise() async {
    try {
      await _initLocalNotifications();
      await _listenForMessages();
      final initial = await _messaging.getInitialMessage();
      if (initial != null && !_opened.isClosed) _opened.add(initial.data);
    } catch (e) {
      debugPrint('Push setup failed: $e');
    }
  }

  Future<void> _initLocalNotifications() async {
    if (kIsWeb) return;
    await _local.initialize(
      const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        iOS: DarwinInitializationSettings(
          requestAlertPermission: true,
          requestBadgePermission: true,
          requestSoundPermission: true,
        ),
      ),
      onDidReceiveNotificationResponse: (response) {
        if (response.payload != null && response.payload!.isNotEmpty) {
          _opened.add(<String, dynamic>{'route': response.payload});
        }
      },
    );
  }

  Future<void> _listenForMessages() async {
    FirebaseMessaging.onMessage.listen(_handleForeground);
    FirebaseMessaging.onMessageOpenedApp.listen((message) => _opened.add(message.data));
    _messaging.onTokenRefresh.listen(_saveToken);

    if (kIsWeb) {
      // Web requires a VAPID key and a user gesture. Without a dart-define the
      // token flow is skipped entirely; messages still arrive when subscribed.
      const vapid = String.fromEnvironment('FCM_VAPID_KEY');
      if (vapid.isEmpty) return;
      try {
        final settings = await _messaging.requestPermission();
        if (settings.authorizationStatus == AuthorizationStatus.authorized ||
            settings.authorizationStatus == AuthorizationStatus.provisional) {
          final token = await _messaging.getToken(vapidKey: vapid);
          if (token != null) await _saveToken(token);
        }
      } catch (e) {
        debugPrint('Web push setup skipped: $e');
      }
      return;
    }

    final settings = await _messaging.requestPermission(alert: true, badge: true, sound: true);
    if (settings.authorizationStatus == AuthorizationStatus.authorized ||
        settings.authorizationStatus == AuthorizationStatus.provisional) {
      final token = await _messaging.getToken();
      if (token != null) await _saveToken(token);
    }
  }

  Future<void> _saveToken(String token) async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return;
    await FirebaseFirestore.instance.collection('users').doc(uid).set({
      'fcmTokens': FieldValue.arrayUnion([token]),
      'updatedAt': FieldValue.serverTimestamp(),
    }, SetOptions(merge: true));
  }

  Future<void> _handleForeground(RemoteMessage message) async {
    _foreground.add(message);
    final prefs = await _preferences.read();
    if (!prefs.enabledFor(message.data['type'] as String?)) return;
    if (kIsWeb) return; // Browsers rely on in-app banner + FCM's own display.
    final notification = message.notification;
    if (notification == null) return;
    try {
      await _local.show(
        DateTime.now().millisecondsSinceEpoch ~/ 1000,
        notification.title ?? 'UniQalbi',
        notification.body ?? '',
        const NotificationDetails(
          android: AndroidNotificationDetails(
            'uniqalbi_general',
            'UniQalbi',
            channelDescription: 'Student updates',
            importance: Importance.max,
            priority: Priority.high,
          ),
          iOS: DarwinNotificationDetails(),
        ),
        payload: notificationRoute(message.data)['route'],
      );
    } catch (e) {
      debugPrint('Local notification failed: $e');
    }
  }

  /// Called whenever the selected university changes. Topic names are
  /// sanitised because FCM rejects spaces and reserved characters.
  Future<void> setUniversityTopic(String? universityId) async {
    final topic = universityId == null || universityId.isEmpty ? null : universityTopicFor(universityId);
    if (topic == _subscribedTopic) return;
    try {
      if (_subscribedTopic != null) await _messaging.unsubscribeFromTopic(_subscribedTopic!);
      if (topic != null) await _messaging.subscribeToTopic(topic);
      _subscribedTopic = topic;
    } catch (e) {
      debugPrint('Topic subscription failed: $e');
    }
  }

  void dispose() {
    _opened.close();
    _foreground.close();
  }
}

final notificationServiceProvider = Provider<NotificationService>((ref) {
  final service = NotificationService();
  ref.onDispose(service.dispose);
  return service;
});

// Background handler (must be top-level).
@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  // Firebase is initialised by main.dart's handler; no UI work is safe here.
}
