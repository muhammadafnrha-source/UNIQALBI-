// lib/src/responsive/adaptive_scaffold.dart
import 'package:flutter/material.dart';
import '../widgets/glass_bottom_nav.dart';

class AdaptiveScaffold extends StatelessWidget {
  final Widget body;
  final int currentIndex;
  final ValueChanged<int> onNavTap;
  final List<GlassNavItem> navItems;
  final PreferredSizeWidget? appBar;
  final Widget? drawer;
  const AdaptiveScaffold({super.key, required this.body, required this.currentIndex, required this.onNavTap, required this.navItems, this.appBar, this.drawer});

  @override
  Widget build(BuildContext context) {
    final isDesktop = MediaQuery.of(context).size.width >= 900;
    if (isDesktop) {
      return Scaffold(
        appBar: appBar,
        body: Row(
          children: [
            NavigationRail(
              selectedIndex: currentIndex,
              onDestinationSelected: onNavTap,
              destinations: navItems.map((e) => NavigationRailDestination(icon: Icon(e.icon), label: Text(e.label))).toList(),
            ),
            const VerticalDivider(width: 1),
            Expanded(child: body),
          ],
        ),
      );
    }
    return Scaffold(
      appBar: appBar,
      drawer: drawer,
      body: body,
      bottomNavigationBar: GlassBottomNav(currentIndex: currentIndex, onTap: onNavTap, items: navItems),
    );
  }
}
