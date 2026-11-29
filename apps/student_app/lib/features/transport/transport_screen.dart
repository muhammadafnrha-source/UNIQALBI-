// Transport schedules and bookings. Reads use the Worker-backed cache-aside
// service; the booking form always sends real schedule/university ids.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uniqalbi_design_system/design_system.dart';

import '../../services/transport_service.dart';
import '../../services/worker_data.dart';
import '../../utils/app_helpers.dart';
import '../university/university_providers.dart';

class TransportScreen extends ConsumerStatefulWidget {
  const TransportScreen({super.key});

  @override
  ConsumerState<TransportScreen> createState() => _TransportScreenState();
}

class _TransportScreenState extends ConsumerState<TransportScreen> {
  bool _booking = false;

  @override
  Widget build(BuildContext context) {
    final schedules = ref.watch(transportSchedulesProvider);
    final bookings = ref.watch(transportBookingsProvider);
    final universityId = ref.watch(currentUserDocProvider).value?.data()?['universityId'] as String? ?? '';

    return Scaffold(
      appBar: const GlassAppBar(title: 'Transportation'),
      body: RefreshIndicator(
        onRefresh: () async {
          ref.invalidate(transportSchedulesProvider);
          ref.invalidate(transportBookingsProvider);
        },
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(16),
          children: [
            if (universityId.isEmpty)
              const Padding(
                padding: EdgeInsets.only(bottom: 12),
                child: Text(
                  'Select your university before booking a trip.',
                  style: TextStyle(color: Colors.orange),
                ),
              ),
            _sectionTitle('Available trips'),
            const SizedBox(height: 8),
            schedules.when(
              loading: () => const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator())),
              error: (error, _) => ErrorState(
                message: 'Could not load trips: $error',
                onRetry: () => ref.invalidate(transportSchedulesProvider),
              ),
              data: (rows) {
                final items = workerDocs(rows);
                if (items.isEmpty) {
                  return const EmptyState(
                    title: 'No trips available',
                    subtitle: 'Transport schedules will appear here',
                    icon: Icons.directions_bus_outlined,
                  );
                }
                return Column(
                  children: [
                    for (final schedule in items)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: GlassCard(
                          child: ListTile(
                            leading: const Icon(Icons.directions_bus, color: Color(0xFFFF6B00)),
                            title: Text(
                              '${schedule['routeName'] ?? schedule['destination'] ?? 'Trip ${_shortId(schedule['id'])}'}',
                            ),
                            subtitle: Text(
                              'Seats ${workerMinor(schedule['bookedSeats'])}/${workerMinor(schedule['seatCapacity'])}'
                              ' • LKR ${(workerMinor(schedule['fareMinor']) / 100).toStringAsFixed(2)}',
                            ),
                            trailing: _booking
                                ? const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2))
                                : ElevatedButton(
                                    onPressed: () => _showBookingDialog(schedule),
                                    child: const Text('Book'),
                                  ),
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
            const SizedBox(height: 16),
            _sectionTitle('My bookings'),
            const SizedBox(height: 8),
            bookings.when(
              loading: () => const Padding(padding: EdgeInsets.all(24), child: Center(child: CircularProgressIndicator())),
              error: (error, _) => ErrorState(
                message: 'Could not load bookings: $error',
                onRetry: () => ref.invalidate(transportBookingsProvider),
              ),
              data: (rows) {
                final items = workerDocs(rows);
                if (items.isEmpty) {
                  return const Text('You have no bookings yet.', style: TextStyle(color: Colors.grey));
                }
                return Column(
                  children: [
                    for (final booking in items)
                      GlassCard(
                        child: ListTile(
                          title: Text('Trip ${_shortId(booking['scheduleId'])}'),
                          subtitle: Text(
                            '${booking['status'] ?? 'pending'} • Seats ${booking['seats'] ?? ''}'
                            ' • LKR ${(workerMinor(booking['totalMinor']) / 100).toStringAsFixed(2)}',
                          ),
                          trailing: TextButton(
                            onPressed: () => _cancel('${booking['id'] ?? ''}'),
                            child: const Text('Cancel'),
                          ),
                        ),
                      ),
                  ],
                );
              },
            ),
          ],
        ),
      ),
    );
  }

  Widget _sectionTitle(String title) => Text(title, style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w700));

  String _shortId(Object? value) {
    final id = '$value';
    return id.length > 8 ? id.substring(0, 8) : (id.isEmpty ? '—' : id);
  }

  Future<void> _showBookingDialog(Map<String, dynamic> schedule) async {
    final universityId = ref.read(currentUserDocProvider).value?.data()?['universityId'] as String? ?? '';
    if (universityId.isEmpty) {
      _show('Select your university before booking a trip.');
      return;
    }
    final seatsCtrl = TextEditingController(text: '1');
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Book this trip'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('Seats are numbered 1–${workerMinor(schedule['seatCapacity'])}.'),
            const SizedBox(height: 12),
            TextField(
              controller: seatsCtrl,
              keyboardType: TextInputType.number,
              decoration: const InputDecoration(
                labelText: 'Seat numbers (comma separated)',
                hintText: '2, 3',
                border: OutlineInputBorder(),
              ),
            ),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Confirm')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    final seats = parseSeatNumbers(seatsCtrl.text);
    if (seats.isEmpty) {
      _show('Enter at least one valid seat number.');
      return;
    }
    setState(() => _booking = true);
    try {
      final result = await ref.read(transportServiceProvider).createBooking(
            transportBookingPayload(
              scheduleId: '${schedule['id'] ?? ''}',
              seats: seats,
              universityId: universityId,
            ),
          );
      if (mounted) {
        _show(result['queued'] == true
            ? 'Booking queued — it will sync when you are back online.'
            : 'Booked (${result['id'] ?? 'request sent'}).');
      }
      ref.invalidate(transportSchedulesProvider);
      ref.invalidate(transportBookingsProvider);
    } catch (e) {
      if (mounted) _show('Booking failed: $e');
    } finally {
      if (mounted) setState(() => _booking = false);
    }
  }

  Future<void> _cancel(String id) async {
    if (id.isEmpty) return;
    try {
      await ref.read(transportServiceProvider).cancelBooking(id);
      ref.invalidate(transportBookingsProvider);
      ref.invalidate(transportSchedulesProvider);
      if (mounted) _show('Booking cancelled.');
    } catch (e) {
      if (mounted) _show('Could not cancel booking: $e');
    }
  }

  void _show(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }
}
