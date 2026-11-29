import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uniqalbi_design_system/design_system.dart';
import '../../services/transport_service.dart';

class TransportScreen extends ConsumerStatefulWidget {
  const TransportScreen({super.key});
  @override
  ConsumerState<TransportScreen> createState() => _TransportScreenState();
}

class _TransportScreenState extends ConsumerState<TransportScreen> {
  bool _booking = false;

  @override
  Widget build(BuildContext context) {
    final svc = ref.watch(transportServiceProvider);
    return Scaffold(
      appBar: const GlassAppBar(title: 'Transportation'),
      body: FutureBuilder<List<Map<String, dynamic>>>(
        future: svc.getSchedules(),
        builder: (ctx, snap) {
          if (snap.connectionState == ConnectionState.waiting) return const LoadingState();
          if (snap.hasError) return ErrorState(message: '${snap.error}');
          final items = snap.data ?? [];
          if (items.isEmpty) return const EmptyState(title: 'No trips available', subtitle: 'Transport schedules will appear here', icon: Icons.directions_bus_outlined);
          return ListView.builder(
            padding: const EdgeInsets.all(16),
            itemCount: items.length,
            itemBuilder: (_, i) {
              final s = items[i];
              final fare = int.tryParse('${s['fareMinor'] ?? 0}') ?? 0;
              final booked = int.tryParse('${s['bookedSeats'] ?? 0}') ?? 0;
              final cap = int.tryParse('${s['seatCapacity'] ?? 0}') ?? 0;
              return GlassCard(child: ListTile(
                leading: const Icon(Icons.directions_bus, color: Color(0xFFFF6B00)),
                title: Text('Trip ${s['id']?.toString().substring(0, 8) ?? ''}'),
                subtitle: Text('Seats: $booked/$cap • LKR ${(fare / 100).toStringAsFixed(2)}'),
                trailing: _booking ? const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2)) : ElevatedButton(
                  onPressed: () async {
                    setState(() => _booking = true);
                    try {
                      final b = await svc.createBooking({'scheduleId': s['id'], 'seats': [1], 'universityId': 'uni-1'});
                      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Booked: ${b['id']}')));
                    } catch (e) {
                      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Booking failed: $e')));
                    } finally {
                      if (mounted) setState(() => _booking = false);
                    }
                  },
                  child: const Text('Book'),
                ),
              ));
            },
          );
        },
      ),
    );
  }
}
