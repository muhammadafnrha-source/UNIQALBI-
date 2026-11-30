import 'package:flutter/material.dart';

import 'uniqalbi_logo.dart';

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
    return Scaffold(
      backgroundColor: const Color(0xFFFFF6EF),
      body: Center(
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
                  '$message\n$error',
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
                Text(message, style: const TextStyle(color: Color(0xFF7A5B4B))),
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
    );
  }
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
        border: Border.all(color: const Color(0xFFFF6B00).withValues(alpha: 0.25)),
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
          Text(message, style: const TextStyle(fontSize: 12, color: Color(0xFF7A5B4B))),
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

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<T>(
      future: _startup,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.done) {
          if (snapshot.hasError) {
            return BrandedStartupScreen(
              message: '${widget.message} failed',
              error: snapshot.error,
              onRetry: _retry,
            );
          }
          return widget.ready(snapshot.data as T);
        }
        return BrandedStartupScreen(message: widget.message);
      },
    );
  }
}
