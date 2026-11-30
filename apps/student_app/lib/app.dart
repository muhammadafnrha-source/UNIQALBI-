// apps/student_app/lib/app.dart
import 'dart:async';

import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:go_router/go_router.dart';
import 'package:uniqalbi_design_system/design_system.dart';
import 'package:uniqalbi_core/core.dart';
import 'package:flutter_gen/gen_l10n/app_localizations.dart';

import 'router/app_router.dart';
import 'services/notification_service.dart';
import 'services/sync_service.dart';
import 'features/university/university_providers.dart';
import 'utils/app_helpers.dart';

// Theme construction is relatively expensive; build it once, not per frame.
final ThemeData _lightTheme = AppTheme.light();
final ThemeData _darkTheme = AppTheme.dark();

/// Called from `main()` before `runApp()` so any build exception has a visible
/// branded error state instead of Flutter's grey/blank screen.
void installGlobalErrorBuilder() {
  ErrorWidget.builder = _globalErrorBuilder;
}

class UniQalbiApp extends ConsumerWidget {
  const UniQalbiApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final router = ref.watch(appRouterProvider);
    final themeMode = ref.watch(themeModeProvider);
    return MaterialApp.router(
      title: AppConstants.appName,
      debugShowCheckedModeBanner: false,
      theme: _lightTheme,
      darkTheme: _darkTheme,
      themeMode: themeMode,
      routerConfig: router,
      builder: (context, child) => NotificationBootstrap(
        router: router,
        child: child ?? const SizedBox.shrink(),
      ),
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const [
        Locale('en'),
        Locale('ta'),
        Locale('si'),
      ],
    );
  }
}

Widget _globalErrorBuilder(FlutterErrorDetails details) {
  final message = details.exceptionAsString();
  return Directionality(
    textDirection: TextDirection.ltr,
    child: Material(
      color: const Color(0xFFFFEBEE),
      child: ErrorState(
        message: 'Something went wrong: $message',
      ),
    ),
  );
}

/// Wires notification opens to GoRouter. Expensive startup work is deferred
/// until after the first frame; topic changes follow the user document
/// directly, so the whole university catalog is never awaited here.
class NotificationBootstrap extends ConsumerStatefulWidget {
  const NotificationBootstrap({super.key, required this.router, required this.child});

  final GoRouter router;
  final Widget child;

  @override
  ConsumerState<NotificationBootstrap> createState() => _NotificationBootstrapState();
}

class _NotificationBootstrapState extends ConsumerState<NotificationBootstrap> {
  StreamSubscription<Map<String, dynamic>>? _opened;
  StreamSubscription<RemoteMessage>? _foreground;
  String? _lastUniversityTopic;
  bool _topicInitialized = false;

  @override
  void initState() {
    super.initState();
    final service = ref.read(notificationServiceProvider);
    _opened = service.opened.listen((data) {
      final resolved = notificationRoute(data);
      widget.router.go(resolved['route']!);
    });
    _foreground = service.foreground.listen((message) {
      if (!mounted) return;
      final title = message.notification?.title ?? 'UniQalbi';
      final body = message.notification?.body ?? '';
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$title: $body')));
    });

    // Permission prompts, local notification setup and offline replay must
    // never delay the first Flutter frame.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(_startDeferredServices());
    });
  }

  Future<void> _startDeferredServices() async {
    ref.read(syncServiceProvider);
    await ref.read(notificationServiceProvider).init();
    if (!mounted) return;
    _syncUniversityTopic(
      ref.read(currentUserDocProvider).value?.data()?['universityId'] as String?,
    );
  }

  /// One topic update per actual value change; no duplicate calls from
  /// `initState`, `didChangeDependencies` and multiple provider listeners.
  void _syncUniversityTopic(String? universityId) {
    if (_topicInitialized && universityId == _lastUniversityTopic) return;
    _topicInitialized = true;
    _lastUniversityTopic = universityId;
    unawaited(ref.read(notificationServiceProvider).setUniversityTopic(universityId));
  }

  @override
  void dispose() {
    _opened?.cancel();
    _foreground?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final uid = ref.watch(authUidProvider);
    ref.listen(currentUserDocProvider, (_, next) {
      if (next.hasValue) {
        _syncUniversityTopic(next.value?.data()?['universityId'] as String?);
      }
    });

    return Stack(
      children: [
        widget.child,
        if (uid.isLoading)
          const Positioned(
            left: 0,
            right: 0,
            bottom: 24,
            child: Center(
              child: BrandedProgress(message: 'Restoring your session…'),
            ),
          ),
      ],
    );
  }
}

final themeModeProvider = StateProvider<ThemeMode>((ref) => ThemeMode.system);
final appRouterProvider = Provider<GoRouter>((ref) => buildRouter(ref));
