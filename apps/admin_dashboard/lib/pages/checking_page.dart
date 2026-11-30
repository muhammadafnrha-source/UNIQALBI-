import 'package:flutter/material.dart';
import 'package:uniqalbi_design_system/design_system.dart';

class AdminCheckingPage extends StatelessWidget {
  const AdminCheckingPage({super.key});

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      backgroundColor: Color(0xFFFFF6EF),
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            UniQalbiLogo(size: 88),
            SizedBox(height: 20),
            Text(
              'UniQalbi',
              style: TextStyle(color: Color(0xFFFF6B00), fontSize: 28, fontWeight: FontWeight.w800),
            ),
            SizedBox(height: 24),
            CircularProgressIndicator(color: Color(0xFFFF6B00)),
            SizedBox(height: 16),
            Text('Verifying administrator access...', style: TextStyle(color: Color(0xFF7A5B4B))),
          ],
        ),
      ),
    );
  }
}
