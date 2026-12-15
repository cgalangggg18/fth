/// Rules for a crop the farmer types in when it is not in the server's crop
/// type list ("Other (type your crop)"). Used by the farmer forms and by the
/// farmer and buyer screens that show a listing's crop name.
///
/// The live server needs an existing crop type for every listing, so a
/// typed crop is published as (in this order):
/// 1. the listed type with the same name ("tomato" -> "Tomatoes"),
/// 2. else the server's catch-all type ("Other", "Iba pa"), with the typed
///    name kept in the listing title ("Dragon fruit – Red"),
/// 3. else the typed name itself (`crop_name`), for servers that can add it.
class CustomCrop {
  CustomCrop._();

  /// Longest crop name or listing title the server accepts.
  static const int maxLength = 255;

  /// Joins the crop name and the farmer's own words in a listing title.
  static const String titleSeparator = ' – ';

  /// Trims and collapses spaces: "  dragon   fruit " -> "dragon fruit".
  static String clean(String? raw) => (raw ?? '').trim().replaceAll(RegExp(r'\s+'), ' ');

  /// [clean] with a capital first letter: "dragon fruit" -> "Dragon fruit".
  static String tidyName(String? raw) {
    final name = clean(raw);
    if (name.isEmpty) return name;
    return name[0].toUpperCase() + name.substring(1);
  }

  // Letters of any language (with accents), digits, spaces and a few marks.
  static final RegExp _allowed = RegExp(r"^[\p{L}\p{M}\p{N} .,'’()/&–—-]+$", unicode: true);
  static final RegExp _letter = RegExp(r'\p{L}', unicode: true);

  /// Error text for a typed crop name, or null when it is fine.
  static String? validateName(String? raw) {
    final name = clean(raw);
    if (name.isEmpty) return 'Type the name of your crop.';
    if (name.length > maxLength) return 'The crop name is too long. Keep it under $maxLength characters.';
    if (!_letter.hasMatch(name)) return 'A crop name needs letters, e.g. Dragon fruit.';
    if (!_allowed.hasMatch(name)) return 'Use only letters, numbers, spaces and simple marks like - ( ) . ,';
    if (isGenericType(name)) return 'Type the real name of your crop, e.g. Dragon fruit.';
    return null;
  }

  /// Error text for a listing title, or null. A custom crop keeps its name
  /// in the title, so for one ([customCrop]) that name must also be valid.
  static String? validateTitle(String? raw, {bool customCrop = false}) {
    final title = clean(raw);
    if (title.isEmpty) return customCrop ? 'Type the name of your crop.' : 'Enter a listing title.';
    if (title.length > maxLength) return 'The title is too long. Keep it under $maxLength characters.';
    if (customCrop) return validateName(splitTitle(title).name);
    return null;
  }

  // Catch-all crop types, compared without case, spaces or marks. ("Iba"
  // alone is left out: it is also a fruit, bilimbi.)
  static const Set<String> _fallbackKeys = {
    'other', 'others', 'othercrop', 'othercrops', 'otherspecify', 'othersspecify',
    'ibapa', 'ibapangpananim', 'misc', 'miscellaneous', 'unlisted', 'notlisted',
    'uncategorized', 'uncategorised', 'custom', 'customcrop',
  };

  // Groups that don't name the crop either: "Other vegetables", "Iba pang gulay".
  static final RegExp _genericStart = RegExp(r'^(others?|iba pa|iba pang)\b');

  /// True for a type that only means "some other crop" ("Other", "Others",
  /// "Iba pa", "Miscellaneous"). A typed crop is published under it.
  static bool isFallbackType(String? type) => _fallbackKeys.contains(_key(type));

  /// True when the type does not name the crop itself: [isFallbackType] or a
  /// group like "Other vegetables". Such listings carry the crop name in
  /// their title, so screens show the title instead of the type.
  static bool isGenericType(String? type) =>
      isFallbackType(type) || _genericStart.hasMatch(clean(type).toLowerCase());

  /// The first catch-all type in [types] ("Other"), or null when none.
  static String? fallbackTypeIn(Iterable<String> types) {
    for (final type in types) {
      if (isFallbackType(type)) return type;
    }
    return null;
  }

  /// The type in [types] that is the same crop as [name], ignoring case,
  /// spaces, marks and a simple plural ("tomato" = "Tomatoes", "red onion" =
  /// "Red Onions"). Generic types never match. Null when none does.
  static String? matchType(String name, Iterable<String> types) {
    final key = _key(name);
    if (key.isEmpty) return null;
    final candidates = types.where((type) => !isGenericType(type)).toList();
    // An exact match wins over a plural one ("Pea" before "Peas").
    for (final type in candidates) {
      if (_key(type) == key) return type;
    }
    final forms = _forms(key);
    for (final type in candidates) {
      if (_forms(_key(type)).any(forms.contains)) return type;
    }
    return null;
  }

