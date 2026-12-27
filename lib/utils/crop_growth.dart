/// Typical time from planting to first harvest for common Philippine crops,
/// used to estimate a harvest date the farmer doesn't know yet.
///
/// These are rough field averages (varieties, season and transplanting vs.
/// direct seeding all shift them), so the farmer can always change the days.
class CropGrowth {
  /// Fewest / most days from planting to the first harvest.
  final int minDays;
  final int maxDays;

  /// How long one harvest usually lasts (many pickings for fruiting crops).
  final int harvestWindowDays;

  const CropGrowth(this.minDays, this.maxDays, this.harvestWindowDays);

  /// The middle of the range, used as the default estimate.
  int get typicalDays => ((minDays + maxDays) / 2).round();

  String get rangeLabel => minDays == maxDays ? '$minDays days' : '$minDays–$maxDays days';

  /// The growth data for a crop name (English or Filipino), or null when the
  /// crop is unknown, is picked from another plant (tops, leaves, flowers) or
  /// is a [isLongLived] one, whose harvest isn't counted from planting.
  static CropGrowth? forCrop(String cropName) {
    final n = cropName.toLowerCase();
    if (_plantParts.any((w) => _has(n, w))) return null;
    for (final entry in _table) {
      if (entry.$1.any((w) => _has(n, w))) return entry.$2;
    }
    return null;
  }

  /// Fruit trees and vines (Mango, Grapes): planted once, then harvested for
  /// many years, so days from planting say nothing about the next harvest.
  static bool isLongLived(String cropName) {
    final n = cropName.toLowerCase();
    return forCrop(cropName) == null && _longLived.any((w) => _has(n, w));
  }

  /// [word] as a whole word of [name], plural too: "atis" isn't in "kamatis".
  static bool _has(String name, String word) =>
      RegExp('(^|[^a-z])${RegExp.escape(word)}(e?s)?([^a-z]|\$)').hasMatch(name);

  static const List<String> _plantParts = [
    'top', 'leaves', 'flower', 'blossom', 'runner', 'pod', 'shoot', 'pith', //
    'talbos', 'dahon', 'bulaklak', 'puso', 'labong', 'ubod', 'green papaya', 'papayang hilaw',
  ];

  static const List<String> _longLived = [
    'mango', 'mangga', 'calamansi', 'kalamansi', 'guava', 'bayabas', 'guapple', 'star apple', 'kaimito', //
    'caimito', 'santol', 'tamarind', 'sampalok', 'jackfruit', 'langka', 'langkang', 'avocado', 'abokado',
    'chico', 'tsiko', 'guyabano', 'pomelo', 'suha', 'atis', 'duhat', 'dragon fruit', 'pitaya', 'rambutan',
    'breadfruit', 'rimas', 'breadnut', 'kamansi', 'canistel', 'tiesa', 'chesa', 'camachile', 'kamatsile',
    'mandarin', 'dalanghita', 'sineguelas', 'siniguelas', 'lemon', 'limon', 'makopa', 'lime', 'dayap',
    'mabolo', 'bignay', 'aratiles', 'aratelis', 'manzanita', 'balimbing', 'star fruit', 'lanzones', 'lansones',
    'grape', 'ubas', 'karamay', 'pomegranate', 'granada', 'miracle fruit', 'mulberry', 'mulberries', 'amoras',
    'orange', 'kahel', 'lipote', 'coconut', 'buko', 'niyog', 'cashew', 'kasoy', 'pili', 'kamias', 'annatto',
    'achuete', 'atsuete', 'alukon', 'himbabao',
  ];

