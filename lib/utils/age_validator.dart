/// Shared 18+ birthdate rules for Farmer, Bulk Buyer and Logistics sign-up.
///
/// Everything is computed from [DateTime.now()] at the moment of use, so the
/// cutoff moves forward automatically every day (and every new year) without
/// any hardcoded year.
class AgeValidator {
  AgeValidator._();

  static const int minimumAge = 18;

  /// No one older than this signs up: the oldest birth year offered.
  static const int maximumAge = 100;

  /// Earliest date offered in birthdate pickers: January 1st, [maximumAge]
  /// years ago (moves forward every new year).
  static DateTime get earliestBirthDate => DateTime(DateTime.now().year - maximumAge, 1, 1);

  static DateTime _dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

  /// Full years between [birthDate] and [now], checked down to month and day.
  static int ageOn(DateTime birthDate, [DateTime? now]) {
    final today = _dateOnly(now ?? DateTime.now());
    final birth = _dateOnly(birthDate);
    var age = today.year - birth.year;
    final hadBirthdayThisYear = today.month > birth.month ||
        (today.month == birth.month && today.day >= birth.day);
    if (!hadBirthdayThisYear) age--;
    return age;
  }

  static bool isAdult(DateTime birthDate, [DateTime? now]) =>
      ageOn(birthDate, now) >= minimumAge;

  /// Latest birthdate that is still 18+ today: `DateTime(now.year - 18,
  /// now.month, now.day)`, clamped to the last day of the month so that a
  /// Feb 29 "today" never rolls over into March.
  static DateTime latestAllowedBirthDate([DateTime? now]) {
    final today = _dateOnly(now ?? DateTime.now());
    final year = today.year - minimumAge;
    final lastDayOfMonth = DateTime(year, today.month + 1, 0).day;
    final day = today.day > lastDayOfMonth ? lastDayOfMonth : today.day;
    return DateTime(year, today.month, day);
  }

  /// Initial date for a birthdate picker: the current value if it is valid,
  /// otherwise the latest allowed date.
  static DateTime pickerInitialDate(String? currentValue) {
    final latest = latestAllowedBirthDate();
    final parsed = parse(currentValue);
    if (parsed == null || parsed.isAfter(latest) || parsed.isBefore(earliestBirthDate)) {
      return latest;
    }
    return parsed;
  }

  /// Parses `YYYY-MM-DD` (the format all sign-up screens store).
  static DateTime? parse(String? value) {
    if (value == null) return null;
    final trimmed = value.trim();
    if (!RegExp(r'^\d{4}-\d{2}-\d{2}$').hasMatch(trimmed)) return null;
    final parsed = DateTime.tryParse(trimmed);
    if (parsed == null) return null;
    // Reject impossible dates such as 2001-02-30 that DateTime would roll over.
    final parts = trimmed.split('-').map(int.parse).toList();
    if (parsed.year != parts[0] || parsed.month != parts[1] || parsed.day != parts[2]) {
      return null;
    }
    return parsed;
  }

  static String format(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  /// Form validator. Returns an error message or null when valid.
  static String? validate(String? value, {String requiredMessage = 'Required'}) {
    if (value == null || value.trim().isEmpty) return requiredMessage;
    final birth = parse(value);
    if (birth == null) return 'Enter a valid date (YYYY-MM-DD).';
    if (birth.isAfter(DateTime.now())) return 'Birthdate cannot be in the future.';
    if (birth.isBefore(earliestBirthDate)) return 'Please enter a valid birthdate.';
    if (!isAdult(birth)) return 'You must be at least $minimumAge years old to register.';
    return null;
  }
}
