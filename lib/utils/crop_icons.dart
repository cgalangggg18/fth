import 'package:flutter/material.dart';

/// How a crop is drawn when it has no photo: an emoji, a Material icon and
/// a tint colour for the box behind it.
class CropIconData {
  final String emoji;
  final IconData icon;
  final Color color;

  /// What the name was recognised as, e.g. "Rice", "Leafy greens", or
  /// "Crop" when it was not recognised at all.
  final String label;

  /// True when only the crop's family was recognised (e.g. "Leafy greens"),
  /// not the crop itself.
  final bool isCategory;

  const CropIconData({
    required this.emoji,
    required this.icon,
    required this.color,
    this.label = 'Crop',
    this.isCategory = false,
  });
}

/// Picks the emoji, icon and tint for a crop name, in English or Filipino.
///
/// Names are matched case-insensitively, word by word, so "Premium Palay
/// batch A" is rice but "Manila" is not "mani" (peanut).
///
/// Only emoji from Emoji 5.0 or older are used, so they render on Android 8
/// and newer. Crops without their own emoji (onion, garlic, okra, mango,
/// leafy greens, ...) use the closest safe emoji, and the tint colour tells
/// them apart.
class CropIcons {
  /// Shown for names we don't recognise.
  static const CropIconData defaultCrop = CropIconData(
    emoji: '🌱',
    icon: Icons.eco,
    color: Color(0xFF4CAF50),
  );

  /// Returns the matching emoji for a given crop name
  static String cropEmojiFor(String cropName) {
    return cropIconFor(cropName).emoji;
  }

  /// Returns the matching CropIconData (emoji, Material Icon, and Accent Color):
  /// the crop itself, else its family (e.g. "Leafy greens"), else [defaultCrop].
  static CropIconData cropIconFor(String cropName) {
    final words = _wordsOf(cropName);
    if (words.trim().isEmpty) return defaultCrop;
    return _find(_crops, words) ?? _find(_categories, words) ?? defaultCrop;
  }

  /// Best icon for several names of the same crop, e.g. the crop type and
  /// the listing title. A real crop in any name beats a family-only match.
  static CropIconData cropIconForAny(Iterable<String?> names) {
    CropIconData? category;
    for (final name in names) {
      if (name == null) continue;
      final icon = cropIconFor(name);
      if (identical(icon, defaultCrop)) continue;
      if (!icon.isCategory) return icon;
      category ??= icon;
    }
    return category ?? defaultCrop;
  }

  /// Lower case, accents removed ("piña" -> "pina") and every run of
  /// non-letters turned into one space, with a space at both ends:
  /// "Kamoteng-Kahoy (Grade A)" -> " kamoteng kahoy grade a ".
  static String _wordsOf(String name) {
    var text = name.toLowerCase();
    _accents.forEach((accented, plain) => text = text.replaceAll(accented, plain));
    text = text.replaceAll(RegExp(r'[^a-z0-9]+'), ' ').trim();
    return ' $text ';
  }

  static const Map<String, String> _accents = {
    'á': 'a', 'à': 'a', 'â': 'a', 'é': 'e', 'è': 'e', 'ê': 'e', 'í': 'i', 'ì': 'i',
    'î': 'i', 'ó': 'o', 'ò': 'o', 'ô': 'o', 'ú': 'u', 'ù': 'u', 'û': 'u', 'ñ': 'n',
  };

  static CropIconData? _find(List<(List<String>, CropIconData)> table, String words) {
    for (final entry in table) {
      if (entry.$1.any((keyword) => _hasWord(words, keyword))) return entry.$2;
    }
    return null;
  }

  /// True when [keyword] appears as whole word(s) in [words]. Keywords of 5+
  /// letters also match their English plural ("tomatoes", "onions"); short
  /// Filipino words like "mani" or "sili" must match exactly.
  static bool _hasWord(String words, String keyword) {
    if (words.contains(' $keyword ')) return true;
    if (keyword.length < 5) return false;
    return words.contains(' ${keyword}s ') || words.contains(' ${keyword}es ');
  }

