import 'package:flutter/material.dart';
import '../localization/app_phrases.dart';
import '../theme/app_theme.dart';
import 'crop_icons.dart';
import 'stable_network_image.dart';

// Ready-made crop photos (free licences, from Wikimedia Commons), shown when
// the farmer has not uploaded a photo. A crop without one keeps its icon.

typedef ReadyCropPhoto = ({String file, String name, String credit});

// An emoji or mark before the name, the name, then "(...)" or " – ..." .
final RegExp _parts = RegExp(r'^([^\p{L}]*)(.+?)(\s+\(.*\)|\s+[–—-]\s+.*)?$', unicode: true);

/// The ready-made photo of the first of [names] that has one ("Eggplant",
/// "🍆 Eggplant", "Eggplant (Long purple)"), or null.
ReadyCropPhoto? cropPhotoFor(List<String?> names) {
  for (final name in names) {
    final match = _parts.firstMatch((name ?? '').trim());
    if (match == null) continue;
    final photo = _photoNamed(match.group(2)!.trim().toLowerCase());
    if (photo != null) return photo;
  }
  return null;
}

/// By English name, by local name ("talong"), or by the end of a longer name
/// ("carabao mango" -> mango).
ReadyCropPhoto? _photoNamed(String name) {
  final exact = cropPhotos[name];
  if (exact != null) return exact;
  ReadyCropPhoto? best;
  var bestLength = 0;
  for (final entry in cropPhotos.entries) {
    final key = entry.key;
    if (cropLocalNames(key).contains(name)) return entry.value;
    if (key.length > bestLength && name.endsWith(' $key')) {
      best = entry.value;
      bestLength = key.length;
    }
  }
  return best;
}

/// A crop's picture, the same on every screen: the farmer's own photo, else
/// the ready-made photo of that crop, else the crop's icon on its tint.
///
/// [names] are tried in order, the server's crop type first. [sampleLabel]
/// marks a ready-made photo "Sample photo": use it where the picture is
/// large, so nobody takes it for this farmer's harvest.
class CropPicture extends StatelessWidget {
  final String? url;
  final List<String?> names;

  /// Null fills the parent.
  final double? size;
  final double radius;
  final bool sampleLabel;

  const CropPicture({
    super.key,
    this.url,
    required this.names,
    this.size,
    this.radius = 14,
    this.sampleLabel = false,
  });

  @override
  Widget build(BuildContext context) {
    final own = (url ?? '').trim();
    final hasOwn = own.startsWith('http');
    final icon = CropIcons.cropIconForAny([for (final n in names) n ?? '']);
    final photo = cropPhotoFor(names);

    Widget ready() {
      final fallback = Center(
        child: Text(icon.emoji, textScaler: TextScaler.noScaling, style: TextStyle(fontSize: size == null ? 48 : size! * 0.5)),
      );
      if (photo == null) return fallback;
      final image = Image.asset(
        'assets/images/crops/${photo.file}.jpg',
        fit: BoxFit.cover,
        width: double.infinity,
        height: double.infinity,
        errorBuilder: (_, _, _) => fallback,
      );
      if (!sampleLabel) return image;
      return Stack(
        fit: StackFit.expand,
        children: [
          image,
          Positioned(
            left: 8,
            bottom: 8,
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.62), borderRadius: BorderRadius.circular(10)),
              child: const TrText('Sample photo', style: TextStyle(fontSize: 11, color: Colors.white, fontWeight: FontWeight.w600)),
            ),
          ),
        ],
      );
    }

    return ExcludeSemantics(
      child: Container(
        width: size,
        height: size,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          color: Color.alphaBlend(icon.color.withValues(alpha: 0.14), AppColors.surface),
          borderRadius: BorderRadius.circular(radius),
        ),
        child: hasOwn
            ? Image(
                image: StableNetworkImage(own),
                fit: BoxFit.cover,
                width: double.infinity,
                height: double.infinity,
                errorBuilder: (_, _, _) => ready(),
              )
            : ready(),
      ),
    );
  }
}

