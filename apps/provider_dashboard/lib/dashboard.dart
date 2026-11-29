// Provider dashboard: listings CRUD, incoming orders, and editable profile.
import 'dart:math' as math;
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:flutter/material.dart';
import 'package:uniqalbi_design_system/design_system.dart';

class ProviderDashboard extends StatefulWidget {
  const ProviderDashboard({super.key});

  @override
  State<ProviderDashboard> createState() => _ProviderDashboardState();
}

class _ProviderDashboardState extends State<ProviderDashboard> {
  int _index = 0;
  String? _vendorId;

  @override
  void initState() {
    super.initState();
    _loadVendor();
  }

  Future<void> _loadVendor() async {
    final uid = FirebaseAuth.instance.currentUser?.uid;
    if (uid == null) return;
    final snap = await FirebaseFirestore.instance.collection('vendors').where('userId', isEqualTo: uid).limit(1).get();
    if (mounted && snap.docs.isNotEmpty) setState(() => _vendorId = snap.docs.first.id);
  }

  @override
  Widget build(BuildContext context) {
    final user = FirebaseAuth.instance.currentUser;
    if (user == null) return const ProviderLoginScreen();

    return Scaffold(
      appBar: GlassAppBar(title: 'Provider Dashboard', actions: [
        IconButton(
          tooltip: 'Sign out',
          onPressed: () async {
            await FirebaseAuth.instance.signOut();
            if (mounted) setState(() {});
          },
          icon: const Icon(Icons.logout),
        ),
      ]),
      body: IndexedStack(
        index: _index,
        children: [
          _OverviewTab(uid: user.uid),
          _ListingsTab(uid: user.uid, vendorId: _vendorId),
          _OrdersTab(uid: user.uid, vendorId: _vendorId),
          _ProfileTab(uid: user.uid),
        ],
      ),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _index,
        onDestinationSelected: (i) => setState(() => _index = i),
        destinations: const [
          NavigationDestination(icon: Icon(Icons.dashboard_outlined), selectedIcon: Icon(Icons.dashboard), label: 'Overview'),
          NavigationDestination(icon: Icon(Icons.list_alt_outlined), selectedIcon: Icon(Icons.list_alt), label: 'Listings'),
          NavigationDestination(icon: Icon(Icons.receipt_long_outlined), selectedIcon: Icon(Icons.receipt_long), label: 'Orders'),
          NavigationDestination(icon: Icon(Icons.person_outline), selectedIcon: Icon(Icons.person), label: 'Profile'),
        ],
      ),
    );
  }
}

class ProviderLoginScreen extends StatefulWidget {
  const ProviderLoginScreen({super.key});

  @override
  State<ProviderLoginScreen> createState() => _ProviderLoginScreenState();
}

class _ProviderLoginScreenState extends State<ProviderLoginScreen> {
  final _email = TextEditingController();
  final _password = TextEditingController();
  String? _error;
  bool _loading = false;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: SingleChildScrollView(
          child: SizedBox(
            width: 400,
            child: GlassCard(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Text('Provider Login', style: TextStyle(fontSize: 24, fontWeight: FontWeight.w800, color: Color(0xFFFF6B00))),
                  const SizedBox(height: 24),
                  TextField(controller: _email, decoration: const InputDecoration(labelText: 'Email', border: OutlineInputBorder())),
                  const SizedBox(height: 12),
                  TextField(controller: _password, obscureText: true, decoration: const InputDecoration(labelText: 'Password', border: OutlineInputBorder())),
                  if (_error != null) ...[const SizedBox(height: 12), Text(_error!, style: const TextStyle(color: Colors.red))],
                  const SizedBox(height: 20),
                  GlassButton(
                    label: 'Sign In',
                    onPressed: _loading
                        ? null
                        : () async {
                            setState(() {
                              _loading = true;
                              _error = null;
                            });
                            try {
                              await FirebaseAuth.instance.signInWithEmailAndPassword(email: _email.text.trim(), password: _password.text);
                            } catch (e) {
                              if (mounted) setState(() => _error = '$e');
                            } finally {
                              if (mounted) setState(() => _loading = false);
                            }
                          },
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _OverviewTab extends StatelessWidget {
  final String uid;
  const _OverviewTab({required this.uid});

  Future<List<int>> _stats() async {
    final db = FirebaseFirestore.instance;
    final items = await db.collection('food_items').where('userId', isEqualTo: uid).count().get();
    final orders = await db.collection('food_orders').where('vendorId', isEqualTo: uid).count().get();
    return [items.count ?? 0, orders.count ?? 0];
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<DocumentSnapshot>(
      stream: FirebaseFirestore.instance.collection('users').doc(uid).snapshots(),
      builder: (ctx, snap) {
        final data = snap.data?.data() as Map<String, dynamic>? ?? {};
        return Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('Welcome, ${data['displayName'] ?? 'Provider'}', style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
              const SizedBox(height: 8),
              Text('Role: ${data['role'] ?? 'provider'}', style: const TextStyle(color: Colors.grey)),
              const SizedBox(height: 24),
              FutureBuilder<List<int>>(
                future: _stats(),
                builder: (ctx, s) {
                  if (s.connectionState == ConnectionState.waiting) return const LoadingState();
                  if (s.hasError) return ErrorState(message: '${s.error}');
                  final stats = s.data ?? [0, 0];
                  return Wrap(spacing: 16, runSpacing: 16, children: [
                    SizedBox(
                      width: 200,
                      child: GlassCard(child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          const Icon(Icons.fastfood, color: Color(0xFFFF6B00)),
                          const SizedBox(height: 8),
                          Text('${stats[0]}', style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800)),
                          const Text('Menu items', style: TextStyle(color: Colors.grey)),
                        ]),
                      )),
                    ),
                    SizedBox(
                      width: 200,
                      child: GlassCard(child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          const Icon(Icons.receipt_long, color: Color(0xFFFF6B00)),
                          const SizedBox(height: 8),
                          Text('${stats[1]}', style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w800)),
                          const Text('Orders', style: TextStyle(color: Colors.grey)),
                        ]),
                      )),
                    ),
                  ]);
                },
              ),
            ],
          ),
        );
      },
    );
  }
}

