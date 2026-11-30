// Resilient icon mapping for admin-managed service categories.
//
// Firestore `icon` values are free-form strings and may be missing, null or
// misspelled. Every unknown value resolves to a visible generic glyph; no
// tile ever renders a blank/transparent icon.
import 'package:flutter/material.dart';

/// Always-visible fallback for an unknown or missing service icon.
const IconData fallbackServiceIcon = Icons.widgets_rounded;

IconData? _knownIcon(Object? value) {
  if (value is! String) return null;
  final key = value.trim().toLowerCase();
  if (key.isEmpty) return null;
  switch (key) {
    case 'food':
    case 'restaurant':
    case 'restaurant_rounded':
    case 'fastfood':
    case 'meal':
      return Icons.restaurant_rounded;
    case 'transport':
    case 'bus':
    case 'directions_bus':
    case 'directions_bus_rounded':
      return Icons.directions_bus_rounded;
    case 'accommodation':
    case 'housing':
    case 'home':
    case 'home_rounded':
    case 'bed':
      return Icons.home_rounded;
    case 'healthcare':
    case 'health':
    case 'hospital':
    case 'local_hospital':
    case 'medical':
      return Icons.local_hospital_rounded;
    case 'jobs':
    case 'job':
    case 'work':
    case 'briefcase':
      return Icons.work_rounded;
    case 'community':
    case 'forum':
    case 'chat':
      return Icons.forum_rounded;
    case 'uniqsnap':
    case 'camera':
    case 'camera_alt':
    case 'stories':
      return Icons.camera_alt_rounded;
    case 'kalbi_ai':
    case 'ai':
    case 'sparkles':
    case 'auto_awesome':
      return Icons.auto_awesome_rounded;
    case 'drone_delivery':
    case 'delivery':
    case 'flight':
      return Icons.flight_rounded;
    case 'shopping':
    case 'cart':
    case 'shopping_cart':
      return Icons.shopping_cart_rounded;
    case 'education':
    case 'school':
      return Icons.school_rounded;
    case 'announcement':
    case 'campaign':
      return Icons.campaign_rounded;
    default:
      return null;
  }
}

/// Maps one free-form catalog value to an icon, falling back visibly.
IconData serviceIconForValue(Object? value) =>
    _knownIcon(value) ?? fallbackServiceIcon;

/// Prefers the explicit `icon` field, then the stable category `key`, and
/// finally a visible generic icon. Null/empty/unknown values are all safe.
IconData serviceIconForCategory({Object? icon, Object? key}) =>
    _knownIcon(icon) ?? _knownIcon(key) ?? fallbackServiceIcon;