  // Rough ranges for the Region III crop types of the server, checked where
  // possible against Philippine guides (DA, BPI, ATI). Order matters: more
  // specific names first ("sweet corn" before "corn", "kamoteng kahoy" before
  // "kamote").
  static const List<(List<String>, CropGrowth)> _table = [
    (['rice', 'palay', 'bigas'], CropGrowth(105, 120, 7)),
    (['sweet corn'], CropGrowth(65, 80, 7)),
    (['baby corn'], CropGrowth(50, 60, 10)),
    (['corn', 'mais'], CropGrowth(95, 110, 7)),
    (['sorghum'], CropGrowth(95, 110, 7)),
    (['cassava', 'kamoteng kahoy'], CropGrowth(240, 300, 30)),
    (['sweet potato', 'kamote', 'camote'], CropGrowth(100, 120, 14)),
    (['potato', 'patatas'], CropGrowth(90, 110, 14)),
    (['taro', 'gabi'], CropGrowth(180, 270, 30)),
    (['lesser yam', 'tugi', 'tugue'], CropGrowth(210, 270, 30)),
    (['yam bean', 'singkamas', 'jicama'], CropGrowth(120, 150, 14)),
    (['greater yam', 'ubi', 'ube'], CropGrowth(180, 240, 30)),
    (['arrowroot', 'uraro'], CropGrowth(300, 330, 30)),
    (['turmeric', 'luyang dilaw'], CropGrowth(210, 300, 30)),
    (['ginger', 'luya'], CropGrowth(240, 300, 30)),
    (['tomato', 'kamatis'], CropGrowth(60, 75, 30)),
    (['eggplant', 'talong'], CropGrowth(60, 75, 60)),
    (['ampalaya', 'bitter gourd', 'bitter melon'], CropGrowth(55, 65, 45)),
    (['sponge gourd', 'patola'], CropGrowth(60, 75, 30)),
    (['bottle gourd', 'upo'], CropGrowth(75, 100, 30)),
    (['wax gourd', 'kundol'], CropGrowth(90, 110, 14)),
    (['okra'], CropGrowth(45, 55, 45)),
    (['mung', 'mungbean', 'monggo', 'munggo'], CropGrowth(60, 70, 10)),
    (['soybean', 'soya', 'utaw'], CropGrowth(85, 105, 7)),
    (['cowpea', 'paayap'], CropGrowth(60, 75, 21)),
    (['winged bean', 'sigarilyas'], CropGrowth(70, 90, 45)),
    (['lima bean', 'patani'], CropGrowth(90, 110, 21)),
    (['kidney bean', 'black bean'], CropGrowth(85, 100, 10)),
    (['pigeon pea', 'kadios', 'kadyos'], CropGrowth(120, 180, 30)),
    (['sitaw', 'sitao', 'bean', 'yardlong', 'bataw', 'habichuelas'], CropGrowth(50, 60, 30)),
    (['chinese cabbage', 'wombok', 'pechay baguio'], CropGrowth(55, 65, 14)),
    (['pechay', 'bok choy', 'petsay'], CropGrowth(30, 40, 7)),
    (['mustard', 'mustasa'], CropGrowth(28, 40, 7)),
    (['lettuce', 'litsugas'], CropGrowth(40, 50, 7)),
    (['kangkong', 'water spinach'], CropGrowth(25, 35, 30)),
    (['spinach'], CropGrowth(35, 45, 7)),
    (['amaranth', 'kulitis'], CropGrowth(25, 35, 14)),
    (['alugbati'], CropGrowth(30, 45, 45)),
    (['jute mallow', 'saluyot'], CropGrowth(30, 45, 30)),
    (['cabbage', 'repolyo'], CropGrowth(70, 90, 14)),
    (['spring onion', 'sibuyas dahon'], CropGrowth(45, 60, 14)),
    (['onion', 'sibuyas', 'shallot'], CropGrowth(90, 110, 14)),
    (['garlic', 'bawang'], CropGrowth(110, 130, 14)),
    (['carrot', 'karot'], CropGrowth(70, 90, 14)),
    (['radish', 'labanos'], CropGrowth(30, 45, 7)),
    (['celery', 'kinchay', 'kintsay'], CropGrowth(60, 90, 14)),
    (['basil', 'balanoy'], CropGrowth(45, 60, 45)),
    (['lemongrass', 'tanglad'], CropGrowth(90, 120, 30)),
    (['squash', 'kalabasa'], CropGrowth(80, 100, 30)),
    (['watermelon', 'pakwan'], CropGrowth(70, 85, 14)),
    (['melon', 'honeydew', 'muskmelon', 'cantaloupe'], CropGrowth(65, 85, 14)),
    (['cucumber', 'pipino'], CropGrowth(45, 55, 30)),
    (['peanut', 'mani'], CropGrowth(100, 120, 10)),
    (['chili', 'chilli', 'pepper', 'sili', 'siling'], CropGrowth(70, 90, 60)),
    (['papaya'], CropGrowth(270, 330, 60)),
    (['banana', 'saging', 'saba', 'lakatan', 'latundan', 'bungulan', 'cavendish'], CropGrowth(270, 330, 30)),
    (['pineapple', 'pinya'], CropGrowth(450, 540, 30)),
  ];
}

// --- Date rules for crop-calendar pickers ------------------------------------
// Dates are compared as whole days (the time part is ignored).

/// [date] without its time part.
DateTime dayOf(DateTime date) => DateTime(date.year, date.month, date.day);

/// The server's "today". The backend runs on UTC, so between midnight and
/// 8 AM in the Philippines its date is still yesterday.
DateTime serverToday([DateTime? now]) => dayOf((now ?? DateTime.now()).toUtc());

/// Keeps [date] inside [first]..[last]. showDatePicker asserts that its
/// initialDate is inside that range, so always pass it through this first.
DateTime clampDay(DateTime date, DateTime first, DateTime last) {
  final day = dayOf(date);
  if (day.isBefore(dayOf(first))) return dayOf(first);
  if (day.isAfter(dayOf(last))) return dayOf(last);
  return day;
}

/// The first believable harvest day of [cropName] planted on [planting]; an
/// earlier date is a mistake, like harvesting on the planting day.
/// - fruit trees and vines: half a year at the very least;
/// - crops with a known growing time: half of their fewest days, so an early
///   harvest or transplanted seedlings still pass;
/// - other crops: the day after planting.
DateTime earliestHarvestDay(String cropName, DateTime planting) {
  final growth = CropGrowth.forCrop(cropName);
  final days = CropGrowth.isLongLived(cropName) ? 180 : (growth == null ? 1 : (growth.minDays / 2).ceil());
  return DateTime(planting.year, planting.month, planting.day + days);
}

/// The earliest day a crop-calendar date (land preparation, planting,
/// harvest) may be set to:
/// - a new date can't be in the past;
/// - a date already [saved] in the past (e.g. a crop that is already planted)
///   stays allowed, so the farmer can keep it, but it can't move further back;
/// - it can't come before any of the [earlierSteps] (e.g. harvest before
///   planting).
DateTime earliestCalendarDay({
  required DateTime today,
  DateTime? saved,
  Iterable<DateTime?> earlierSteps = const [],
}) {
  var first = dayOf(today);
  if (saved != null && dayOf(saved).isBefore(first)) first = dayOf(saved);
  for (final step in earlierSteps) {
    if (step != null && dayOf(step).isAfter(first)) first = dayOf(step);
  }
  return first;
}
