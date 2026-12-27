import 'package:flutter/widgets.dart';
import 'app_localizations.dart';

// Filipino names of the crop types ("Eggplant" -> "Talong"), keyed by the
// server's English name in lower case. The local names come from the
// server's own Region III crop list.
//
// Only what is SHOWN changes: the app always sends the server its own
// English crop type, and a title the farmer typed stays as typed.
//
// Kapampangan shows the Filipino names too, until a native speaker gives
// the Kapampangan ones.

extension CropNameTranslation on BuildContext {
  /// A crop name in the app's current language: "Talong" for "Eggplant".
  /// Also "🍆 Eggplant", "Eggplant (Long purple)" and "Eggplant – Long
  /// purple". Any other text comes back unchanged.
  String cropName(String? name) => cropNameIn(name ?? '', AppLocalizations.of(this)?.locale.languageCode ?? 'en');
}

// An emoji or mark before the name, the name, then "(...)" or " – ..." .
final RegExp _parts = RegExp(r'^([^\p{L}]*)(.+?)(\s+\(.*\)|\s+[–—-]\s+.*)?$', unicode: true);

/// [text] with its crop name in [languageCode] (see [CropNameTranslation]).
String cropNameIn(String text, String languageCode) {
  if (languageCode == 'en') return text;
  final match = _parts.firstMatch(text.trim());
  if (match == null) return text;
  final local = _localNames[match.group(2)!.trim().toLowerCase()];
  if (local == null) return text;
  return '${match.group(1) ?? ''}${local.name}${match.group(3) ?? ''}';
}

/// Every local name of a crop type, in lower case, for search boxes:
/// "Eggplant" -> ["talong"]. Empty when there is none.
List<String> cropLocalNames(String? cropType) =>
    _localNames[(cropType ?? '').trim().toLowerCase()]?.search ?? const <String>[];

