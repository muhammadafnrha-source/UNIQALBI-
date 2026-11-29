// University-scoped accommodation listings and Worker-backed request form.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uniqalbi_design_system/design_system.dart';

import '../../services/accommodation_service.dart';
import '../../services/worker_data.dart';
import '../../utils/app_helpers.dart';
import '../university/university_providers.dart';

class AccommodationScreen extends ConsumerStatefulWidget {
  const AccommodationScreen({super.key});

  @override
  ConsumerState<AccommodationScreen> createState() => _AccommodationScreenState();
}

class _AccommodationScreenState extends ConsumerState<AccommodationScreen> {
  String? _type;
  final _maxPriceCtrl = TextEditingController();
  bool _requesting = false;

  static const _types = <String?>[null, 'hostel', 'apartment', 'shared_room', 'homestay'];

  @override
  void dispose() {
    _maxPriceCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final universityId = ref.watch(currentUserDocProvider).value?.data()?['universityId'] as String? ?? '';
    final listings = ref.watch(accommodationListingsProvider((
      universityId: universityId,
      type: _type,
      maxPrice: int.tryParse(_maxPriceCtrl.text.trim()),
    )));

    return Scaffold(
      appBar: const GlassAppBar(title: 'Accommodation'),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Row(
              children: [
                Expanded(
                  child: DropdownButtonFormField<String?>(
                    value: _type,
                    decoration: const InputDecoration(labelText: 'Type', border: OutlineInputBorder()),
                    items: [
                      for (final type in _types)
                        DropdownMenuItem(value: type, child: Text(type ?? 'All types')),
                    ],
                    onChanged: (value) => setState(() => _type = value),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextField(
                    controller: _maxPriceCtrl,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'Max LKR / month',
                      border: OutlineInputBorder(),
                    ),
                    onSubmitted: (_) => setState(() {}),
                  ),
                ),
              ],
            ),
          ),
          if (universityId.isEmpty)
            const Padding(
              padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
              child: Text('Select your university to see verified listings.', style: TextStyle(color: Colors.orange)),
            ),
          Expanded(
            child: RefreshIndicator(
              onRefresh: () async => ref.invalidate(accommodationListingsProvider((
                universityId: universityId,
                type: _type,
                maxPrice: int.tryParse(_maxPriceCtrl.text.trim()),
              ))),
              child: listings.when(
                loading: () => const LoadingState(),
                error: (error, _) => ErrorState(
                  message: 'Could not load listings: $error',
                  onRetry: () => ref.invalidate(accommodationListingsProvider((
                    universityId: universityId,
                    type: _type,
                    maxPrice: int.tryParse(_maxPriceCtrl.text.trim()),
                  ))),
                ),
                data: (rows) {
                  final items = workerDocs(rows);
                  if (items.isEmpty) {
                    return const EmptyState(
                      title: 'No listings yet',
                      subtitle: 'Accommodation listings will appear here',
                      icon: Icons.home_outlined,
                    );
                  }
                  return ListView.builder(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: const EdgeInsets.all(16),
                    itemCount: items.length,
                    itemBuilder: (_, i) => _listingCard(items[i]),
                  );
                },
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _listingCard(Map<String, dynamic> listing) {
    final price = workerMinor(listing['priceMinor']);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: GlassCard(
        child: ListTile(
          leading: const Icon(Icons.home, color: Color(0xFFFF6B00)),
          title: Text('${listing['title'] ?? 'Listing'}'),
          subtitle: Text(
            'LKR ${(price / 100).toStringAsFixed(2)}/month • ${listing['type'] ?? ''}'
            ' • ${listing['location'] ?? ''}',
          ),
          trailing: _requesting
              ? const SizedBox(width: 24, height: 24, child: CircularProgressIndicator(strokeWidth: 2))
              : ElevatedButton(
                  onPressed: () => _showRequestDialog(listing),
                  child: const Text('Request'),
                ),
        ),
      ),
    );
  }

  Future<void> _showRequestDialog(Map<String, dynamic> listing) async {
    final messageCtrl = TextEditingController(text: 'I am interested in this listing.');
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('Request this listing'),
        content: TextField(
          controller: messageCtrl,
          maxLines: 3,
          maxLength: 500,
          decoration: const InputDecoration(labelText: 'Message', border: OutlineInputBorder()),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(dialogContext, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(dialogContext, true), child: const Text('Send')),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _requesting = true);
    try {
      final result = await ref.read(accommodationServiceProvider).createRequest(
            accommodationRequestPayload(
              listingId: '${listing['id'] ?? ''}',
              message: messageCtrl.text,
            ),
          );
      if (mounted) {
        _show(result['queued'] == true
            ? 'Request queued — it will sync when you are back online.'
            : 'Request sent (${result['id'] ?? 'received'}).');
      }
    } catch (e) {
      if (mounted) _show('Could not send request: $e');
    } finally {
      if (mounted) setState(() => _requesting = false);
    }
  }

  void _show(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
  }
}
