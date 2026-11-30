import 'dart:typed_data';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:uniqalbi_design_system/design_system.dart';
import 'package:uniqalbi_shared_models/shared_models.dart';

import '../api/worker_api_client.dart';
import '../domain/provider_policy.dart';
import 'provider_widgets.dart';

class ProviderListingsTab extends StatelessWidget {
  const ProviderListingsTab({
    super.key,
    required this.api,
    required this.uid,
    required this.categories,
    required this.listings,
    required this.onChanged,
  });

  final WorkerApiClient api;
  final String uid;
  final List<ProviderCategory> categories;
  final List<ServiceListing> listings;
  final VoidCallback onChanged;

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      key: ValueKey(categories.map((category) => category.key).join(',')),
      length: categories.length,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
            child: Text('My Listings', style: Theme.of(context).textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
          ),
          TabBar(
            isScrollable: true,
            tabs: [
              for (final category in categories)
                Tab(text: category.name, icon: Icon(category.icon, size: 18)),
            ],
          ),
          Expanded(
            child: TabBarView(
              children: [
                for (final category in categories)
                  _CategoryListView(
                    api: api,
                    uid: uid,
                    category: category,
                    listings: filterListingsForCategories(listings, [category]),
                    onChanged: onChanged,
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _CategoryListView extends StatefulWidget {
  const _CategoryListView({
    required this.api,
    required this.uid,
    required this.category,
    required this.listings,
    required this.onChanged,
  });

  final WorkerApiClient api;
  final String uid;
  final ProviderCategory category;
  final List<ServiceListing> listings;
  final VoidCallback onChanged;

  @override
  State<_CategoryListView> createState() => _CategoryListViewState();
}

class _CategoryListViewState extends State<_CategoryListView> {
  String? _actionError;

  Future<void> _openEditor(ServiceListing? listing) async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => _ListingEditorDialog(
        api: widget.api,
        uid: widget.uid,
        category: widget.category,
        listing: listing,
      ),
    );
    if (saved == true) widget.onChanged();
  }

  Future<void> _delete(ServiceListing listing) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete listing?'),
        content: Text('"${listing.title}" will be removed from your listings.'),
        actions: [
          TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
          TextButton(onPressed: () => Navigator.pop(context, true), child: const Text('Delete')),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await widget.api.deleteListing(listing.id);
      if (mounted) widget.onChanged();
    } catch (error) {
      if (mounted) setState(() => _actionError = 'Delete failed: ${_message(error)}');
    }
  }

  Future<void> _toggleAvailable(ServiceListing listing) async {
    try {
      await widget.api.updateListing(ListingDraft.fromListing(listing).copyWith(available: !listing.available));
      if (mounted) widget.onChanged();
    } catch (error) {
      if (mounted) setState(() => _actionError = 'Could not update availability: ${_message(error)}');
    }
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Align(
          alignment: Alignment.centerRight,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 4),
            child: ElevatedButton.icon(
              onPressed: () => _openEditor(null),
              icon: const Icon(Icons.add),
              label: Text('Add ${widget.category.name.toLowerCase()} listing'),
            ),
          ),
        ),
        if (_actionError != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20),
            child: Text(_actionError!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
          ),
        Expanded(
          child: widget.listings.isEmpty
              ? EmptyState(
                  title: 'No ${widget.category.name.toLowerCase()} listings',
                  subtitle: 'Create your first listing for this category.',
                  icon: widget.category.icon,
                )
              : ListView.builder(
                  padding: const EdgeInsets.fromLTRB(20, 8, 20, 20),
                  itemCount: widget.listings.length,
                  itemBuilder: (context, index) {
                    final listing = widget.listings[index];
                    return Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: GlassCard(
                        padding: const EdgeInsets.all(12),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            _ListingThumbnail(url: listing.imageUrl, icon: widget.category.icon),
                            const SizedBox(width: 14),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(listing.title, style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16)),
                                  const SizedBox(height: 4),
                                  listing.hasOffer
                                      ? Row(
                                          children: [
                                            Text(
                                              formatPrice(listing.originalPriceMinor, currency: listing.currency),
                                              style: const TextStyle(
                                                color: Colors.grey,
                                                decoration: TextDecoration.lineThrough,
                                              ),
                                            ),
                                            const SizedBox(width: 8),
                                            Text(
                                              formatPrice(listing.effectivePriceMinor, currency: listing.currency),
                                              style: const TextStyle(
                                                color: Color(0xFFFF6B00),
                                                fontWeight: FontWeight.w700,
                                              ),
                                            ),
                                            const SizedBox(width: 6),
                                            const Chip(
                                              label: Text('Offer'),
                                              visualDensity: VisualDensity.compact,
                                            ),
                                          ],
                                        )
                                      : Text(formatPrice(listing.originalPriceMinor, currency: listing.currency)),
                                  const SizedBox(height: 4),
                                  Text(listing.available ? 'Available' : 'Unavailable', style: const TextStyle(color: Colors.grey)),
                                  const SizedBox(height: 8),
                                  ModerationStatusChip(status: listing.approvalStatus),
                                ],
                              ),
                            ),
                            WrappingActions(
                              available: listing.available,
                              onToggle: () => _toggleAvailable(listing),
                              onEdit: () => _openEditor(listing),
                              onDelete: () => _delete(listing),
                            ),
                          ],
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

class WrappingActions extends StatelessWidget {
  const WrappingActions({
    super.key,
    required this.available,
    required this.onToggle,
    required this.onEdit,
    required this.onDelete,
  });

