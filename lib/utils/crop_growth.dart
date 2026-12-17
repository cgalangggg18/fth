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
  /// crop is unknown or a tree crop whose harvest isn't tied to a planting.
  static CropGrowth? forCrop(String cropName) {
    final n = cropName.toLowerCase();
    for (final entry in _table) {
      if (entry.$1.any(n.contains)) return entry.$2;
    }
    return null;
  }

  // Order matters: more specific names first ("sweet corn" before "corn",
  // "kamoteng kahoy" before "kamote").
  static const List<(List<String>, CropGrowth)> _table = [
    (['rice', 'palay', 'bigas'], CropGrowth(105, 120, 7)),
    (['sweet corn'], CropGrowth(65, 80, 7)),
    (['corn', 'mais'], CropGrowth(95, 110, 7)),
    (['cassava', 'kamoteng kahoy'], CropGrowth(240, 300, 30)),
    (['sweet potato', 'kamote'], CropGrowth(100, 120, 14)),
    (['potato', 'patatas'], CropGrowth(90, 110, 14)),
    (['tomato', 'kamatis'], CropGrowth(60, 75, 30)),
    (['eggplant', 'talong'], CropGrowth(60, 75, 60)),
    (['ampalaya', 'bitter gourd', 'bitter melon'], CropGrowth(55, 65, 45)),
    (['okra'], CropGrowth(45, 55, 45)),
    (['mung', 'monggo', 'munggo'], CropGrowth(60, 70, 10)),
    (['sitaw', 'string bean', 'yardlong', 'beans', 'bataw', 'patani'], CropGrowth(50, 60, 30)),
    (['pechay', 'bok choy', 'petsay'], CropGrowth(30, 40, 7)),
    (['lettuce', 'litsugas'], CropGrowth(40, 50, 7)),
    (['cabbage', 'repolyo'], CropGrowth(70, 90, 14)),
    (['onion', 'sibuyas'], CropGrowth(90, 110, 14)),
    (['garlic', 'bawang'], CropGrowth(110, 130, 14)),
    (['carrot', 'karot'], CropGrowth(70, 90, 14)),
    (['squash', 'kalabasa'], CropGrowth(80, 100, 30)),
    (['watermelon', 'pakwan'], CropGrowth(70, 85, 14)),
    (['cucumber', 'pipino'], CropGrowth(45, 55, 30)),
    (['peanut', 'mani'], CropGrowth(100, 120, 10)),
    (['kangkong', 'water spinach'], CropGrowth(25, 35, 30)),
    (['chili', 'pepper', 'sili'], CropGrowth(70, 90, 60)),
    (['banana', 'saging'], CropGrowth(270, 330, 30)),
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