  // Crops we know, checked in order. A longer name goes before a shorter one
  // inside it ("sweet potato" before "potato", "bell pepper" before "pepper",
  // "water spinach" before "spinach").
  static const List<(List<String>, CropIconData)> _crops = [
    // Grains and legumes
    (['rice', 'palay', 'bigas', 'malagkit', 'dinorado'],
        CropIconData(emoji: '🌾', icon: Icons.grain, color: Color(0xFFF57F17), label: 'Rice')),
    (['corn', 'mais', 'maize'],
        CropIconData(emoji: '🌽', icon: Icons.grass, color: Color(0xFFFBC02D), label: 'Corn')),
    (['peanut', 'mani', 'groundnut'],
        CropIconData(emoji: '🥜', icon: Icons.grain, color: Color(0xFFA1887F), label: 'Peanut')),
    // No bean emoji before Emoji 14: green-tinted peanut (legume) instead.
    (['mongo', 'monggo', 'munggo', 'mung', 'mung bean', 'mungbean', 'balatong', 'togue', 'toge'],
        CropIconData(emoji: '🫘', icon: Icons.grain, color: Color(0xFF689F38), label: 'Mung bean')),

    // Tomato, onions, garlic, eggplant. The onion and garlic emoji are
    // Emoji 12, so they use the chestnut (closest bulb shape) with their own tint.
    (['tomato', 'kamatis'],
        CropIconData(emoji: '🍅', icon: Icons.circle, color: Color(0xFFE53935), label: 'Tomato')),
    (['white onion', 'yellow onion', 'sibuyas puti', 'puting sibuyas', 'sibuyas bombay', 'bombay'],
        CropIconData(emoji: '🧅', icon: Icons.circle_outlined, color: Color(0xFFC8A165), label: 'White onion')),
    (['onion', 'sibuyas', 'shallot', 'lasona'],
        CropIconData(emoji: '🧅', icon: Icons.circle, color: Color(0xFFAD1457), label: 'Red onion')),
    (['garlic', 'bawang'],
        CropIconData(emoji: '🧄', icon: Icons.circle_outlined, color: Color(0xFF78909C), label: 'Garlic')),
    (['eggplant', 'talong', 'aubergine', 'brinjal'],
        CropIconData(emoji: '🍆', icon: Icons.circle, color: Color(0xFF7B1FA2), label: 'Eggplant')),

    // Fruits. Calamansi is a small round mandarin hybrid, so it gets the
    // tangerine (with a green tint); the oval lemon is kept for mango.
    (['calamansi', 'kalamansi', 'calamondin', 'kalamunding', 'calamonding'],
        CropIconData(emoji: '🍋‍🟩', icon: Icons.circle, color: Color(0xFF7CB342), label: 'Calamansi')),
    (['banana', 'saging', 'saba', 'lakatan', 'latundan', 'cavendish'],
        CropIconData(emoji: '🍌', icon: Icons.eco, color: Color(0xFFFDD835), label: 'Banana')),
    // The mango emoji is Emoji 11 (not on Android 8): the yellow oval lemon
    // looks most like a ripe carabao mango, with the mango's orange tint.
    (['mango', 'mangga', 'manga'],
        CropIconData(emoji: '🥭', icon: Icons.circle, color: Color(0xFFFB8C00), label: 'Mango')),
    (['coconut', 'niyog', 'buko', 'copra', 'kopra'],
        CropIconData(emoji: '🥥', icon: Icons.circle_outlined, color: Color(0xFF6D4C41), label: 'Coconut')),
    (['pineapple', 'pine apple', 'pinya', 'pina'],
        CropIconData(emoji: '🍍', icon: Icons.eco_outlined, color: Color(0xFFFFA000), label: 'Pineapple')),
    // No papaya emoji: the melon is the closest shape.
    (['papaya', 'kapaya'],
        CropIconData(emoji: '🍈', icon: Icons.circle, color: Color(0xFFFF7043), label: 'Papaya')),
    (['watermelon', 'water melon', 'pakwan'],
        CropIconData(emoji: '🍉', icon: Icons.circle, color: Color(0xFFEF5350), label: 'Watermelon')),

    // Leafy greens. The "leafy green" emoji is Emoji 11 (not on Android 8),
    // so pechay, lettuce, cabbage, mustasa and spinach share the green salad
    // 🥗, each with its own tint.
    (['kangkong', 'water spinach', 'swamp cabbage'],
        CropIconData(emoji: '🌿', icon: Icons.grass, color: Color(0xFF2E7D32), label: 'Kangkong')),
    (['pechay', 'petsay', 'bok choy', 'bokchoy', 'pak choi', 'pakchoi'],
        CropIconData(emoji: '🥬', icon: Icons.spa, color: Color(0xFF43A047), label: 'Pechay')),
    (['lettuce', 'litsugas', 'letsugas', 'romaine'],
        CropIconData(emoji: '🥬', icon: Icons.spa, color: Color(0xFF8BC34A), label: 'Lettuce')),
    (['cabbage', 'repolyo'],
        CropIconData(emoji: '🥬', icon: Icons.spa, color: Color(0xFF9CCC65), label: 'Cabbage')),
    (['mustasa', 'mustard'],
        CropIconData(emoji: '🥬', icon: Icons.spa, color: Color(0xFFAFB42B), label: 'Mustard greens')),
    (['malunggay', 'moringa', 'kalunggay'],
        CropIconData(emoji: '🍃', icon: Icons.eco, color: Color(0xFF558B2F), label: 'Malunggay')),
    (['spinach', 'espinaka', 'alugbati'],
        CropIconData(emoji: '🌿', icon: Icons.spa, color: Color(0xFF1B5E20), label: 'Spinach')),

    // Root crops. Only potato, sweet potato and carrot have an emoji, so the
    // others use the closest one with their own tint.
    (['cassava', 'kamoteng kahoy', 'balinghoy', 'manioc', 'yuca', 'tapioca'],
        CropIconData(emoji: '🥔', icon: Icons.landscape, color: Color(0xFF5D4037), label: 'Cassava')),
    (['kamote', 'camote', 'sweet potato', 'sweetpotato'],
        CropIconData(emoji: '🍠', icon: Icons.landscape, color: Color(0xFFD84315), label: 'Sweet potato')),
    (['gabi', 'taro'],
        CropIconData(emoji: '🥔', icon: Icons.landscape, color: Color(0xFF7E57C2), label: 'Taro')),
    (['ube', 'ubi', 'purple yam'],
        CropIconData(emoji: '🍠', icon: Icons.landscape, color: Color(0xFF6A1B9A), label: 'Ube')),
    (['potato', 'patatas'],
        CropIconData(emoji: '🥔', icon: Icons.landscape, color: Color(0xFF8D6E63), label: 'Potato')),
    (['carrot', 'karot'],
        CropIconData(emoji: '🥕', icon: Icons.spa, color: Color(0xFFF57C00), label: 'Carrot')),
    (['radish', 'raddish', 'labanos', 'daikon'],
        CropIconData(emoji: '🥕', icon: Icons.spa, color: Color(0xFFEC407A), label: 'Radish')),
    (['ginger', 'luya'],
        CropIconData(emoji: '🥔', icon: Icons.spa, color: Color(0xFFF9A825), label: 'Ginger')),

    // Other vegetables. No okra, string bean or bell pepper emoji before
    // Emoji 13, so they share the closest one with their own tint.
    (['ampalaya', 'amplaya', 'bitter gourd', 'bitter melon', 'paria'],
        CropIconData(emoji: '🥒', icon: Icons.eco, color: Color(0xFF33691E), label: 'Ampalaya')),
    (['okra'],
        CropIconData(emoji: '🌶️', icon: Icons.eco, color: Color(0xFF7CB342), label: 'Okra')),
    (['sitaw', 'string bean', 'yardlong bean', 'yard long bean', 'long bean', 'baguio bean', 'green bean',
        'snap bean', 'habichuelas', 'habitsuelas'],
        CropIconData(emoji: '🥒', icon: Icons.eco, color: Color(0xFF9CCC65), label: 'String beans')),
    (['squash', 'kalabasa', 'calabaza', 'pumpkin'],
        CropIconData(emoji: '🎃', icon: Icons.circle, color: Color(0xFFE65100), label: 'Squash')),
    (['bell pepper', 'sweet pepper', 'green pepper', 'capsicum', 'pimiento'],
        CropIconData(emoji: '🌶️', icon: Icons.local_fire_department, color: Color(0xFFFF8F00), label: 'Bell pepper')),
    (['chili', 'chilli', 'chile', 'sili', 'siling', 'labuyo', 'hot pepper', 'pepper'],
        CropIconData(emoji: '🌶️', icon: Icons.local_fire_department, color: Color(0xFFD32F2F), label: 'Chili')),
    (['cucumber', 'pipino'],
        CropIconData(emoji: '🥒', icon: Icons.eco, color: Color(0xFF43A047), label: 'Cucumber')),
    (['mushroom', 'kabute', 'kabuti'],
        CropIconData(emoji: '🍄', icon: Icons.eco, color: Color(0xFF795548), label: 'Mushroom')),

    // Plantation crops. No sugarcane emoji: the bamboo stalk is closest.
    (['coffee', 'kape', 'arabica', 'robusta', 'liberica', 'excelsa', 'barako'],
        CropIconData(emoji: '☕', icon: Icons.coffee, color: Color(0xFF6D4C41), label: 'Coffee')),
    (['cacao', 'cocoa', 'kakaw'],
        CropIconData(emoji: '🍫', icon: Icons.cookie, color: Color(0xFF5D4037), label: 'Cacao')),
    (['sugarcane', 'sugar cane', 'tubo'],
        CropIconData(emoji: '🎋', icon: Icons.grass, color: Color(0xFF8BC34A), label: 'Sugarcane')),
  ];