  final bool available;
  final VoidCallback onToggle;
  final VoidCallback onEdit;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      direction: Axis.vertical,
      children: [
        IconButton(
          tooltip: available ? 'Mark unavailable' : 'Mark available',
          icon: Icon(available ? Icons.toggle_on : Icons.toggle_off),
          onPressed: onToggle,
        ),
        IconButton(tooltip: 'Edit', icon: const Icon(Icons.edit_outlined), onPressed: onEdit),
        IconButton(tooltip: 'Delete', icon: const Icon(Icons.delete_outline), onPressed: onDelete),
      ],
    );
  }
}

class _ListingThumbnail extends StatelessWidget {
  const _ListingThumbnail({required this.url, required this.icon});

  final String url;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: SizedBox(
        width: 82,
        height: 82,
        child: url.isNotEmpty
            ? Image.network(
                url,
                fit: BoxFit.cover,
                errorBuilder: (context, error, stack) => ColoredBox(color: Colors.grey.withValues(alpha: 0.15), child: Icon(icon)),
              )
            : ColoredBox(color: Colors.grey.withValues(alpha: 0.15), child: Icon(icon)),
      ),
    );
  }
}

class _ListingEditorDialog extends StatefulWidget {
  const _ListingEditorDialog({
    required this.api,
    required this.uid,
    required this.category,
    this.listing,
  });

  final WorkerApiClient api;
  final String uid;
  final ProviderCategory category;
  final ServiceListing? listing;

  @override
  State<_ListingEditorDialog> createState() => _ListingEditorDialogState();
}

