// apps/student_app/lib/features/food/food_detail_screen.dart
import 'package:flutter/material.dart';
import 'package:uniqalbi_design_system/design_system.dart';

class FoodDetailScreen extends StatefulWidget {
  final String id;
  const FoodDetailScreen({super.key, required this.id});
  @override
  State<FoodDetailScreen> createState() => _FoodDetailScreenState();
}

class _FoodDetailScreenState extends State<FoodDetailScreen> {
  int _qty = 1;
  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: const GlassAppBar(title: 'Food Detail'),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Container(height: 220, decoration: BoxDecoration(color: Colors.grey.shade200, borderRadius: BorderRadius.circular(20)), child: const Center(child: Icon(Icons.fastfood, size: 80, color: Colors.grey))),
          const SizedBox(height: 16),
          const Text('Chicken Rice', style: TextStyle(fontSize: 22, fontWeight: FontWeight.w700)),
          const SizedBox(height: 4),
          const Text('LKR 850.00', style: TextStyle(color: Color(0xFFFF6B00), fontWeight: FontWeight.w700, fontSize: 18)),
          const SizedBox(height: 8),
          const Text('Ingredients: rice, chicken, spices. Allergens: none.', style: TextStyle(color: Colors.grey)),
          const SizedBox(height: 16),
          Row(
            children: [
              IconButton(onPressed: () => setState(() => _qty = (_qty > 1) ? _qty - 1 : 1), icon: const Icon(Icons.remove_circle_outline)),
              Text('$_qty', style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600)),
              IconButton(onPressed: () => setState(() => _qty++), icon: const Icon(Icons.add_circle_outline)),
            ],
          ),
          const SizedBox(height: 16),
          GlassButton(label: 'Add to Cart', onPressed: () => ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Added to cart')))),
        ],
      ),
    );
  }
}