  // Crop families, checked only when no crop above matched. Leafy and root
  // come before "vegetables" so "leafy vegetables" stays leafy.
  static const List<(List<String>, CropIconData)> _categories = [
    (['leafy', 'greens', 'leaf', 'leaves', 'dahon', 'talbos', 'herb', 'herbs', 'kale', 'celery', 'kintsay',
        'kinchay', 'saluyot', 'arugula', 'basil', 'parsley', 'salad'],
        CropIconData(emoji: '🥗', icon: Icons.spa, color: Color(0xFF81C784), label: 'Leafy greens', isCategory: true)),
    (['root crop', 'rootcrop', 'root', 'roots', 'tuber', 'lamang ugat', 'yam', 'yams', 'turnip', 'singkamas',
        'jicama', 'beet', 'beets', 'beetroot', 'turmeric', 'luyang dilaw', 'arrowroot', 'uraro', 'tugi'],
        CropIconData(emoji: '🥔', icon: Icons.landscape, color: Color(0xFFBCAAA4), label: 'Root crops', isCategory: true)),
    (['legume', 'bean', 'beans', 'pulse', 'pea', 'peas', 'soybean', 'soy', 'soya', 'lentil', 'chickpea',
        'garbanzo', 'patani', 'bataw', 'kadyos', 'pigeon pea'],
        CropIconData(emoji: '🥜', icon: Icons.grain, color: Color(0xFF6D4C41), label: 'Legumes', isCategory: true)),
    (['grain', 'cereal', 'wheat', 'trigo', 'sorghum', 'millet', 'barley', 'oat', 'oats', 'adlai', 'adlay', 'quinoa'],
        CropIconData(emoji: '🌾', icon: Icons.grain, color: Color(0xFF9E9D24), label: 'Grains', isCategory: true)),
    (['fruit', 'prutas', 'guava', 'bayabas', 'lanzones', 'rambutan', 'durian', 'jackfruit', 'langka', 'avocado',
        'abokado', 'orange', 'dalandan', 'dalanghita', 'pomelo', 'suha', 'lemon', 'lime', 'citrus', 'apple',
        'grape', 'strawberry', 'strawberries', 'berry', 'berries', 'melon', 'chico', 'atis', 'guyabano',
        'soursop', 'santol', 'mangosteen', 'marang', 'duhat', 'makopa', 'dragon fruit', 'dragonfruit', 'kiwi'],
        CropIconData(emoji: '🍎', icon: Icons.circle, color: Color(0xFFC62828), label: 'Fruits', isCategory: true)),
    (['vegetable', 'veggie', 'veg', 'gulay', 'sayote', 'chayote', 'upo', 'patola', 'gourd', 'broccoli',
        'cauliflower', 'asparagus', 'zucchini', 'leek', 'leeks', 'pinakbet'],
        CropIconData(emoji: '🥦', icon: Icons.eco, color: Color(0xFF2E7D32), label: 'Vegetables', isCategory: true)),
  ];
}

/// A crop's emoji on a soft tint of its colour, for lists without a photo.
class CropIconBox extends StatelessWidget {
  final CropIconData icon;
  final double size;
  final double radius;

  const CropIconBox({super.key, required this.icon, this.size = 40, this.radius = 10});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: icon.color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(radius),
      ),
      // The box has a fixed size, so the emoji ignores the Font Size setting
      // (a bigger emoji would be cut off at the box edges).
      child: Text(
        icon.emoji,
        textScaler: TextScaler.noScaling,
        style: TextStyle(fontSize: size * 0.55),
      ),
    );
  }
}
