import 'package:flutter/material.dart';

class CropIconData {
  final String emoji;
  final IconData icon;
  final Color color;

  const CropIconData({
    required this.emoji,
    required this.icon,
    required this.color,
  });
}

class CropIcons {
  static const CropIconData defaultCrop = CropIconData(
    emoji: '🌱',
    icon: Icons.eco,
    color: Color(0xFF4CAF50),
  );

  /// Map of crop keywords (English and Filipino) to crop icon metadata
  static String _normalize(String name) {
    return name.trim().toLowerCase();
  }

  /// Returns the matching emoji for a given crop name
  static String cropEmojiFor(String cropName) {
    return cropIconFor(cropName).emoji;
  }

  /// Returns the matching CropIconData (emoji, Material Icon, and Accent Color)
  static CropIconData cropIconFor(String cropName) {
    final clean = _normalize(cropName);
    if (clean.isEmpty) return defaultCrop;

    if (clean.contains('corn') || clean.contains('mais')) {
      return const CropIconData(emoji: '🌽', icon: Icons.grass, color: Color(0xFFFBC02D));
    }
    if (clean.contains('lettuce') || clean.contains('pechay') || clean.contains('cabbage') || clean.contains('repolyo')) {
      return const CropIconData(emoji: '🥬', icon: Icons.spa, color: Color(0xFF388E3C));
    }
    if (clean.contains('tomato') || clean.contains('kamatis')) {
      return const CropIconData(emoji: '🍅', icon: Icons.circle, color: Color(0xFFE53935));
    }
    if (clean.contains('rice') || clean.contains('palay') || clean.contains('bigas')) {
      return const CropIconData(emoji: '🌾', icon: Icons.grain, color: Color(0xFFF57F17));
    }
    if (clean.contains('cassava') || clean.contains('kamoteng kahoy') || clean.contains('kamote') || clean.contains('potato') || clean.contains('patatas')) {
      return const CropIconData(emoji: '🥔', icon: Icons.landscape, color: Color(0xFF8D6E63));
    }
    if (clean.contains('eggplant') || clean.contains('talong')) {
      return const CropIconData(emoji: '🍆', icon: Icons.circle, color: Color(0xFF7B1FA2));
    }
    if (clean.contains('banana') || clean.contains('saging')) {
      return const CropIconData(emoji: '🍌', icon: Icons.shopping_bag_outlined, color: Color(0xFFFDD835));
    }
    if (clean.contains('mango') || clean.contains('manga') || clean.contains('mangga')) {
      return const CropIconData(emoji: '🥭', icon: Icons.circle, color: Color(0xFFFB8C00));
    }
    if (clean.contains('onion') || clean.contains('sibuyas')) {
      return const CropIconData(emoji: '🧅', icon: Icons.center_focus_strong, color: Color(0xFFAB47BC));
    }
    if (clean.contains('garlic') || clean.contains('bawang')) {
      return const CropIconData(emoji: '🧄', icon: Icons.center_focus_weak, color: Color(0xFF78909C));
    }
    if (clean.contains('carrot') || clean.contains('karot')) {
      return const CropIconData(emoji: '🥕', icon: Icons.spa, color: Color(0xFFF57C00));
    }
    if (clean.contains('chili') || clean.contains('sili') || clean.contains('pepper')) {
      return const CropIconData(emoji: '🌶️', icon: Icons.local_fire_department, color: Color(0xFFD32F2F));
    }
    if (clean.contains('pineapple') || clean.contains('piña') || clean.contains('pina')) {
      return const CropIconData(emoji: '🍍', icon: Icons.eco_outlined, color: Color(0xFFFFA000));
    }
    if (clean.contains('coconut') || clean.contains('niyog') || clean.contains('buko')) {
      return const CropIconData(emoji: '🥥', icon: Icons.circle_outlined, color: Color(0xFF6D4C41));
    }

    return defaultCrop;
  }
}
