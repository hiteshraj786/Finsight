import 'package:flutter/material.dart';

class CategoryColors {
  CategoryColors._();

  static const Color foodAndDining = Color(0xFF7F3DFF); // Vibrant Purple
  static const Color shopping = Color(0xFFFC8B3D); // Orange
  static const Color billsAndUtilities = Color(0xFF007AFF); // Electric Blue
  static const Color transport = Color(0xFF00A86B); // Emerald Green
  static const Color entertainment = Color(0xFFFD3C4A); // Ruby Red
  static const Color health = Color(0xFF00C896); // Mint Green
  static const Color others = Color(0xFF91919F); // Slate Gray

  static Color forCategory(String category) {
    final normalized = category.toLowerCase().trim();
    if (normalized.contains('food') || normalized.contains('dining')) {
      return foodAndDining;
    }
    if (normalized.contains('vegetable') ||
        normalized.contains('fruit') ||
        normalized.contains('grocery')) {
      return const Color(0xFF10B981);
    }
    if (normalized.contains('shop')) {
      return shopping;
    }
    if (normalized.contains('bill') ||
        normalized.contains('utility') ||
        normalized.contains('rent') ||
        normalized.contains('housing')) {
      return billsAndUtilities;
    }
    if (normalized.contains('transport') ||
        normalized.contains('travel') ||
        normalized.contains('fuel')) {
      return transport;
    }
    if (normalized.contains('entertain') ||
        normalized.contains('movie') ||
        normalized.contains('game') ||
        normalized.contains('subscrip')) {
      return entertainment;
    }
    if (normalized.contains('health') ||
        normalized.contains('medical') ||
        normalized.contains('care')) {
      return health;
    }
    if (normalized.contains('invest')) {
      return const Color(0xFF6366F1);
    }
    if (normalized.contains('gift') || normalized.contains('donat')) {
      return const Color(0xFFEC4899);
    }
    return others;
  }

  static IconData iconForCategory(String category) {
    final normalized = category.toLowerCase().trim();
    if (normalized.contains('food') || normalized.contains('dining')) {
      return Icons.restaurant_rounded;
    }
    if (normalized.contains('vegetable') || normalized.contains('fruit')) {
      return Icons.eco_rounded;
    }
    if (normalized.contains('grocery')) {
      return Icons.shopping_cart_outlined;
    }
    if (normalized.contains('shop')) {
      return Icons.shopping_bag_outlined;
    }
    if (normalized.contains('rent') || normalized.contains('housing')) {
      return Icons.home_outlined;
    }
    if (normalized.contains('bill') || normalized.contains('utility')) {
      return Icons.receipt_long_outlined;
    }
    if (normalized.contains('fuel')) {
      return Icons.local_gas_station_outlined;
    }
    if (normalized.contains('transport') || normalized.contains('travel')) {
      return Icons.directions_car_outlined;
    }
    if (normalized.contains('subscrip')) {
      return Icons.subscriptions_outlined;
    }
    if (normalized.contains('entertain') ||
        normalized.contains('movie') ||
        normalized.contains('game')) {
      return Icons.movie_outlined;
    }
    if (normalized.contains('care')) {
      return Icons.spa_outlined;
    }
    if (normalized.contains('health') || normalized.contains('medical')) {
      return Icons.favorite_border_rounded;
    }
    if (normalized.contains('invest')) {
      return Icons.trending_up_rounded;
    }
    if (normalized.contains('gift') || normalized.contains('donat')) {
      return Icons.card_giftcard_outlined;
    }
    return Icons.category_outlined;
  }
}
