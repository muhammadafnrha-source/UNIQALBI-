// Unified listing review across all services. Every state change is sent to
// the audited `/admin/listings` Worker endpoint.
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:uniqalbi_design_system/design_system.dart';
import 'package:uniqalbi_shared_models/shared_models.dart';

import '../services/admin_api.dart';
import '../utils/admin_page_logic.dart';
import '../widgets/university_filter.dart';

class ListingsPage extends ConsumerStatefulWidget {
  const ListingsPage({super.key});

  @override
  ConsumerState<ListingsPage> createState() => _ListingsPageState();
}

class _ListingsPageState extends ConsumerState<ListingsPage> {
  final _search = TextEditingController();
  String _query = '';
  String? _universityId;
  String? _approvalFilter;
  List<Map<String, dynamic>> _listings = const [];
  bool _loading = true;
  String? _error;
  String? _busyId;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final items = await ref.read(adminApiProvider).listListings(
            universityId: _universityId,
            approvalStatus: _approvalFilter,
            search: _query,
          );
      if (!mounted) return;
      setState(() {
        _listings = items;
        _loading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _error = describeError(e);
        _loading = false;
      });
    }
  }

  Future<void> _edit(ServiceListing listing) async {
    final title = TextEditingController(text: listing.title);
    final description = TextEditingController(text: listing.description);
    final imageUrl = TextEditingController(text: listing.imageUrl);
    final categoryId = TextEditingController(text: listing.categoryId);
    final price = TextEditingController(
      text: (listing.originalPriceMinor / 100).toStringAsFixed(2),
    );
    final offerPrice = TextEditingController(
      text: listing.offerPriceMinor == null
          ? ''
          : (listing.offerPriceMinor! / 100).toStringAsFixed(2),
    );
    final ingredients = TextEditingController(text: joinCsvStrings(listing.ingredients));
    final allergens = TextEditingController(text: joinCsvStrings(listing.allergens));
    final variations = TextEditingController(text: joinNamePriceOptions(listing.variations));
    final addons = TextEditingController(text: joinNamePriceOptions(listing.addons));
    final stock = TextEditingController(text: listing.stock == null ? '' : '${listing.stock}');
    final prepTime = TextEditingController(
      text: listing.prepTimeMinutes == null ? '' : '${listing.prepTimeMinutes}',
    );
    final mealSchedule = TextEditingController(text: joinCsvStrings(listing.mealSchedule));
    final currency = TextEditingController(text: listing.currency);
    bool available = listing.available;
    bool saving = false;
    String? dialogError;
    final formKey = GlobalKey<FormState>();

    final saved = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: Text('Edit ${listing.title.isEmpty ? listing.id : listing.title}'),
          content: SizedBox(
            width: 520,
            child: SingleChildScrollView(
              child: Form(
                key: formKey,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    TextFormField(
                      controller: title,
                      enabled: !saving,
                      decoration: const InputDecoration(labelText: 'Title'),
                      validator: (v) => (v == null || v.trim().isEmpty) ? 'Required' : null,
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: description,
                      enabled: !saving,
                      maxLines: 3,
                      decoration: const InputDecoration(labelText: 'Description'),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: price,
                      enabled: !saving,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(
                        labelText: 'Original price (major units)',
                        helperText: 'The Worker validates and stores minor units.',
                      ),
                      validator: (v) => _validateMajorPrice(v?.trim() ?? ''),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: offerPrice,
                      enabled: !saving,
                      keyboardType: const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(
                        labelText: 'Offer price (optional)',
                        helperText: 'Effective price charged to students when set.',
                      ),
                      validator: (v) => _validateOfferPrice(v?.trim() ?? '', price.text),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: currency,
                      enabled: !saving,
                      decoration: const InputDecoration(labelText: 'Currency'),
                      validator: (v) => (v == null || v.trim().length != 3) ? 'Use a 3-letter code' : null,
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: categoryId,
                      enabled: !saving,
                      decoration: const InputDecoration(labelText: 'Category ID'),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: imageUrl,
                      enabled: !saving,
                      decoration: const InputDecoration(labelText: 'Image URL'),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: ingredients,
                      enabled: !saving,
                      decoration: const InputDecoration(
                        labelText: 'Ingredients',
                        helperText: 'Comma separated',
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: allergens,
                      enabled: !saving,
                      decoration: const InputDecoration(
                        labelText: 'Allergens',
                        helperText: 'Comma separated',
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: mealSchedule,
                      enabled: !saving,
                      decoration: const InputDecoration(
                        labelText: 'Meal schedule',
                        helperText: 'Comma separated',
                      ),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: TextFormField(
                            controller: stock,
                            enabled: !saving,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(labelText: 'Stock'),
                            validator: (v) => (v ?? '').trim().isNotEmpty && int.tryParse(v!.trim()) == null
                                ? 'Use a whole number'
                                : null,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: TextFormField(
                            controller: prepTime,
                            enabled: !saving,
                            keyboardType: TextInputType.number,
                            decoration: const InputDecoration(labelText: 'Prep time (minutes)'),
                            validator: (v) => (v ?? '').trim().isNotEmpty && int.tryParse(v!.trim()) == null
                                ? 'Use a whole number'
                                : null,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: variations,
                      enabled: !saving,
                      decoration: const InputDecoration(
                        labelText: 'Variations',
                        helperText: 'Comma separated name:price',
                      ),
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: addons,
                      enabled: !saving,
                      decoration: const InputDecoration(
                        labelText: 'Add-ons',
                        helperText: 'Comma separated name:price',
                      ),
                    ),
                    SwitchListTile(
                      title: const Text('Available'),
                      value: available,
                      onChanged: saving ? null : (value) => setDialogState(() => available = value),
                    ),
                    if (dialogError != null) ...[
                      const SizedBox(height: 8),
                      Text(dialogError!,
                          style: TextStyle(color: Theme.of(context).colorScheme.error)),
                    ],
                  ],
                ),
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: saving ? null : () => Navigator.pop(dialogContext, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: saving
                  ? null
                  : () async {
                      if (!formKey.currentState!.validate()) return;
                      setDialogState(() => saving = true);
                      final originalMinor = (double.parse(price.text.trim()) * 100).round();
                      final offerMinor = offerPrice.text.trim().isEmpty
                          ? null
                          : (double.parse(offerPrice.text.trim()) * 100).round();
                      try {
                        await ref.read(adminApiProvider).updateListing(listing.id, <String, dynamic>{
                          'title': title.text.trim(),
                          'description': description.text.trim(),
                          'imageUrl': imageUrl.text.trim(),
                          'categoryId': categoryId.text.trim(),
                          'originalPriceMinor': originalMinor,
                          if (offerMinor != null) 'offerPriceMinor': offerMinor,
                          'priceMinor': offerMinor ?? originalMinor,
                          'currency': currency.text.trim().toUpperCase(),
                          'available': available,
                          'ingredients': parseCsvStrings(ingredients.text),
                          'allergens': parseCsvStrings(allergens.text),
                          'variations': parseNamePriceOptions(variations.text),
                          'addons': parseNamePriceOptions(addons.text),
                          'mealSchedule': parseCsvStrings(mealSchedule.text),
                          if (parseOptionalInt(stock.text) != null) 'stock': parseOptionalInt(stock.text),
                          if (parseOptionalInt(prepTime.text) != null)
                            'prepTimeMinutes': parseOptionalInt(prepTime.text),
                        });
                        if (dialogContext.mounted) Navigator.pop(dialogContext, true);
                      } catch (e) {
                        if (dialogContext.mounted) {
                          setDialogState(() {
                            saving = false;
                            dialogError = 'Could not save listing: ${describeError(e)}';
                          });
                        }
                      }
                    },
              child: Text(saving ? 'Saving...' : 'Save'),
            ),
          ],
        ),
      ),
    );
    for (final controller in [
      title, description, imageUrl, categoryId, price, offerPrice, currency,
      ingredients, allergens, variations, addons, stock, prepTime, mealSchedule,
    ]) {
      controller.dispose();
    }
    if (saved == true) await _load();
  }

  Future<void> _setApproval(ServiceListing listing, String status) async {
    if (listing.id.isEmpty || _busyId != null) return;
    setState(() => _busyId = listing.id);
    try {
      final api = ref.read(adminApiProvider);
      if (status == 'removed') {
        await api.removeListing(listing.id);
      } else {
        await api.setListingApproval(listing.id, status);
        if (status == 'disabled') {
          await api.updateListing(listing.id, <String, dynamic>{'available': false});
        }
      }
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Listing $status')),
        );
      }
      await _load();
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Update failed: ${describeError(e)}')),
        );
      }
    } finally {
      if (mounted) setState(() => _busyId = null);
    }
  }

  Future<void> _remove(ServiceListing listing) async {
    if (listing.id.isEmpty || _busyId != null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Remove listing?'),
        content: const Text('This hides the listing and writes an audit entry.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            style: FilledButton.styleFrom(backgroundColor: Colors.redAccent),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (confirmed == true) await _setApproval(listing, 'removed');
  }

  @override
  Widget build(BuildContext context) {
    final visible = filterAdminDocuments(
      documents: _listings,
      query: _query,
      universityId: _universityId,
      approvalStatus: _approvalFilter,
      searchKeys: const ['title', 'description', 'serviceKey', 'providerId', 'id'],
    );
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 12,
            runSpacing: 12,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              const Text('Listings Review',
                  style: TextStyle(fontSize: 24, fontWeight: FontWeight.w700)),
              IconButton(tooltip: 'Refresh', onPressed: _load, icon: const Icon(Icons.refresh)),
            ],
          ),
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (context, constraints) => Wrap(
              spacing: 12,
              runSpacing: 12,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: [
                SizedBox(
                  width: constraints.maxWidth < 720 ? double.maxFinite : 300,
                  child: TextField(
                    controller: _search,
                    onChanged: (value) {
                      setState(() => _query = value.trim());
                      _load();
                    },
                    decoration: const InputDecoration(
                      labelText: 'Search listings',
                      prefixIcon: Icon(Icons.search),
                      isDense: true,
                    ),
                  ),
                ),
                SizedBox(
                  width: constraints.maxWidth < 720 ? double.maxFinite : 220,
                  child: UniversityFilter(
                    value: _universityId,
                    onChanged: (value) {
                      setState(() => _universityId = value);
                      _load();
                    },
                  ),
                ),
                SizedBox(
                  width: 180,
                  child: DropdownButtonFormField<String?>(
                    value: _approvalFilter,
                    isDense: true,
                    decoration: const InputDecoration(labelText: 'Approval', isDense: true),
                    items: [
                      const DropdownMenuItem<String?>(value: null, child: Text('All')),
                      ...listingApprovalStatuses.map(
                        (s) => DropdownMenuItem<String?>(value: s, child: Text(labelFor(s))),
                      ),
                    ],
                    onChanged: (value) {
                      setState(() => _approvalFilter = value);
                      _load();
                    },
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 16),
          Expanded(
            child: _loading
                ? const LoadingState()
                : _error != null
                    ? ErrorState(message: 'Could not load listings: $_error', onRetry: _load)
                    : visible.isEmpty
                        ? EmptyState(
                            title: 'No listings to review',
                            subtitle: 'Try a different university or approval filter.',
                            icon: Icons.storefront_outlined,
                          )
                        : ListView.separated(
                            itemCount: visible.length,
                            separatorBuilder: (_, __) => const SizedBox(height: 8),
                            itemBuilder: (_, i) {
                              final listing = ServiceListing.fromJson(visible[i]);
                              final busy = _busyId == listing.id;
                              return GlassCard(
                                child: ListTile(
                                  leading: const Icon(Icons.storefront, color: Color(0xFFFF6B00)),
                                  title: Text(listing.title.isEmpty ? listing.id : listing.title),
                                  subtitle: Text(
                                    '${listing.serviceKey} • ${labelFor(listing.approvalStatus)} • '
                                    '${listing.currency} ${(listing.effectivePriceMinor / 100).toStringAsFixed(2)}'
                                    '${listing.hasOffer ? ' (offer)' : ''} • '
                                    '${listing.universityId.isEmpty ? 'No university' : listing.universityId}',
                                  ),
                                  trailing: busy
                                      ? const SizedBox(
                                          width: 20,
                                          height: 20,
                                          child: CircularProgressIndicator(strokeWidth: 2),
                                        )
                                      : Wrap(
                                          spacing: 4,
                                          children: [
                                            TextButton(
                                              onPressed: () => _setApproval(listing, 'approved'),
                                              child: const Text('Approve'),
                                            ),
                                            TextButton(
                                              onPressed: () => _setApproval(listing, 'rejected'),
                                              child: const Text('Reject'),
                                            ),
                                            TextButton(
                                              onPressed: () => _setApproval(listing, 'disabled'),
                                              child: const Text('Disable'),
                                            ),
                                            IconButton(
                                              tooltip: 'Edit',
                                              icon: const Icon(Icons.edit_outlined),
                                              onPressed: () => _edit(listing),
                                            ),
                                            IconButton(
                                              tooltip: 'Remove',
                                              icon: const Icon(Icons.delete_outline),
                                              onPressed: () => _remove(listing),
                                            ),
                                          ],
                                        ),
                                ),
                              );
                            },
                          ),
          ),
        ],
      ),
    );
  }
}

String? _validateMajorPrice(String raw) {
  if (raw.isEmpty) return 'Enter a price';
  if (!RegExp(r'^\d+(\.\d{1,2})?$').hasMatch(raw)) return 'Use up to two decimal places';
  final value = double.parse(raw);
  if (value <= 0) return 'Price must be greater than zero';
  if ((value * 100).round() > 100000000) return 'Price is too large';
  return null;
}

String? _validateOfferPrice(String offer, String originalRaw) {
  if (offer.isEmpty) return null;
  final error = _validateMajorPrice(offer);
  if (error != null) return error;
  final offerMinor = (double.parse(offer) * 100).round();
  final original = double.tryParse(originalRaw);
  if (original == null) return 'Enter a valid original price';
  if (offerMinor > (original * 100).round()) return 'Offer cannot exceed original price';
  return null;
}
