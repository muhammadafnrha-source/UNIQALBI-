import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uniqalbi_design_system/design_system.dart';
import '../../services/accommodation_service.dart';

class AccommodationScreen extends ConsumerStatefulWidget {
  const AccommodationScreen({super.key});
  @override
  ConsumerState<AccommodationScreen> createState() => _AccommodationScreenState();
}

class _AccommodationScreenState extends ConsumerState<AccommodationScreen> {
  bool _requesting = false;
  @override
  Widget build(BuildContext context) {
    final svc = ref.watch(accommodationServiceProvider);
    return Scaffold(
      appBar: const GlassAppBar(title: 'Accommodation'),
      body: FutureBuilder<List<Map<String, dynamic>>>(
        future: svc.getListings(),
        builder: (ctx, snap) {
          if (snap.connectionState == ConnectionState.waiting) return const LoadingState();
          if (snap.hasError) return ErrorState(message: '${snap.error}');
          final items = snap.data ?? [];
          if (items.isEmpty) return const EmptyState(title: 'No listings yet', subtitle: 'Accommodation listings will appear here', icon: Icons.home_outlined);
          return ListView.builder(
            padding: const EdgeInsets.all(16),
            itemCount: items.length,
            itemBuilder: (_, i) {
              final l = items[i];
              final price = int.tryParse('${l['priceMinor'] ?? 0}') ?? 0;
              return GlassCard(child: ListTile(
                leading: const Icon(Icons.home, color: Color(0xFFFF6B00)),
                title: Text(l['title'] ?? 'Listing'),
                subtitle: Text('LKR ${(price / 100).toStringAsFixed(2)}/month • ${l['type'] ?? ''}'),
                trailing: _requesting ? const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2)) : ElevatedButton(
                  onPressed: () async {
                    setState(() => _requesting = true);
                    try {
                      final r = await svc.createRequest({'listingId': l['id'], 'message': 'I am interested'});
                      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Request sent: ${r['id']}')));
                    } catch (e) {
                      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Failed: $e')));
                    } finally {
                      if (mounted) setState(() => _requesting = false);
                    }
                  },
                  child: const Text('Request'),
                ),
              ));
            },
          );
        },
      ),
    );
  }
}