const Map<String, ({String name, List<String> search})> _localNames = {
  'mango': (name: 'Mangga', search: ['mangga', 'carabao', 'piko']),
  'calamansi': (name: 'Kalamansi', search: ['kalamansi']),
  'guava': (name: 'Bayabas', search: ['bayabas', 'guapple']),
  'watermelon': (name: 'Pakwan', search: ['pakwan']),
  'eggplant': (name: 'Talong', search: ['talong']),
  'tomato': (name: 'Kamatis', search: ['kamatis', 'cherry tomato']),
  'hot pepper': (name: 'Siling Labuyo', search: ['siling labuyo']),
  'siling panigang': (name: 'Siling Panigang', search: ['siling haba', 'finger pepper']),
  'squash': (name: 'Kalabasa', search: ['kalabasa']),
  'string bean': (name: 'Sitaw', search: ['sitaw', 'sitao']),
  'bitter gourd': (name: 'Ampalaya', search: ['ampalaya']),
  'sponge gourd': (name: 'Patola', search: ['patola']),
  'bottle gourd': (name: 'Upo', search: ['upo']),
  'onion': (name: 'Sibuyas', search: ['sibuyas', 'sibuyas tagalog', 'shallot']),
  'pechay': (name: 'Pechay', search: ['native pechay', 'bok choy']),
  'peanut': (name: 'Mani', search: ['mani']),
  'mung bean': (name: 'Monggo', search: ['monggo']),
  'sweet potato': (name: 'Kamote', search: ['kamote']),
  'cassava': (name: 'Kamoteng Kahoy', search: ['kamoteng kahoy']),
  'yam bean': (name: 'Singkamas', search: ['singkamas']),
  'rice': (name: 'Palay', search: ['palay']),
  'corn': (name: 'Mais', search: ['mais']),
  'ginger': (name: 'Luya', search: ['luya']),
  'oyster mushroom': (name: 'Kabuteng Pamaypay', search: ['kabuteng pamaypay']),
  'paddy straw mushroom': (name: 'Kabuteng Saging', search: ['kabuteng saging']),
  'banana': (name: 'Saging', search: ['saging', 'saba', 'lakatan', 'latundan', 'bungulan', 'cavendish']),
  'pineapple': (name: 'Pinya', search: ['pinya']),
  'melon': (name: 'Melon', search: ['honeydew', 'muskmelon', 'cantaloupe']),
  'star apple': (name: 'Kaimito', search: ['kaimito', 'caimito']),
  'tamarind': (name: 'Sampalok', search: ['sampalok']),
  'jackfruit': (name: 'Langka', search: ['langka']),
  'avocado': (name: 'Abokado', search: ['abokado']),
  'chico': (name: 'Tsiko', search: ['tsiko']),
  'pomelo': (name: 'Suha', search: ['suha']),
  'dragon fruit': (name: 'Dragon Fruit', search: ['pitaya']),
  'breadfruit': (name: 'Rimas', search: ['rimas']),
  'canistel': (name: 'Tiesa', search: ['tiesa', 'chesa']),
  'camachile': (name: 'Kamatsile', search: ['kamatsile', 'camatchili']),
  'mandarin': (name: 'Dalanghita', search: ['dalanghita']),
  'sineguelas': (name: 'Siniguelas', search: ['siniguelas']),
  'lemon': (name: 'Limon', search: ['limon']),
  'lime': (name: 'Dayap', search: ['dayap']),
  'aratiles': (name: 'Aratiles', search: ['aratelis', 'manzanita']),
  'balimbing': (name: 'Balimbing', search: ['star fruit']),
  'lanzones': (name: 'Lansones', search: ['lansones']),
  'grapes': (name: 'Ubas', search: ['ubas']),
  'pomegranate': (name: 'Granada', search: ['granada']),
  'mulberry': (name: 'Amoras', search: ['amoras']),
  'orange': (name: 'Kahel', search: ['kahel']),
  'young coconut': (name: 'Buko', search: ['buko']),
  'mature coconut': (name: 'Niyog', search: ['niyog']),
  'cashew': (name: 'Kasoy', search: ['kasoy']),
  'pili nut': (name: 'Pili', search: ['pili']),
  'taro': (name: 'Gabi', search: ['gabi']),
  'taro leaves': (name: 'Dahon ng Gabi', search: ['dahon ng gabi']),
  'taro runners': (name: 'Gabi Runner', search: ['gabi runner']),
  'garlic': (name: 'Bawang', search: ['bawang']),
  'radish': (name: 'Labanos', search: ['labanos']),
  'greater yam': (name: 'Ubi', search: ['ubi']),
  'lesser yam': (name: 'Tugi', search: ['tugi', 'tugue']),
  'arrowroot': (name: 'Uraro', search: ['uraro']),
  'banana blossom': (name: 'Puso ng Saging', search: ['puso ng saging']),
  'cucumber': (name: 'Pipino', search: ['pipino']),
  'sweet potato tops': (name: 'Talbos ng Kamote', search: ['talbos ng kamote', 'camote tops']),
  'squash tops': (name: 'Talbos ng Kalabasa', search: ['talbos ng kalabasa']),
  'bitter gourd leaves': (name: 'Dahon ng Ampalaya', search: ['dahon ng ampalaya']),
  'chili pepper leaves': (name: 'Dahon ng Sili', search: ['dahon ng sili']),
  'chayote tops': (name: 'Talbos ng Sayote', search: ['talbos ng sayote']),
  'cowpea tops': (name: 'Talbos ng Paayap', search: ['talbos ng paayap']),
  'cassava tops': (name: 'Talbos ng Kamoteng Kahoy', search: ['talbos ng kamoteng kahoy']),
  'jute mallow': (name: 'Saluyot', search: ['saluyot']),
  'mustard greens': (name: 'Mustasa', search: ['mustasa']),
  'amaranth': (name: 'Kulitis', search: ['kulitis']),
  'chinese cabbage': (name: 'Pechay Baguio', search: ['wombok', 'pechay baguio']),
  'edible fern': (name: 'Pako', search: ['pako']),
  'moringa leaves': (name: 'Dahon ng Malunggay', search: ['dahon ng malunggay', 'malunggay']),
  'moringa pods': (name: 'Bunga ng Malunggay', search: ['bunga ng malunggay']),
  'papait': (name: 'Papait', search: ['sasalida']),
  'alibangbang leaves': (name: 'Dahon ng Alibangbang', search: ['dahon ng alibangbang', 'alibangbang', 'kulibangbang']),
  'alukon': (name: 'Alukon', search: ['himbabao', 'alucon']),
  'katuray flowers': (name: 'Bulaklak ng Katuray', search: ['bulaklak ng katuray', 'katuray']),
  'bagbagkong flowers': (name: 'Bulaklak ng Bagbagkong', search: ['bulaklak ng bagbagkong', 'bagbagkong', 'sabidokong']),
  'tamarind flowers': (name: 'Bulaklak ng Sampalok', search: ['bulaklak ng sampalok']),
  'young jackfruit': (name: 'Langkang Hilaw', search: ['langkang hilaw']),
  'green papaya': (name: 'Papayang Hilaw', search: ['papayang hilaw']),
  'breadnut': (name: 'Kamansi', search: ['kamansi']),
  'wax gourd': (name: 'Kundol', search: ['kundol']),
  'bamboo shoots': (name: 'Labong', search: ['labong']),
  'coconut pith': (name: 'Ubod', search: ['ubod']),
  'winged bean': (name: 'Sigarilyas', search: ['sigarilyas']),
  'snap bean': (name: 'Habichuelas', search: ['habichuelas', 'baguio beans', 'kentucky beans']),
  'cowpea': (name: 'Paayap', search: ['paayap']),
  'spring onion': (name: 'Sibuyas Dahon', search: ['sibuyas dahon']),
  'chinese celery': (name: 'Kinchay', search: ['kinchay']),
  'basil': (name: 'Balanoy', search: ['balanoy']),
  'lemongrass': (name: 'Tanglad', search: ['tanglad']),
  'pandan leaves': (name: 'Dahon ng Pandan', search: ['dahon ng pandan', 'pandan']),
  'turmeric': (name: 'Luyang Dilaw', search: ['luyang dilaw']),
  'annatto': (name: 'Atsuete', search: ['achuete', 'atsuete']),
  'lima bean': (name: 'Patani', search: ['patani']),
  'pigeon pea': (name: 'Kadyos', search: ['kadyos', 'kadios']),
};
