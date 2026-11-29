import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:uniqalbi_design_system/design_system.dart';

import '../domain/provider_policy.dart';

/// Shows a university's real name from the live public catalog instead of a
/// raw document ID.
class UniversityLabel extends StatelessWidget {
  const UniversityLabel({super.key, required this.universityId});

  final String universityId;

  @override
  Widget build(BuildContext context) {
    if (universityId.isEmpty) return const Text('University: Not assigned');
    return StreamBuilder<DocumentSnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance.collection('universities').doc(universityId).snapshots(),
      builder: (context, snapshot) {
        final data = snapshot.data?.data();
        final name = data?['name'] as String?;
        final label = (name != null && name.trim().isNotEmpty) ? name : humanizeServiceKey(universityId);
        return Text('University: $label');
      },
    );
  }
}

class ModerationStatusChip extends StatelessWidget {
  const ModerationStatusChip({super.key, required this.status});

  final String status;

  @override
  Widget build(BuildContext context) {
    final normalized = status.toLowerCase();
    final color = switch (normalized) {
      'approved' => Colors.green,
      'pending' => Colors.orange,
      'rejected' || 'removed' => Colors.red,
      'disabled' => Colors.grey,
      _ => Colors.blueGrey,
    };
    return Chip(
      avatar: CircleAvatar(backgroundColor: color, radius: 4),
      label: Text(
        approvalStatusLabel(status),
        style: TextStyle(color: color, fontWeight: FontWeight.w600, fontSize: 12),
      ),
      backgroundColor: color.withValues(alpha: 0.12),
      side: BorderSide(color: color.withValues(alpha: 0.35)),
    );
  }
}

class StatCard extends StatelessWidget {
  const StatCard({
    super.key,
    required this.icon,
    required this.value,
    required this.label,
  });

  final IconData icon;
  final String value;
  final String label;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 190,
      child: GlassCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(icon, color: AppColors.primaryOrange),
            const SizedBox(height: 10),
            Text(value, style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800)),
            const SizedBox(height: 2),
            Text(label, style: const TextStyle(color: Colors.grey)),
          ],
        ),
      ),
    );
  }
}

/// Constrains wide content on desktop while remaining full-width on mobile.
class ResponsiveContent extends StatelessWidget {
  const ResponsiveContent({super.key, required this.child, this.maxWidth = 1100});

  final Widget child;
  final double maxWidth;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.topCenter,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: child,
      ),
    );
  }
}