class _ListingsTab extends StatelessWidget {
  final String uid;
  final String? vendorId;
  const _ListingsTab({required this.uid, this.vendorId});

  @override
  Widget build(BuildContext context) {
    return DefaultTabController(
      length: 3,
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('My Listings', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
            const SizedBox(height: 12),
            const TabBar(tabs: [
              Tab(text: 'Food items', icon: Icon(Icons.restaurant_menu)),
              Tab(text: 'Accommodation', icon: Icon(Icons.home)),
              Tab(text: 'Jobs', icon: Icon(Icons.work)),
            ]),
            Expanded(
              child: TabBarView(children: [
                FoodItemsTab(uid: uid, vendorId: vendorId),
                OwnerCollectionTab(
                  collection: 'accommodation_listings',
                  ownerField: 'providerId',
                  ownerId: uid,
                  titleField: 'title',
                  label: 'Accommodation listing',
                  fields: const [
                    _FormField('title', 'Title'),
                    _FormField('description', 'Description'),
                    _FormField('priceMinor', 'Price (minor units)', isInt: true),
                    _FormField('type', 'Type (room/apartment/hostel)'),
                    _FormField('universityId', 'University ID'),
                  ],
                  initialStatus: 'pending',
                ),
                OwnerCollectionTab(
                  collection: 'job_listings',
                  ownerField: 'employerId',
                  ownerId: uid,
                  titleField: 'title',
                  label: 'Job listing',
                  fields: const [
                    _FormField('title', 'Title'),
                    _FormField('description', 'Description'),
                    _FormField('type', 'Type (full_time/part_time/internship)'),
                    _FormField('category', 'Category'),
                    _FormField('universityId', 'University ID'),
                  ],
                  initialStatus: 'pending',
                ),
              ]),
            ),
          ],
        ),
      ),
    );
  }
}

class _FormField {
  final String key;
  final String label;
  final bool isInt;
  const _FormField(this.key, this.label, {this.isInt = false});
}

class FoodItemsTab extends StatefulWidget {
  final String uid;
  final String? vendorId;
  const FoodItemsTab({super.key, required this.uid, this.vendorId});

  @override
  State<FoodItemsTab> createState() => _FoodItemsTabState();
}

class _FoodItemsTabState extends State<FoodItemsTab> {
  final _fields = const [
    _FormField('name', 'Item name'),
    _FormField('description', 'Description'),
    _FormField('priceMinor', 'Price (minor units)', isInt: true),
    _FormField('categoryId', 'Category ID'),
  ];

