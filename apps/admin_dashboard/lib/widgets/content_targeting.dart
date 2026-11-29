// University targeting picker for banners and announcements.
// An empty selection means "all universities" per the platform contract.
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

class UniversityTargetingField extends StatelessWidget {
  final List<String> selected;
  final ValueChanged<List<String>> onChanged;
  final bool enabled;

  const UniversityTargetingField({
    super.key,
    required this.selected,
    required this.onChanged,
    this.enabled = true,
  });

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot>(
      stream: FirebaseFirestore.instance.collection('universities').snapshots(),
      builder: (context, snapshot) {
        final docs = snapshot.data?.docs ?? const <QueryDocumentSnapshot>[];
        final options = <String>[
          for (final id in selected)
            if (!docs.any((d) => d.id == id)) id,
          ...docs.map((d) => d.id),
        ];
        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            InputDecorator(
              decoration: const InputDecoration(
                labelText: 'Target universities',
                helperText: 'No selection = visible to all universities',
                border: OutlineInputBorder(),
              ),
              child: Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  FilterChip(
                    label: const Text('All universities'),
                    selected: selected.isEmpty,
                    onSelected: enabled
                        ? (_) => onChanged(const <String>[])
                        : null,
                  ),
                  ...options.map((id) {
                    final data = docs
                        .where((d) => d.id == id)
                        .map((d) => d.data() as Map<String, dynamic>?)
                        .firstOrNull;
                    return FilterChip(
                      label: Text('${data?['name'] ?? id}'),
                      selected: selected.contains(id),
                      onSelected: enabled
                          ? (value) {
                              final next = List<String>.from(selected);
                              if (value) {
                                if (!next.contains(id)) next.add(id);
                              } else {
                                next.remove(id);
                              }
                              onChanged(next);
                            }
                          : null,
                    );
                  }),
                ],
              ),
            ),
            if (snapshot.hasError)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: Text(
                  'Could not load universities: ${snapshot.error}',
                  style: TextStyle(color: Theme.of(context).colorScheme.error, fontSize: 12),
                ),
              ),
          ],
        );
      },
    );
  }
}
