// Live university selector shared by admin lists. Reads the public
// `universities` Firestore collection; it never writes privileged data.
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';

class UniversityFilter extends StatelessWidget {
  static const allUniversities = '__all_universities__';

  final String? value;
  final ValueChanged<String?> onChanged;
  final bool enabled;
  final double width;
  final List<Map<String, dynamic>>? testUniversities;

  const UniversityFilter({
    super.key,
    this.value,
    required this.onChanged,
    this.enabled = true,
    this.width = 220,
    this.testUniversities,
  });

  Widget _build(
    BuildContext context,
    String selected,
    List<DropdownMenuItem<String>> items,
  ) {
    return SizedBox(
      width: width,
      child: DropdownButtonFormField<String>(
        isDense: true,
        isExpanded: true,
        value: selected,
        decoration: const InputDecoration(
          labelText: 'University',
          border: OutlineInputBorder(),
          isDense: true,
        ),
        items: items,
        onChanged:
            enabled ? (next) => onChanged(next == allUniversities ? null : next) : null,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final selected = value == null || value!.isEmpty ? allUniversities : value!;
    final injected = testUniversities;
    if (injected != null) {
      final ids = injected
          .map((u) => '${u['id'] ?? ''}')
          .where((id) => id.isNotEmpty)
          .toList();
      final items = <DropdownMenuItem<String>>[
        const DropdownMenuItem<String>(
          value: allUniversities,
          child: Text('All universities'),
        ),
        if (selected != allUniversities && !ids.contains(selected))
          DropdownMenuItem<String>(value: selected, child: Text(selected)),
        ...injected.map((u) {
          final id = '${u['id'] ?? ''}';
          return DropdownMenuItem<String>(
            value: id,
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 180),
              child: Text('${u['name'] ?? id}', overflow: TextOverflow.ellipsis),
            ),
          );
        }),
      ];
      return _build(context, selected, items);
    }
    return StreamBuilder<QuerySnapshot>(
      stream: FirebaseFirestore.instance.collection('universities').snapshots(),
      builder: (context, snapshot) {
        final docs = snapshot.data?.docs ?? const <QueryDocumentSnapshot>[];
        final ids = docs.map((d) => d.id).toList();
        final items = <DropdownMenuItem<String>>[
          const DropdownMenuItem<String>(
            value: allUniversities,
            child: Text('All universities'),
          ),
          if (selected != allUniversities && !ids.contains(selected))
            DropdownMenuItem<String>(value: selected, child: Text(selected)),
          ...docs.map((doc) {
            final data = doc.data() as Map<String, dynamic>? ?? const <String, dynamic>{};
            return DropdownMenuItem<String>(
              value: doc.id,
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 180),
                child: Text(
                  '${data['name'] ?? doc.id}',
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            );
          }),
        ];
        return _build(context, selected, items);
      },
    );
  }
}