/// Keyed by the server's English crop type, in lower case.
const Map<String, ReadyCropPhoto> cropPhotos = {
  'alibangbang leaves': (file: 'alibangbang_leaves', name: 'Alibangbang Leaves', credit: 'Vinayaraj CC BY-SA 3.0'),
  'alugbati': (file: 'alugbati', name: 'Alugbati', credit: 'Joydeep CC BY-SA 3.0'),
  'amaranth': (file: 'amaranth', name: 'Amaranth', credit: 'KWOJNG ekwiuel AWAN CC BY-SA 4.0'),
  'annatto': (file: 'annatto', name: 'Annatto', credit: 'Misterneedlemouse CC0'),
  'aratiles': (file: 'aratiles', name: 'Aratiles', credit: 'Srividya Vaidyanathan CC BY-SA 3.0'),
  'arrowroot': (file: 'arrowroot', name: 'Arrowroot', credit: 'KannanVM CC BY-SA 4.0'),
  'asparagus': (file: 'asparagus', name: 'Asparagus', credit: 'Jeremy Keith CC BY 2.0'),
  'atis': (file: 'atis', name: 'Atis', credit: 'Adityamadhav83 CC BY-SA 3.0'),
  'avocado': (file: 'avocado', name: 'Avocado', credit: 'Weyham CC BY-SA 4.0'),
  'baby corn': (file: 'baby_corn', name: 'Baby Corn', credit: 'Fumikas Sagisavas CC0'),
  'balimbing': (file: 'balimbing', name: 'Balimbing', credit: 'Wilfredo Rodríguez CC BY-SA 4.0'),
  'bamboo shoots': (file: 'bamboo_shoots', name: 'Bamboo Shoots', credit: 'Takeaway CC BY-SA 4.0'),
  'banana': (file: 'banana', name: 'Banana', credit: 'PattayaPatrol CC BY-SA 4.0'),
  'banana blossom': (file: 'banana_blossom', name: 'Banana Blossom', credit: 'PattayaPatrol CC BY-SA 4.0'),
  'basil': (file: 'basil', name: 'Basil', credit: 'AS Photography CC BY 4.0'),
  'bell pepper': (file: 'bell_pepper', name: 'Bell Pepper', credit: 'Kham Tran CC BY-SA 3.0'),
  'bignay': (file: 'bignay', name: 'Bignay', credit: 'LonNyoe CC BY-SA 4.0'),
  'bitter gourd': (file: 'bitter_gourd', name: 'Bitter Gourd', credit: 'Bhaskaranaidu public domain'),
  'bitter gourd leaves': (file: 'bitter_gourd_leaves', name: 'Bitter Gourd Leaves', credit: 'Forest & Kim Starr CC BY 3.0'),
  'black bean': (file: 'black_bean', name: 'Black Bean', credit: 'Wilfredo Rodríguez CC BY-SA 3.0'),
  'bottle gourd': (file: 'bottle_gourd', name: 'Bottle Gourd', credit: 'TBhagat CC BY-SA 4.0'),
  'breadfruit': (file: 'breadfruit', name: 'Breadfruit', credit: 'Chris Olszewski CC BY-SA 4.0'),
  'breadnut': (file: 'breadnut', name: 'Breadnut', credit: 'Judgefloro CC0'),
  'calamansi': (file: 'calamansi', name: 'Calamansi', credit: 'Obsidian Soul CC0'),
  'camachile': (file: 'camachile', name: 'Camachile', credit: 'Krzysztof Ziarnek, Kenraiz CC BY-SA 4.0'),
  'canistel': (file: 'canistel', name: 'Canistel', credit: 'Augustus Binu CC BY-SA 3.0'),
  'cashew': (file: 'cashew', name: 'Cashew', credit: 'Abhishek Jacob CC BY-SA 3.0'),
  'cassava tops': (file: 'cassava_tops', name: 'Cassava Tops', credit: 'Attahokah CC0'),
  'chayote tops': (file: 'chayote_tops', name: 'Chayote Tops', credit: 'Bijaya2043 CC BY-SA 4.0'),
  'chico': (file: 'chico', name: 'Chico', credit: 'Sm faysal CC BY-SA 4.0'),
  'chili pepper leaves': (file: 'chili_pepper_leaves', name: 'Chili Pepper Leaves', credit: 'Billjones94 CC BY-SA 4.0'),
  'chinese cabbage': (file: 'chinese_cabbage', name: 'Chinese Cabbage', credit: 'SarKaLay CC BY-SA 4.0'),
  'chinese malunggay': (file: 'chinese_malunggay', name: 'Chinese Malunggay', credit: 'Undeka 11 CC BY-SA 4.0'),
  'coconut pith': (file: 'coconut_pith', name: 'Coconut Pith', credit: 'mhoenig CC BY-SA 3.0'),
  'corn': (file: 'corn', name: 'Corn', credit: 'Willis Lam CC BY-SA 2.0'),
  'cowpea': (file: 'cowpea', name: 'Cowpea', credit: 'HeraldDesa CC BY-SA 3.0'),
  'cucumber': (file: 'cucumber', name: 'Cucumber', credit: 'Jason Zhang CC BY-SA 3.0'),
  'dragon fruit': (file: 'dragon_fruit', name: 'Dragon Fruit', credit: 'Wilfredo Rodríguez CC0'),
  'duhat': (file: 'duhat', name: 'Duhat', credit: 'Rajesh Dangi CC BY 2.5'),
  'edible fern': (file: 'edible_fern', name: 'Edible Fern', credit: 'Medhi jyoti CC BY-SA 4.0'),
  'eggplant': (file: 'eggplant', name: 'Eggplant', credit: 'Judgefloro CC0'),
  'garlic': (file: 'garlic', name: 'Garlic', credit: 'PattayaPatrol CC BY-SA 4.0'),
  'ginger': (file: 'ginger', name: 'Ginger', credit: 'Bambi Cia CC BY-SA 4.0'),
  'grapes': (file: 'grapes', name: 'Grapes', credit: 'Vyacheslav Argenberg CC BY 4.0'),
  'greater yam': (file: 'greater_yam', name: 'Greater Yam', credit: 'エルキエロ CC BY-SA 4.0'),
  'green papaya': (file: 'green_papaya', name: 'Green Papaya', credit: 'Mokkie CC BY-SA 3.0'),
  'guava': (file: 'guava', name: 'Guava', credit: 'Sakurai Midori CC BY-SA 3.0'),
  'guyabano': (file: 'guyabano', name: 'Guyabano', credit: 'Judethedeus CC0'),
  'hot pepper': (file: 'hot_pepper', name: 'Hot Pepper', credit: 'PattayaPatrol CC BY-SA 4.0'),
  'jackfruit': (file: 'jackfruit', name: 'Jackfruit', credit: 'Soumendra Kumar Sahoo CC BY-SA 4.0'),
  'jute mallow': (file: 'jute_mallow', name: 'Jute Mallow', credit: 'Rhodadara CC BY-SA 4.0'),
  'kamias': (file: 'kamias', name: 'Kamias', credit: 'Fpalli CC BY-SA 3.0'),
  'kangkong': (file: 'kangkong', name: 'Kangkong', credit: 'Wee Hong CC BY-SA 4.0'),
  'karamay': (file: 'karamay', name: 'Karamay', credit: 'PJeganathan CC BY-SA 4.0'),
  'kidney bean': (file: 'kidney_bean', name: 'Kidney Bean', credit: 'Fumikas Sagisavas CC0'),
  'lanzones': (file: 'lanzones', name: 'Lanzones', credit: 'Obsidian Soul CC BY-SA 3.0'),
  'lemon': (file: 'lemon', name: 'Lemon', credit: 'Elena Chochkova CC BY-SA 4.0'),
  'lemongrass': (file: 'lemongrass', name: 'Lemongrass', credit: 'Prathvi Acharya CC BY-SA 4.0'),
  'lesser yam': (file: 'lesser_yam', name: 'Lesser Yam', credit: 'Yercaud-elango CC BY-SA 4.0'),
  'lettuce': (file: 'lettuce', name: 'Lettuce', credit: 'Dwight Sipler CC BY 2.0'),
  'lima bean': (file: 'lima_bean', name: 'Lima Bean', credit: 'Roger Culos CC BY-SA 3.0'),
  'lime': (file: 'lime', name: 'Lime', credit: 'Wtstoffs public domain'),
  'mabolo': (file: 'mabolo', name: 'Mabolo', credit: 'Shahidul Hasan Roman CC BY-SA 4.0'),
  'makopa': (file: 'makopa', name: 'Makopa', credit: 'Salil Kumar Mukherjee CC BY-SA 4.0'),
  'mandarin': (file: 'mandarin', name: 'Mandarin', credit: 'PattayaPatrol CC BY-SA 4.0'),
  'mango': (file: 'mango', name: 'Mango', credit: 'Shagil Muzhappilangad CC BY-SA 4.0'),
  'mature coconut': (file: 'mature_coconut', name: 'Mature Coconut', credit: 'Airypedia CC BY-SA 4.0'),
  'melon': (file: 'melon', name: 'Melon', credit: 'Scott Bauer, USDA public domain'),
  'miracle fruit': (file: 'miracle_fruit', name: 'Miracle Fruit', credit: 'Hamale Lyman public domain'),
  'moringa leaves': (file: 'moringa_leaves', name: 'Moringa Leaves', credit: 'Brazal.dang CC BY-SA 4.0'),
  'moringa pods': (file: 'moringa_pods', name: 'Moringa Pods', credit: 'Erector CC BY-SA 4.0'),
  'mulberry': (file: 'mulberry', name: 'Mulberry', credit: 'Fumikas Sagisavas CC0'),
  'mung bean': (file: 'mung_bean', name: 'Mung Bean', credit: 'uploader of File:MungBeans.jpg CC BY-SA 3.0'),
  'okra': (file: 'okra', name: 'Okra', credit: 'Geo Lightspeed7 CC BY-SA 4.0'),
  'onion': (file: 'onion', name: 'Onion', credit: 'Gaurav Dhwaj Khadka CC BY-SA 4.0'),
  'orange': (file: 'orange', name: 'Orange', credit: 'Ivar Leidus CC BY-SA 4.0'),
  'oregano': (file: 'oregano', name: 'Oregano', credit: 'Ramon FVelasquez CC0'),
  'oyster mushroom': (file: 'oyster_mushroom', name: 'Oyster Mushroom', credit: 'US Forest Service public domain'),
  'paddy straw mushroom': (file: 'paddy_straw_mushroom', name: 'Paddy Straw Mushroom', credit: 'Fumikas Sagisavas CC0'),
  'pandan leaves': (file: 'pandan_leaves', name: 'Pandan Leaves', credit: 'Mokkie CC BY-SA 3.0'),
  'papaya': (file: 'papaya', name: 'Papaya', credit: 'Aerous CC BY-SA 4.0'),
  'peanut': (file: 'peanut', name: 'Peanut', credit: 'Billjones94 CC BY-SA 4.0'),
  'pechay': (file: 'pechay', name: 'Pechay', credit: 'Forest & Kim Starr CC BY 3.0'),
  'pigeon pea': (file: 'pigeon_pea', name: 'Pigeon Pea', credit: 'Btcpg CC BY-SA 4.0'),
  'pili nut': (file: 'pili_nut', name: 'Pili Nut', credit: 'Lance Catedral CC BY-SA 2.0'),
  'pineapple': (file: 'pineapple', name: 'Pineapple', credit: 'PAULIX04 CC BY-SA 4.0'),
  'pomegranate': (file: 'pomegranate', name: 'Pomegranate', credit: 'Ivar Leidus CC BY-SA 4.0'),
  'pomelo': (file: 'pomelo', name: 'Pomelo', credit: 'PAULIX04 CC BY-SA 4.0'),
  'radish': (file: 'radish', name: 'Radish', credit: 'Daderot CC0'),
  'rambutan': (file: 'rambutan', name: 'Rambutan', credit: 'Shagil Muzhappilangad CC BY-SA 4.0'),
  'rice': (file: 'rice', name: 'Rice', credit: 'Lawrence Ruiz CC BY-SA 4.0'),
  'santol': (file: 'santol', name: 'Santol', credit: 'Judgefloro CC0'),
  'siling panigang': (file: 'siling_panigang', name: 'Siling Panigang', credit: 'Tahir mq CC BY-SA 3.0'),
  'sineguelas': (file: 'sineguelas', name: 'Sineguelas', credit: 'Rodrigo.Argenton CC BY-SA 4.0'),
  'snap bean': (file: 'snap_bean', name: 'Snap Bean', credit: 'Muktee1494 CC BY-SA 4.0'),
  'sorghum': (file: 'sorghum', name: 'Sorghum', credit: 'Swathi Sridharan CC BY-SA 2.0'),
  'soybean': (file: 'soybean', name: 'Soybean', credit: 'Scott Bauer, USDA public domain'),
  'spinach': (file: 'spinach', name: 'Spinach', credit: 'HaJunkiyada CC BY-SA 4.0'),
  'sponge gourd': (file: 'sponge_gourd', name: 'Sponge Gourd', credit: 'Biswarup Ganguly CC BY 3.0'),
  'spring onion': (file: 'spring_onion', name: 'Spring Onion', credit: 'adactio CC BY 2.0'),
  'squash': (file: 'squash', name: 'Squash', credit: 'OnlyJanz CC BY-SA 4.0'),
  'star apple': (file: 'star_apple', name: 'Star Apple', credit: 'Hans B. public domain'),
  'string bean': (file: 'string_bean', name: 'String Bean', credit: 'David public domain'),
  'sweet potato': (file: 'sweet_potato', name: 'Sweet Potato', credit: 'Juan Emilio Prades Bel CC BY 4.0'),
  'sweet potato tops': (file: 'sweet_potato_tops', name: 'Sweet Potato Tops', credit: 'MEvalyn CC BY-SA 4.0'),
  'tamarind': (file: 'tamarind', name: 'Tamarind', credit: 'Susan Slater CC BY-SA 4.0'),
  'tamarind flowers': (file: 'tamarind_flowers', name: 'Tamarind Flowers', credit: 'அமுதவளன் ஞானாதிக்கம் CC BY-SA 4.0'),
  'taro': (file: 'taro', name: 'Taro', credit: 'ThomasYehYeh CC BY-SA 4.0'),
  'taro leaves': (file: 'taro_leaves', name: 'Taro Leaves', credit: 'Avenue CC BY-SA 3.0'),
  'tomato': (file: 'tomato', name: 'Tomato', credit: 'Judgefloro CC0'),
  'turmeric': (file: 'turmeric', name: 'Turmeric', credit: 'Schlawensko CC BY-SA 4.0'),
  'watermelon': (file: 'watermelon', name: 'Watermelon', credit: 'Baap8969 CC0'),
  'wax gourd': (file: 'wax_gourd', name: 'Wax Gourd', credit: 'Yercaud-elango CC BY-SA 4.0'),
  'winged bean': (file: 'winged_bean', name: 'Winged Bean', credit: 'Prenn CC BY-SA 3.0'),
  'yam bean': (file: 'yam_bean', name: 'Yam Bean', credit: 'Obsidian Soul CC0'),
  'young coconut': (file: 'young_coconut', name: 'Young Coconut', credit: 'Ravi Dwivedi CC BY-SA 4.0'),
  'young jackfruit': (file: 'young_jackfruit', name: 'Young Jackfruit', credit: 'Satheesh Sankaran CC BY-SA 4.0'),
};
