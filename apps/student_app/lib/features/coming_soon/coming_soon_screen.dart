// apps/student_app/lib/features/coming_soon/coming_soon_screen.dart
import 'package:flutter/material.dart';
import 'package:uniqalbi_design_system/design_system.dart';

class ComingSoonScreen extends StatelessWidget {
  final String serviceKey;
  const ComingSoonScreen({super.key, required this.serviceKey});
  @override
  Widget build(BuildContext context) {
    final isKalbi = serviceKey == 'kalbi_ai';
    return Scaffold(
      appBar: GlassAppBar(title: isKalbi ? 'Kalbi AI' : 'Drone Delivery'),
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(isKalbi ? Icons.auto_awesome : Icons.flight, size: 80, color: const Color(0xFFFF6B00)),
              const SizedBox(height: 16),
              Text(isKalbi ? 'Kalbi AI' : 'Drone Delivery', style: const TextStyle(fontSize: 26, fontWeight: FontWeight.w800)),
              const SizedBox(height: 8),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
                decoration: BoxDecoration(color: const Color(0xFFFF6B00), borderRadius: BorderRadius.circular(999)),
                child: const Text('COMING SOON', style: TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 12)),
              ),
              const SizedBox(height: 16),
              Text(
                isKalbi ? 'Your AI learning assistant — question answering, assignment guidance, exam prep and more.' : 'Campus drone delivery for food and essentials.',
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.grey),
              ),
              const SizedBox(height: 24),
              GlassButton(label: 'Notify Me', onPressed: () {}),
            ],
          ),
        ),
      ),
    );
  }
}