  Future<void> _edit(DocumentSnapshot? doc) async {
    final data = doc?.data() as Map<String, dynamic>? ?? {};
    final controllers = {for (final f in _fields) f.key: TextEditingController(text: "${data[f.key] ?? ''}")};
    final formKey = GlobalKey<FormState>();
    var available = data['available'] ?? true;
    final vendorId = await _pickVendor(context, widget.vendorId);
    if (vendorId == null) return;

    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(doc == null ? 'Add menu item' : 'Edit menu item'),
        content: StatefulBuilder(
          builder: (ctx, setDialogState) => Form(
            key: formKey,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  ..._fields.map((f) => Padding(
                        padding: const EdgeInsets.only(bottom: 10),
                        child: TextFormField(
                          controller: controllers[f.key],
                          keyboardType: f.isInt ? TextInputType.number : TextInputType.text,
                          decoration: InputDecoration(labelText: f.label),
                          validator: (v) => f.key == 'name' && (v == null || v.trim().isEmpty) ? 'Required' : null,
                        ),
                      )),
                  SwitchListTile(title: const Text('Available'), value: available, onChanged: (v) => setDialogState(() => available = v)),
                ],
              ),
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () async {
              if (!formKey.currentState!.validate()) return;
              final payload = <String, dynamic>{
                'vendorId': vendorId,
                'userId': widget.uid,
                'available': available,
                'status': data['status'] ?? 'active',
                'updatedAt': FieldValue.serverTimestamp(),
              };
              for (final f in _fields) {
                final value = controllers[f.key]!.text.trim();
                payload[f.key] = f.isInt ? int.tryParse(value) ?? 0 : value;
              }
              if (doc == null) payload['createdAt'] = FieldValue.serverTimestamp();
              try {
                if (doc == null) {
                  await FirebaseFirestore.instance.collection('food_items').add(payload);
                } else {
                  await doc.reference.update(payload);
                }
                if (ctx.mounted) Navigator.pop(ctx, true);
              } catch (e) {
                if (ctx.mounted) ScaffoldMessenger.of(ctx).showSnackBar(SnackBar(content: Text('Save failed: $e')));
              }
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (saved == true && mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Menu item saved')));
  }

  Future<String?> _pickVendor(BuildContext context, String? current) async {
    final snap = await FirebaseFirestore.instance.collection('vendors').where('userId', isEqualTo: widget.uid).get();
    final ids = snap.docs.map((d) => d.id).toList();
    if (ids.isEmpty) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Create a vendor profile first')));
      return null;
    }
    if (ids.length == 1) return ids.first;
    return showDialog<String>(
      context: context,
      builder: (ctx) => SimpleDialog(
        title: const Text('Choose vendor'),
        children: [for (final id in ids) SimpleDialogOption(onPressed: () => Navigator.pop(ctx, id), child: Text(id))],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    Query q = FirebaseFirestore.instance.collection('food_items').where('userId', isEqualTo: widget.uid);
    if (widget.vendorId != null) q = q.where('vendorId', isEqualTo: widget.vendorId);
    return Column(
      children: [
        Align(
          alignment: Alignment.centerRight,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: ElevatedButton.icon(onPressed: () => _edit(null), icon: const Icon(Icons.add), label: const Text('Add item')),
          ),
        ),
        Expanded(
          child: StreamBuilder<QuerySnapshot>(
            stream: q.snapshots(),
            builder: (ctx, snap) {
              if (snap.connectionState == ConnectionState.waiting) return const LoadingState();
              if (snap.hasError) return ErrorState(message: '${snap.error}');
              final docs = snap.data!.docs;
              if (docs.isEmpty) return const EmptyState(title: 'No menu items', subtitle: 'Add your first item', icon: Icons.restaurant_menu_outlined);
              return ListView.builder(
                itemCount: docs.length,
                itemBuilder: (_, i) {
                  final d = docs[i];
                  final data = d.data() as Map<String, dynamic>;
                  final price = ((data['priceMinor'] ?? 0) as num).toInt();
                  return GlassCard(
                    child: ListTile(
                      leading: const Icon(Icons.fastfood, color: Color(0xFFFF6B00)),
                      title: Text('${data['name'] ?? d.id}'),
                      subtitle: Text('LKR ${(price / 100).toStringAsFixed(2)} • ${data['available'] == false ? 'unavailable' : 'available'}'),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(onPressed: () => d.reference.update({'available': data['available'] == false, 'updatedAt': FieldValue.serverTimestamp()}), icon: Icon(data['available'] == false ? Icons.toggle_off : Icons.toggle_on)),
                          IconButton(onPressed: () => _edit(d), icon: const Icon(Icons.edit_outlined)),
                          IconButton(onPressed: () => d.reference.delete(), icon: const Icon(Icons.delete_outline)),
                        ],
                      ),
                    ),
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }
}

class OwnerCollectionTab extends StatefulWidget {
  final String collection;
  final String ownerField;
  final String ownerId;
  final String titleField;
  final String label;
  final List<_FormField> fields;
  final String initialStatus;
  const OwnerCollectionTab({
    super.key,
    required this.collection,
    required this.ownerField,
    required this.ownerId,
    required this.titleField,
    required this.label,
    required this.fields,
    required this.initialStatus,
  });

  @override
  State<OwnerCollectionTab> createState() => _OwnerCollectionTabState();
}

class _OwnerCollectionTabState extends State<OwnerCollectionTab> {
  Future<void> _edit(DocumentSnapshot? doc) async {
    final data = doc?.data() as Map<String, dynamic>? ?? {};
    final controllers = {for (final f in widget.fields) f.key: TextEditingController(text: "${data[f.key] ?? ''}")};
    final formKey = GlobalKey<FormState>();
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(doc == null ? 'Add ${widget.label}' : 'Edit ${widget.label}'),
        content: Form(
          key: formKey,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: widget.fields.map((f) => Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: TextFormField(
                      controller: controllers[f.key],
                      keyboardType: f.isInt ? TextInputType.number : TextInputType.text,
                      decoration: InputDecoration(labelText: f.label),
                      validator: (v) => f.key == widget.titleField && (v == null || v.trim().isEmpty) ? 'Required' : null,
                    ),
                  )).toList(),
            ),
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          ElevatedButton(
            onPressed: () async {
              if (!formKey.currentState!.validate()) return;
              final payload = <String, dynamic>{
                widget.ownerField: widget.ownerId,
                'status': data['status'] ?? widget.initialStatus,
                'updatedAt': FieldValue.serverTimestamp(),
              };
              for (final f in widget.fields) {
                final value = controllers[f.key]!.text.trim();
                payload[f.key] = f.isInt ? int.tryParse(value) ?? 0 : value;
              }
              if (doc == null) payload['createdAt'] = FieldValue.serverTimestamp();
              try {
                if (doc == null) {
                  await FirebaseFirestore.instance.collection(widget.collection).add(payload);
                } else {
                  await doc.reference.update(payload);
                }
                if (ctx.mounted) Navigator.pop(ctx, true);
              } catch (e) {
                if (ctx.mounted) ScaffoldMessenger.of(ctx).showSnackBar(SnackBar(content: Text('Save failed: $e')));
              }
            },
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (saved == true && mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('${widget.label} saved')));
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Align(
          alignment: Alignment.centerRight,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: ElevatedButton.icon(onPressed: () => _edit(null), icon: const Icon(Icons.add), label: Text('Add ${widget.label}')),
          ),
        ),
        Expanded(
          child: StreamBuilder<QuerySnapshot>(
            stream: FirebaseFirestore.instance.collection(widget.collection).where(widget.ownerField, isEqualTo: widget.ownerId).snapshots(),
            builder: (ctx, snap) {
              if (snap.connectionState == ConnectionState.waiting) return const LoadingState();
              if (snap.hasError) return ErrorState(message: '${snap.error}');
              final docs = snap.data!.docs;
              if (docs.isEmpty) return EmptyState(title: 'No ${widget.collection}', subtitle: 'Add your first listing', icon: Icons.list_alt_outlined);
              return ListView.builder(
                itemCount: docs.length,
                itemBuilder: (_, i) {
                  final d = docs[i];
                  final data = d.data() as Map<String, dynamic>;
                  return GlassCard(
                    child: ListTile(
                      leading: const Icon(Icons.list_alt, color: Color(0xFFFF6B00)),
                      title: Text('${data[widget.titleField] ?? d.id}'),
                      subtitle: Text('Status: ${data['status'] ?? ''}'),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          IconButton(onPressed: () => _edit(d), icon: const Icon(Icons.edit_outlined)),
                          IconButton(onPressed: () => d.reference.delete(), icon: const Icon(Icons.delete_outline)),
                        ],
                      ),
                    ),
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }
}

class _OrdersTab extends StatelessWidget {
  final String uid;
  final String? vendorId;
  const _OrdersTab({required this.uid, this.vendorId});

  @override
  Widget build(BuildContext context) {
    if (vendorId == null) {
      return const Padding(
        padding: EdgeInsets.all(24),
        child: EmptyState(title: 'No vendor profile', subtitle: 'Create a vendor profile to receive food orders', icon: Icons.store_outlined),
      );
    }
    return DefaultTabController(
      length: 3,
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text('Incoming Orders', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
            const SizedBox(height: 12),
            const TabBar(tabs: [
              Tab(text: 'Food'),
              Tab(text: 'Stays'),
              Tab(text: 'Appointments'),
            ]),
            Expanded(
              child: TabBarView(children: [
                _OrderList(
                  query: FirebaseFirestore.instance.collection('food_orders').where('vendorId', isEqualTo: vendorId),
                  statuses: const ['pending', 'confirmed', 'preparing', 'ready_for_collection', 'completed', 'cancelled'],
                ),
                _OrderList(
                  query: FirebaseFirestore.instance.collection('accommodation_requests').where('providerId', isEqualTo: uid),
                  statuses: const ['pending', 'approved', 'rejected', 'completed'],
                ),
                _OrderList(
                  query: FirebaseFirestore.instance.collection('medical_appointments').where('providerId', isEqualTo: uid),
                  statuses: const ['pending', 'confirmed', 'completed', 'cancelled'],
                ),
              ]),
            ),
          ],
        ),
      ),
    );
  }
}

class _OrderList extends StatelessWidget {
  final Query query;
  final List<String> statuses;
  const _OrderList({required this.query, required this.statuses});

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<QuerySnapshot>(
      stream: query.snapshots(),
      builder: (ctx, snap) {
        if (snap.connectionState == ConnectionState.waiting) return const LoadingState();
        if (snap.hasError) return ErrorState(message: '${snap.error}');
        final docs = snap.data!.docs;
        if (docs.isEmpty) return const EmptyState(title: 'No orders yet', icon: Icons.receipt_long_outlined);
        return ListView.builder(
          itemCount: docs.length,
          itemBuilder: (_, i) {
            final d = docs[i];
            final data = d.data() as Map<String, dynamic>;
            return GlassCard(
              child: ListTile(
                leading: const Icon(Icons.receipt_long, color: Color(0xFFFF6B00)),
                title: Text('${data['id'] ?? d.id}'.substring(0, math.min(8, '${data['id'] ?? d.id}'.length))),
                subtitle: Text('Student: ${data['studentId'] ?? ''}'),
                trailing: DropdownButton<String>(
                  value: statuses.contains(data['status']) ? data['status'] as String : statuses.first,
                  items: statuses.map((s) => DropdownMenuItem(value: s, child: Text(s))).toList(),
                  onChanged: (v) {
                    if (v != null) {
                      d.reference.update({'status': v, 'updatedAt': FieldValue.serverTimestamp()});
                    }
                  },
                ),
              ),
            );
          },
        );
      },
    );
  }
}

class _ProfileTab extends StatefulWidget {
  final String uid;
  const _ProfileTab({required this.uid});

  @override
  State<_ProfileTab> createState() => _ProfileTabState();
}

class _ProfileTabState extends State<_ProfileTab> {
  final _displayName = TextEditingController();
  final _phone = TextEditingController();
  final _address = TextEditingController();
  final _emergency = TextEditingController();
  bool _loaded = false;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final doc = await FirebaseFirestore.instance.collection('users').doc(widget.uid).get();
    final data = doc.data() ?? {};
    _displayName.text = '${data['displayName'] ?? ''}';
    _phone.text = '${data['phone'] ?? ''}';
    _address.text = '${data['address'] ?? ''}';
    _emergency.text = '${data['emergencyContact'] ?? ''}';
    if (mounted) setState(() => _loaded = true);
  }

  Future<void> _save() async {
    setState(() => _saving = true);
    try {
      await FirebaseFirestore.instance.collection('users').doc(widget.uid).update({
        'displayName': _displayName.text.trim(),
        'phone': _phone.text.trim(),
        'address': _address.text.trim(),
        'emergencyContact': _emergency.text.trim(),
        'updatedAt': FieldValue.serverTimestamp(),
      });
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Profile saved')));
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Save failed: $e')));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    if (!_loaded) return const LoadingState();
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: Align(
        alignment: Alignment.topCenter,
        child: SizedBox(
          width: 560,
          child: GlassCard(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(controller: _displayName, decoration: const InputDecoration(labelText: 'Display name', border: OutlineInputBorder())),
                const SizedBox(height: 12),
                TextField(controller: _phone, decoration: const InputDecoration(labelText: 'Phone', border: OutlineInputBorder())),
                const SizedBox(height: 12),
                TextField(controller: _address, decoration: const InputDecoration(labelText: 'Address', border: OutlineInputBorder())),
                const SizedBox(height: 12),
                TextField(controller: _emergency, decoration: const InputDecoration(labelText: 'Emergency contact', border: OutlineInputBorder())),
                const SizedBox(height: 20),
                ElevatedButton.icon(
                  onPressed: _saving ? null : _save,
                  icon: const Icon(Icons.save),
                  label: const Text('Save profile'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
