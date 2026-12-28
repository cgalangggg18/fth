import 'package:flutter/material.dart';
import 'package:farmm/theme/app_theme.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The crop listings a bulk buyer has saved (the heart on crop cards and the
/// crop page), kept on the phone per buyer account. The backend has no saved
/// listings endpoint, so like [SavedFarmers] this does not sync across devices.
///
/// Call [attach] with the logged-in account id when the dashboard opens and
/// [reset] on logout. Widgets listen to [instance] to update their hearts.
class SavedListings extends ChangeNotifier {
  SavedListings._();

  /// The one shared copy used by every buyer screen.
  static final SavedListings instance = SavedListings._();

  /// SharedPreferences key of one account's saved listings.
  static String storageKey(String accountId) => 'buyer_saved_listings_v1_$accountId';

  final Set<String> _ids = <String>{};
  String? _accountId;
  bool _loaded = false;
  Future<void>? _loading;

  /// Goes up on every account change / logout, so a slow load that finishes
  /// afterwards is ignored instead of showing the old account's listings.
  int _session = 0;

  /// The saved listing ids (a read-only copy).
  Set<String> get ids => Set.unmodifiable(_ids);

  /// The account whose listings are loaded, or null before [attach].
  String? get accountId => _accountId;

  /// True once the stored listings of the current account are loaded.
  bool get isLoaded => _loaded;

  bool isSaved(String? listingId) => listingId != null && _ids.contains(listingId.trim());

  /// Loads the saved listings of [accountId]. Safe to call again and again:
  /// the same account is only loaded once, and a null or empty id is ignored.
  Future<void> attach(String? accountId) {
    final id = accountId?.trim();
    if (id == null || id.isEmpty) return Future.value();
    if (id == _accountId) {
      // Already loaded, or loading right now.
      if (_loaded) return Future.value();
      final running = _loading;
      if (running != null) return running;
    }

    // A different account (or a retry after a failed read): start fresh.
    _session++;
    _accountId = id;
    _loaded = false;
    if (_ids.isNotEmpty) {
      _ids.clear();
      notifyListeners();
    }
    final load = _load(id, _session);
    _loading = load;
    return load;
  }

  Future<void> _load(String accountId, int session) async {
    List<String> stored = const [];
    try {
      final prefs = await SharedPreferences.getInstance();
      stored = prefs.getStringList(storageKey(accountId)) ?? const [];
    } catch (e) {
      debugPrint('Couldn\'t read saved listings: $e');
      if (session == _session) _loading = null; // the next attach() retries
      return;
    }
    // Logged out or switched account while reading: drop the result.
    if (session != _session) return;
    _ids
      ..clear()
      ..addAll(stored);
    _loaded = true;
    _loading = null;
    notifyListeners();
  }

  /// Saves the listing, or removes it when already saved. The change is
  /// stored right away; if storing fails it is undone, so the heart always
  /// shows what is really saved. (Without an account it stays in memory.)
  Future<void> toggle(String listingId) async {
    final id = listingId.trim();
    if (id.isEmpty) return;

    // Let a running load finish first so it can't overwrite this change.
    final running = _loading;
    if (running != null) await running;

    final session = _session;
    final account = _accountId;
    final wasSaved = _ids.contains(id);
    _flip(id, save: !wasSaved);

    if (account == null) return;
    SharedPreferences? prefs;
    var stored = false;
    try {
      prefs = await SharedPreferences.getInstance();
      stored = await prefs.setStringList(storageKey(account), _ids.toList()..sort());
    } catch (e) {
      debugPrint('Couldn\'t store saved listings: $e');
    }
    if (stored) return;

    // Undo the change, unless the buyer logged out in the meantime, and
    // forget the unsaved value SharedPreferences keeps in memory.
    if (session == _session) _flip(id, save: wasSaved);
    try {
      await prefs?.reload();
    } catch (_) {
      // Nothing more to do: the next app start reads the stored copy.
    }
  }

  void _flip(String id, {required bool save}) {
    final changed = save ? _ids.add(id) : _ids.remove(id);
    if (changed) notifyListeners();
  }

  /// Forgets the saved listings in memory (call on logout), so the next
  /// account never sees them. The stored copy stays under this account's
  /// own id, so the same buyer gets their listings back after logging in.
  void reset() {
    _session++;
    _accountId = null;
    _loaded = false;
    _loading = null;
    _ids.clear();
    notifyListeners();
  }
}

/// Heart button that saves or un-saves a crop listing.
class SaveListingButton extends StatelessWidget {
  final String? listingId;
  final String? title;

  /// White heart on a dark circle, for use on top of a photo.
  final bool onPhoto;

  const SaveListingButton({super.key, required this.listingId, this.title, this.onPhoto = false});

  static const Color _orange = Color(0xFFF57C00);

  Future<void> _toggle(BuildContext context, String id) async {
    final saved = SavedListings.instance;
    final messenger = ScaffoldMessenger.maybeOf(context);
    final willSave = !saved.isSaved(id);
    await saved.toggle(id);
    final ok = saved.isSaved(id) == willSave;
    final name = title?.trim();
    final String text;
    if (!ok) {
      text = 'Couldn\'t update your saved crops. Please try again.';
    } else if (willSave) {
      text = (name == null || name.isEmpty) ? 'Crop saved' : 'Saved $name';
    } else {
      text = 'Removed from saved crops';
    }
    messenger
      ?..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text), duration: const Duration(seconds: 2)));
  }

  @override
  Widget build(BuildContext context) {
    final id = listingId;
    if (id == null || id.isEmpty) return const SizedBox.shrink();
    return ListenableBuilder(
      listenable: SavedListings.instance,
      builder: (context, _) {
        final saved = SavedListings.instance.isSaved(id);
        final icon = Icon(
          saved ? Icons.favorite : Icons.favorite_border,
          color: saved ? _orange : (onPhoto ? Colors.white : Colors.grey[600]),
          size: onPhoto ? 20 : 24,
        );
        if (!onPhoto) {
          return IconButton(
            tooltip: saved ? 'Remove from saved crops' : 'Save crop',
            onPressed: () => _toggle(context, id),
            icon: icon,
          );
        }
        return Material(
          color: AppColors.textFaint,
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: () => _toggle(context, id),
            child: Tooltip(
              message: saved ? 'Remove from saved crops' : 'Save crop',
              child: Padding(padding: const EdgeInsets.all(6), child: icon),
            ),
          ),
        );
      },
    );
  }
}
