import 'package:flutter/material.dart';

import 'uniqalbi_logo.dart';

/// Turns raw framework/plugin failures into short, actionable copy.
///
/// Startup screens must never show raw cast/null errors (for example
/// "Null value") to a user; those are development details, not guidance.
String friendlyStartupError(Object? error) {
  final raw = error?.toString().trim() ?? '';
  if (raw.isEmpty) return 'Please check your connection and try again.';
  final lower = raw.toLowerCase();
  if (lower.contains('null check operator') ||
      lower.contains("type 'null'") ||
      lower.contains('null value') ||
      lower.contains('null is not a subtype') ||
      lower.contains('not a subtype of type')) {
    return 'A required value was not ready. Please retry or restart the app.';
  }
  if (lower.contains('permission') ||
      lower.contains('unauthorized') ||
      lower.contains('forbidden') ||
      lower.contains('403')) {
    return 'Your account does not have access to this feature.';
  }
  if (lower.contains('network') ||
      lower.contains('socket') ||
      lower.contains('timeout') ||
      lower.contains('offline') ||
      lower.contains('unavailable')) {
    return 'Check your internet connection and try again.';
  }
  final oneLine = raw.replaceAll(RegExp(r'\s+'), ' ');
  final detail =
      oneLine.length > 110 ? '${oneLine.substring(0, 107)}…' : oneLine;
  return 'UniQalbi could not start. $detail';
}

/// Branded first frame shown while an app initializes (Firebase, storage, …).
///
/// It is intentionally self-contained: no network calls, no heavy animation,
/// and no dependency on app-level providers, so it can render immediately.
class BrandedStartupScreen extends StatelessWidget {
  const BrandedStartupScreen({
    super.key,
    this.message = 'Starting UniQalbi…',
    this.error,
    this.onRetry,
  });

  final String message;
  final Object? error;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    final hasError = error != null;
    // This screen is the root widget before MaterialApp exists, and it can
    // also replace a failed frame. It must not depend on an ancestor
    // Directionality, Theme or MediaQuery, so it provides its own instead of
    // using Scaffold (which requires Directionality.of(context)).
    return Directionality(
      textDirection: TextDirection.ltr,
      child: Material(
        color: const Color(0xFFFFF6EF),
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const UniQalbiLogo(size: 88),
                const SizedBox(height: 20),
                const Text(
                  'UniQalbi',
                  style: TextStyle(
                    color: Color(0xFFFF6B00),
                    fontSize: 32,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 6),
                const Text(
                  'A New Generation of Student Solutions',
                  style: TextStyle(color: Color(0xFF7A5B4B), fontSize: 13),
                  textAlign: TextAlign.center,
                ),
                const SizedBox(height: 28),
                if (hasError)
                  Text(
                    '$message\n${friendlyStartupError(error)}',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: Color(0xFFB3261E)),
                  )
                else ...[
                  const SizedBox(
                    width: 24,
                    height: 24,
                    child: CircularProgressIndicator(
                      color: Color(0xFFFF6B00),
                      strokeWidth: 2.5,
                    ),
                  ),
                  const SizedBox(height: 14),
                  Text(message,
                      style: const TextStyle(color: Color(0xFF7A5B4B))),
                ],
                if (onRetry != null) ...[
                  const SizedBox(height: 20),
                  FilledButton(
                    onPressed: onRetry,
                    child: const Text('Retry'),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Last-resort UI for an uncaught build/layout error. It is intentionally
/// self-contained: an error boundary cannot rely on app providers or themes.
class BrandedErrorScreen extends StatelessWidget {
  const BrandedErrorScreen({
    super.key,
    this.error,
    this.message = 'UniQalbi hit a snag',
    this.onRetry,
  });

  final Object? error;
  final String message;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    return BrandedStartupScreen(
      message: message,
      error: error,
      onRetry: onRetry,
    );
  }
}

/// Installs a branded [ErrorWidget.builder] so a frame-one exception paints a
/// recognisable UniQalbi error state instead of Flutter's grey/blank screen.
void installBrandedErrorBuilder() {
  ErrorWidget.builder = (FlutterErrorDetails details) =>
      BrandedErrorScreen(error: details.exception);
}

/// Compact inline variant for short-lived states (e.g. auth restoration)
/// that should not hide the rest of the screen.
class BrandedProgress extends StatelessWidget {
  const BrandedProgress({super.key, this.message = 'Loading…'});

  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0xFFFFF6EF),
        borderRadius: BorderRadius.circular(999),
        border:
            Border.all(color: const Color(0xFFFF6B00).withValues(alpha: 0.25)),
        boxShadow: [
          BoxShadow(
            color: const Color(0xFFFF6B00).withValues(alpha: 0.12),
            blurRadius: 12,
          ),
        ],
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const UniQalbiLogo(size: 22, radius: 6, semanticLabel: ''),
          const SizedBox(width: 8),
          const SizedBox(
            width: 14,
            height: 14,
            child: CircularProgressIndicator(
              color: Color(0xFFFF6B00),
              strokeWidth: 2,
            ),
          ),
          const SizedBox(width: 10),
          Text(message,
              style: const TextStyle(fontSize: 12, color: Color(0xFF7A5B4B))),
        ],
      ),
    );
  }
}

/// Runs [initializer] before showing [ready], while displaying a branded
/// splash on the very first frame. Retrying calls the initializer again.
class StartupGate<T> extends StatefulWidget {
  const StartupGate({
    super.key,
    required this.initializer,
    required this.ready,
    this.message = 'Starting UniQalbi…',
  });

  final Future<T> Function() initializer;
  final Widget Function(T value) ready;
  final String message;

  @override
  State<StartupGate<T>> createState() => _StartupGateState<T>();
}

class _StartupGateState<T> extends State<StartupGate<T>> {
  late Future<T> _startup;

  @override
  void initState() {
    super.initState();
    _startup = widget.initializer();
  }

  void _retry() {
    setState(() {
      _startup = widget.initializer();
    });
  }

  /// `T=void` and nullable results are legitimate for Firebase initialization.
  /// A non-nullable `T` with no data is a bug: surface it as a branded retry
  /// instead of throwing a raw cast error during build.
  T _valueOf(Object? data) {
    if (data is T) return data;
    if (data == null && null is T) return data as T;
    throw StateError('Initialization finished without a usable result.');
  }

  Widget _startupError(Object? error) => BrandedStartupScreen(
        message: '${widget.message} failed',
        error: error,
        onRetry: _retry,
      );

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<T>(
      future: _startup,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.done) {
          if (snapshot.hasError) return _startupError(snapshot.error);
          try {
            return widget.ready(_valueOf(snapshot.data));
          } catch (error) {
            return _startupError(error);
          }
        }
        return BrandedStartupScreen(message: widget.message);
      },
    );
  }
}