  /// Listing title for a typed crop: the crop name, plus the farmer's own
  /// title when it adds something. ("Dragon fruit", "Red") -> "Dragon fruit –
  /// Red"; ("Dragon fruit", "") -> "Dragon fruit"; ("Dragon fruit", "Fresh
  /// dragon fruit!") -> "Dragon fruit – Fresh dragon fruit!". The crop name
  /// always comes first, because screens read it back with [splitTitle].
  /// Never longer than [maxLength].
  static String titleFor(String cropName, String extra) {
    final name = tidyName(cropName);
    final words = clean(extra);
    if (words.isEmpty) return _cut(name, maxLength);
    // The farmer's title already starts with the crop name ("Dragon fruit"
    // or "Dragon fruit – Red"): keep it as typed.
    if (splitTitle(words).name.toLowerCase() == name.toLowerCase()) return _cut(words, maxLength);
    final room = maxLength - name.length - titleSeparator.length;
    if (room <= 0) return _cut(name, maxLength);
    return '$name$titleSeparator${_cut(words, room)}';
  }

  // " – ", " — " or " - " between the crop name and the extra words.
  static final RegExp _separator = RegExp(r'\s+[–—-]\s+');

  /// Splits a custom crop's title into the crop name and the extra words:
  /// "Dragon fruit – Red" -> (name: "Dragon fruit", extra: "Red");
  /// "Dragon fruit" -> (name: "Dragon fruit", extra: null).
  static ({String name, String? extra}) splitTitle(String title) {
    final text = clean(title);
    final match = _separator.firstMatch(text);
    if (match == null || match.start == 0) return (name: text, extra: null);
    final extra = text.substring(match.end).trim();
    return (name: text.substring(0, match.start).trim(), extra: extra.isEmpty ? null : extra);
  }

  /// The crop name to show for a listing: its crop type ("Onion"), or the
  /// crop name from its [title] when the type is generic ("Other"). Null
  /// when both are empty.
  static String? displayName(String? cropType, String? title) {
    final type = clean(cropType);
    final name = clean(title);
    if (name.isNotEmpty && isGenericType(type)) return splitTitle(name).name;
    if (type.isNotEmpty) return type;
    return name.isEmpty ? null : name;
  }

  /// What to publish for a typed crop name, following the order at the top
  /// of this class. [types] are the server's crop types (with ids).
  static CustomCropChoice choose(String typedName, {String title = '', required Iterable<String> types}) {
    final name = tidyName(typedName);
    final words = clean(title);
    final match = matchType(name, types);
    if (match != null) {
      return CustomCropChoice(cropName: name, cropType: match, matched: true, title: words.isEmpty ? match : words);
    }
    return CustomCropChoice(cropName: name, cropType: fallbackTypeIn(types), matched: false, title: titleFor(name, words));
  }

  /// Lower case letters and digits only: "Red-Onions " -> "redonions".
  static String _key(String? text) =>
      (text ?? '').toLowerCase().replaceAll(RegExp(r'[^\p{L}\p{N}]+', unicode: true), '');

  /// [key] and its simple singular forms ("berries" -> "berry", "tomatoes"
  /// -> "tomato", "onions" -> "onion"). Short words are left alone.
  static Set<String> _forms(String key) {
    final forms = {key};
    if (key.length < 4) return forms;
    if (key.endsWith('ies')) forms.add('${key.substring(0, key.length - 3)}y');
    if (key.endsWith('es')) forms.add(key.substring(0, key.length - 2));
    if (key.endsWith('s')) forms.add(key.substring(0, key.length - 1));
    return forms;
  }

  static String _cut(String text, int max) => text.length <= max ? text : text.substring(0, max).trimRight();
}

/// What the publish form sends for a typed crop (see [CustomCrop.choose]).
class CustomCropChoice {
  /// The tidied crop name the farmer typed ("Dragon fruit").
  final String cropName;

  /// The server crop type to use, or null when none fits: then [cropName]
  /// is sent as `crop_name` for the server to add.
  final String? cropType;

  /// True when [cropType] is the same crop as [cropName] ("Tomatoes").
  final bool matched;

  /// The listing title to send.
  final String title;

  const CustomCropChoice({
    required this.cropName,
    required this.cropType,
    required this.matched,
    required this.title,
  });

  /// True when [cropType] is a catch-all like "Other".
  bool get usesFallback => cropType != null && !matched;
}
