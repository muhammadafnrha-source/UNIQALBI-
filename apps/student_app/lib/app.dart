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

class UniQalbiApp extends ConsumerWidget {
  const UniQalbiApp({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Any uncaught build/layout exception renders a visible red error state
    // instead of Flutter's grey error screen (or an apparently blank page).
    ErrorWidget.builder = _globalErrorBuilder;
    final router = ref.watch(appRouterProvider);
    final themeMode = ref.watch(themeModeProvider);
    // Start background replay of writes that were queued while offline.
    ref.watch(syncServiceProvider);
    return MaterialApp.router(
      title: AppConstants.appName,
      debugShowCheckedModeBanner: false,
      theme: AppTheme.light(),
      darkTheme: AppTheme.dark(),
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

/// Wires FCM topic selection and notification opens to GoRouter. Kept as a
/// widget so streams are cancelled with the app lifecycle.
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

  @override
  void initState() {
    super.initState();
    final service = ref.read(notificationServiceProvider);
    unawaited(service.init());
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
    final university = ref.read(selectedUniversityProvider).value;
    unawaited(service.setUniversityTopic(university?.id));
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    // Auth can resolve after the first frame; keep the topic in sync either way.
    final university = ref.read(selectedUniversityProvider).value;
    unawaited(ref.read(notificationServiceProvider).setUniversityTopic(university?.id));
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
    ref.listen(selectedUniversityProvider, (_, next) {
      unawaited(ref.read(notificationServiceProvider).setUniversityTopic(next.value?.id));
    });
    ref.listen(authUidProvider, (previous, next) {
      if (previous?.value != null && next.value == null) {
        unawaited(ref.read(notificationServiceProvider).setUniversityTopic(null));
      }
    });
    if (uid.isLoading) {
      return Stack(
        children: [widget.child, const ColoredBox(color: Color(0x22FFFFFF), child: Center(child: CircularProgressIndicator()))],
      );
    }
    return widget.child;
  }
}

final themeModeProvider = StateProvider<ThemeMode>((ref) => ThemeMode.system);
final appRouterProvider = Provider<GoRouter>((ref) => buildRouter(ref));
