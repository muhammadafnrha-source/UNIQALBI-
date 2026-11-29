// apps/student_app/lib/features/profile/profile_screen.dart
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:uniqalbi_design_system/design_system.dart';

class ProfileScreen extends StatelessWidget {
  const ProfileScreen({super.key});
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: const GlassAppBar(title: 'Profile'),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const GlassCard(child: Row(children: [
            CircleAvatar(radius: 32, child: Icon(Icons.person)),
            SizedBox(width: 16),
            Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Student Name', style: TextStyle(fontWeight: FontWeight.w700, fontSize: 18)),
              Text('student@university.ac.lk', style: TextStyle(color: Colors.grey)),
            ]),
          ])),
          const SizedBox(height: 12),
          GlassCard(child: Column(children: [
            ListTile(leading: const Icon(Icons.settings), title: const Text('Settings'), onTap: () {}),
            ListTile(leading: const Icon(Icons.dark_mode), title: const Text('Theme'), onTap: () {}),
            ListTile(leading: const Icon(Icons.logout), title: const Text('Sign out'), onTap: () => context.go('/login')),
          ])),
        ],
      ),
    );
  }
}