class _ListingEditorDialogState extends State<_ListingEditorDialog> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _title;
  late final TextEditingController _description;
  late final TextEditingController _price;
  late final TextEditingController _offerPrice;
  late final TextEditingController _ingredients;
  late final TextEditingController _allergens;
  late final TextEditingController _variations;
  late final TextEditingController _addons;
  late final TextEditingController _stock;
  late final TextEditingController _prepTime;
  late final TextEditingController _mealSchedule;
  late String _currency;
  late String? _categoryId;
  late String _imageUrl;
  late bool _available;
  Uint8List? _localBytes;
  bool _uploading = false;
  double? _uploadProgress;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final listing = widget.listing;
    _title = TextEditingController(text: listing?.title ?? '');
    _description = TextEditingController(text: listing?.description ?? '');
    _price = TextEditingController(
      text: listing == null
          ? ''
          : (listing.originalPriceMinor / 100).toStringAsFixed(2),
    );
    _offerPrice = TextEditingController(
      text: listing?.offerPriceMinor == null
          ? ''
          : (listing!.offerPriceMinor! / 100).toStringAsFixed(2),
    );
    _ingredients = TextEditingController(text: listing == null ? '' : joinCsvStrings(listing.ingredients));
    _allergens = TextEditingController(text: listing == null ? '' : joinCsvStrings(listing.allergens));
    _variations = TextEditingController(text: listing == null ? '' : joinNamePriceOptions(listing.variations));
    _addons = TextEditingController(text: listing == null ? '' : joinNamePriceOptions(listing.addons));
    _stock = TextEditingController(text: listing?.stock == null ? '' : '${listing!.stock}');
    _prepTime = TextEditingController(
      text: listing?.prepTimeMinutes == null ? '' : '${listing!.prepTimeMinutes}',
    );
    _mealSchedule = TextEditingController(
      text: listing == null ? '' : joinCsvStrings(listing.mealSchedule),
    );
    _currency = listing?.currency ?? 'LKR';
    _categoryId = listing?.categoryId.isNotEmpty == true ? listing!.categoryId : null;
    _imageUrl = listing?.imageUrl ?? '';
    _available = listing?.available ?? true;
  }

  @override
  void dispose() {
    for (final controller in <TextEditingController>[
      _title,
      _description,
      _price,
      _offerPrice,
      _ingredients,
      _allergens,
      _variations,
      _addons,
      _stock,
      _prepTime,
      _mealSchedule,
    ]) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _pickImage() async {
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('Choose from gallery'),
              onTap: () => Navigator.pop(context, ImageSource.gallery),
            ),
            ListTile(
              leading: const Icon(Icons.camera_alt_outlined),
              title: const Text('Take a photo'),
              onTap: () => Navigator.pop(context, ImageSource.camera),
            ),
          ],
        ),
      ),
    );
    if (source == null) return;
    setState(() {
      _uploading = true;
      _uploadProgress = 0;
      _error = null;
    });
    try {
      final file = await ImagePicker().pickImage(source: source, imageQuality: 85, maxWidth: 1600);
      if (file == null) {
        if (mounted) setState(() {
          _uploading = false;
          _uploadProgress = null;
        });
        return;
      }
      final bytes = await file.readAsBytes();
      const maxBytes = 10 * 1024 * 1024;
      if (bytes.length > maxBytes) {
        throw const WorkerApiException(0, 'UPLOAD_FAILED', 'Images must be 10 MB or smaller.');
      }
      final mimeType = detectImageMimeType(bytes, fallback: file.mimeType ?? 'image/jpeg');
      final url = await widget.api.uploadListingImage(
        uid: widget.uid,
        bytes: bytes,
        mimeType: mimeType,
        onSendProgress: (sent, total) {
          if (mounted && total > 0) setState(() => _uploadProgress = sent / total);
        },
      );
      if (mounted) {
        setState(() {
          _localBytes = bytes;
          // Only the stable Worker-issued public URL is saved on the listing.
          _imageUrl = url;
          _uploading = false;
          _uploadProgress = null;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _uploading = false;
          _uploadProgress = null;
          _error = 'Image upload failed: ${_message(error)}';
        });
      }
    }
  }

  Future<void> _save() async {
    if (!(_formKey.currentState?.validate() ?? false)) {
      if (mounted) setState(() => _error = 'Check the highlighted fields and try again.');
      return;
    }
    // A food listing must use a real meal-category document id from the picker.
    if (widget.category.key == 'food' && (_categoryId ?? '').trim().isEmpty) {
      if (mounted) setState(() => _error = 'Select a meal category before saving.');
      return;
    }
    final originalMinor = parsePriceToMinor(_price.text);
    final offerMinor = _offerPrice.text.trim().isEmpty
        ? null
        : parsePriceToMinor(_offerPrice.text);
    if (originalMinor == null || (_offerPrice.text.trim().isNotEmpty && offerMinor == null)) {
      setState(() => _error = 'Enter a valid price.');
      return;
    }
    final categoryId = widget.category.key == 'food'
        ? (_categoryId ?? '').trim()
        : widget.category.id.trim();
    if (categoryId.isEmpty) {
      if (mounted) setState(() => _error = 'Select a category before saving.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final draft = ListingDraft(
        id: widget.listing?.id,
        serviceKey: widget.category.key,
        title: _title.text.trim(),
        description: _description.text.trim(),
        priceMinor: offerMinor ?? originalMinor,
        originalPriceMinor: originalMinor,
        offerPriceMinor: offerMinor,
        currency: _currency,
        // Food IDs come from the live meal-category picker; every other
        // service uses the real service_categories document ID.
        categoryId: categoryId,
        imageUrl: _imageUrl,
        available: _available,
        ingredients: parseCsvStrings(_ingredients.text),
        allergens: parseCsvStrings(_allergens.text),
        variations: parseNamePriceOptions(_variations.text),
        addons: parseNamePriceOptions(_addons.text),
        stock: parseOptionalInt(_stock.text),
        prepTimeMinutes: parseOptionalInt(_prepTime.text),
        mealSchedule: parseCsvStrings(_mealSchedule.text),
      );
      if (widget.listing == null) {
        await widget.api.createListing(draft);
      } else {
        await widget.api.updateListing(draft);
      }
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (mounted) setState(() => _error = 'Save failed: ${_message(error)}');
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.listing == null ? 'New ${widget.category.name.toLowerCase()} listing' : 'Edit listing'),
      content: SizedBox(
        width: 520,
        child: Form(
          key: _formKey,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextFormField(
                  controller: _title,
                  decoration: const InputDecoration(labelText: 'Title', border: OutlineInputBorder()),
                  validator: (value) {
                    final title = value?.trim() ?? '';
                    if (title.isEmpty) return 'Title is required';
                    if (title.length > 120) return 'Use 120 characters or fewer';
                    return null;
                  },
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _description,
                  maxLines: 3,
                  decoration: const InputDecoration(labelText: 'Description', border: OutlineInputBorder()),
                  validator: (value) => (value?.length ?? 0) > 500 ? 'Use 500 characters or fewer' : null,
                ),
                const SizedBox(height: 12),
                Row(
                  children: [
                    Expanded(
                      child: TextFormField(
                        controller: _price,
                        keyboardType: const TextInputType.numberWithOptions(decimal: true),
                        decoration: const InputDecoration(
                          labelText: 'Original price',
                          hintText: '0.00',
                          border: OutlineInputBorder(),
                        ),
                        validator: validatePriceInput,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        value: _currency,
                        decoration: const InputDecoration(labelText: 'Currency', border: OutlineInputBorder()),
                        items: const [
                          DropdownMenuItem(value: 'LKR', child: Text('LKR')),
                          DropdownMenuItem(value: 'USD', child: Text('USD')),
                        ],
                        onChanged: (value) => setState(() => _currency = value ?? 'LKR'),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _offerPrice,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: const InputDecoration(
                    labelText: 'Offer price (optional)',
                    hintText: 'Leave empty for no discount',
                    helperText: 'Students are charged this price when set.',
                    border: OutlineInputBorder(),
                  ),
                  validator: (value) => validateOfferPriceInput(value, _price.text),
                ),
                if (widget.category.key == 'food') ...[
                  const SizedBox(height: 12),
                  _FoodCategoryPicker(
                    value: _categoryId,
                    onChanged: (value) => setState(() => _categoryId = value),
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _ingredients,
                    decoration: const InputDecoration(
                      labelText: 'Ingredients',
                      helperText: 'Comma separated',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _allergens,
                    decoration: const InputDecoration(
                      labelText: 'Allergens',
                      helperText: 'Comma separated',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _mealSchedule,
                    decoration: const InputDecoration(
                      labelText: 'Meal schedule',
                      helperText: 'Comma separated, e.g. breakfast, lunch',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Row(
                    children: [
                      Expanded(
                        child: TextFormField(
                          controller: _stock,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Stock',
                            border: OutlineInputBorder(),
                          ),
                          validator: (value) => parseOptionalInt(value) == null && (value ?? '').trim().isNotEmpty
                              ? 'Use a whole number'
                              : null,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: TextFormField(
                          controller: _prepTime,
                          keyboardType: TextInputType.number,
                          decoration: const InputDecoration(
                            labelText: 'Prep time (minutes)',
                            border: OutlineInputBorder(),
                          ),
                          validator: (value) => parseOptionalInt(value) == null && (value ?? '').trim().isNotEmpty
                              ? 'Use a whole number'
                              : null,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _variations,
                    decoration: const InputDecoration(
                      labelText: 'Variations',
                      helperText: 'Comma separated name:price, e.g. Large:150.00',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 12),
                  TextFormField(
                    controller: _addons,
                    decoration: const InputDecoration(
                      labelText: 'Add-ons',
                      helperText: 'Comma separated name:price, e.g. Extra rice:80.00',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                OutlinedButton.icon(
                  onPressed: _uploading ? null : _pickImage,
                  icon: _uploading ? const SizedBox.square(dimension: 16, child: CircularProgressIndicator(strokeWidth: 2)) : const Icon(Icons.image_outlined),
                  label: Text(_uploading ? 'Uploading…' : (_imageUrl.isEmpty ? 'Add image' : 'Change image')),
                ),
                if (_uploading && _uploadProgress != null) ...[
                  const SizedBox(height: 8),
                  LinearProgressIndicator(value: _uploadProgress),
                ],
                if (_localBytes != null || _imageUrl.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: ClipRRect(
                      borderRadius: BorderRadius.circular(12),
                      child: SizedBox(
                        height: 130,
                        child: _localBytes != null
                            ? Image.memory(_localBytes!, fit: BoxFit.cover)
                            : Image.network(_imageUrl, fit: BoxFit.cover),
                      ),
                    ),
                  ),
                SwitchListTile(
                  title: const Text('Available to students'),
                  value: _available,
                  onChanged: (value) => setState(() => _available = value),
                ),
                const Text(
                  'Moderation status is set by administrators after review.',
                  style: TextStyle(fontSize: 12, color: Colors.grey),
                ),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Text(_error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                  ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('Cancel')),
        ElevatedButton(onPressed: _saving || _uploading ? null : _save, child: const Text('Save')),
      ],
    );
  }
}

class _FoodCategoryPicker extends StatelessWidget {
  const _FoodCategoryPicker({required this.value, required this.onChanged});

  final String? value;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot<Map<String, dynamic>>>(
      stream: FirebaseFirestore.instance.collection('food_categories').snapshots(),
      builder: (context, snapshot) {
        if (snapshot.hasError) {
          return Text('Meal categories unavailable: ${snapshot.error}', style: const TextStyle(color: Colors.red));
        }
        if (!snapshot.hasData) {
          return const Padding(padding: EdgeInsets.all(12), child: LinearProgressIndicator());
        }
        final categories = snapshot.data!.docs
            .map((doc) => FoodCategory.fromJson(<String, dynamic>{...doc.data(), 'id': doc.id}))
            .where((category) => category.status == 'active')
            .toList()
          ..sort((a, b) => a.order.compareTo(b.order));
        final ids = categories.map((category) => category.id).toList();
        final items = <DropdownMenuItem<String>>[
          for (final category in categories) DropdownMenuItem(value: category.id, child: Text(category.name)),
        ];
        // A legacy listing may reference a category that is no longer active.
        // Show it as a labelled, read-only fallback instead of a free-text ID.
        if (value != null && value!.isNotEmpty && !ids.contains(value)) {
          items.add(DropdownMenuItem(value: value, child: Text('${humanizeServiceKey(value!)} (inactive)')));
        }
        return DropdownButtonFormField<String>(
          value: value,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Meal category', border: OutlineInputBorder()),
          items: items,
          onChanged: onChanged,
          validator: (selected) => selected == null || selected.isEmpty ? 'Select a meal category' : null,
        );
      },
    );
  }
}

String _message(Object error) => error is WorkerApiException ? error.message : error.toString();
