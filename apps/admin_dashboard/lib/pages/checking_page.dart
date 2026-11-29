import 'package:flutter/material.dart';

class AdminCheckingPage extends StatelessWidget {
  const AdminCheckingPage({super.key});

  @override
  Widget build(BuildContext context) {
    return const Scaffold(
      body: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            CircularProgressIndicator(),
            SizedBox(height: 16),
            Text('Verifying administrator access...'),
          ],
        ),
      ),
    );
  }
}
