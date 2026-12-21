import 'package:farmm/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show DateFormat;
import '../localization/app_phrases.dart';
import '../services/crop_service.dart';
import '../services/farmer_insights_service.dart';

/// Picks a crop type from the server's list (128 in Region III): a search
/// box and one group per Produce Category ("Fruit", "Vegetable", …, as Staff
/// name them). A crop type this Farmer proposed and Staff have not decided
/// shows "Waiting for Staff" and can't be picked for a Listing.
///
/// Returns the chosen name, or [otherValue] for "Other (type your crop)".
Future<String?> showCropTypePicker(
  BuildContext context, {
  required List<String> types,
  required String otherValue,
  required Color accent,
  VoidCallback? onProposed,
}) {
  return showModalBottomSheet<String>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(18))),
    builder: (_) => _CropTypePicker(types: types, otherValue: otherValue, accent: accent, onProposed: onProposed),
  );
}

class _CropTypePicker extends StatefulWidget {
  final List<String> types;
  final String otherValue;
  final Color accent;

  /// Set to offer "Propose a new crop type" (capstone ticket 43); called
  /// once a proposal was sent, so the list can be loaded again.
  final VoidCallback? onProposed;

  const _CropTypePicker({required this.types, required this.otherValue, required this.accent, this.onProposed});

  @override
  State<_CropTypePicker> createState() => _CropTypePickerState();
}

class _CropTypePickerState extends State<_CropTypePicker> {
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  /// Category name -> crop types, groups and names sorted; "Other" last.
  Map<String, List<String>> _groups(String query) {
    final q = query.trim().toLowerCase();
    final groups = <String, List<String>>{};
    for (final name in widget.types) {
      if (q.isNotEmpty && !name.toLowerCase().contains(q)) continue;
      final info = CropService.cropTypeInfo[name.toLowerCase()];
      final group = info?.categoryName ?? 'Other crops';
      groups.putIfAbsent(group, () => []).add(name);
    }
    final keys = groups.keys.toList()
      ..sort((a, b) {
        if (a == 'Other crops') return 1;
        if (b == 'Other crops') return -1;
        return a.compareTo(b);
      });
    return {for (final k in keys) k: (groups[k]!..sort())};
  }

  @override
  Widget build(BuildContext context) {
    final groups = _groups(_search.text);
    final height = MediaQuery.sizeOf(context).height * 0.85;
    return SizedBox(
      height: height,
      child: Padding(
        padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
        child: Column(
          children: [
            const SizedBox(height: 10),
            Container(width: 40, height: 4, decoration: BoxDecoration(color: Colors.grey.shade300, borderRadius: BorderRadius.circular(2))),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
              child: Row(
                children: [
                  Expanded(
                    child: TrText('Choose a crop type', style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold, color: widget.accent)),
                  ),
                  IconButton(
                    tooltip: MaterialLocalizations.of(context).closeButtonTooltip,
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: TextField(
                controller: _search,
                autofocus: false,
                onChanged: (_) => setState(() {}),
                decoration: InputDecoration(
                  hintText: context.tr('Search crops, e.g. tomato'),
                  prefixIcon: const Icon(Icons.search),
                  border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
                  focusedBorder: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(12),
                    borderSide: BorderSide(color: widget.accent, width: 1.6),
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: ListView(
                children: [
                  for (final entry in groups.entries) ...[
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                      child: TrText(
                        entry.key,
                        style: TextStyle(fontWeight: FontWeight.bold, color: AppColors.textMuted, letterSpacing: 0.3),
                      ),
                    ),
                    for (final name in entry.value) _tile(name),
                  ],
                  if (groups.isEmpty)
                    Padding(
                      padding: const EdgeInsets.all(24),
                      child: TrText('No crop type matches. Choose "Other" and type your crop.', textAlign: TextAlign.center),
                    ),
                  const Divider(),
                  if (widget.onProposed != null)
                    ListTile(
                      leading: Icon(Icons.add_circle_outline, color: widget.accent),
                      title: TrText('Propose a new crop type', style: TextStyle(fontWeight: FontWeight.w600, color: widget.accent)),
                      subtitle: const TrText('AniHatid Staff check it first. You can list it once they approve it.'),
                      onTap: _propose,
                    ),
                  ListTile(
                    leading: Icon(Icons.edit_outlined, color: widget.accent),
                    title: TrText('Other (type your crop)', style: TextStyle(fontWeight: FontWeight.w600, color: widget.accent)),
                    onTap: () => Navigator.pop(context, widget.otherValue),
                  ),
                  const SizedBox(height: 16),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  /// The Produce Categories of the crop types already loaded (key -> name).
  Map<String, String> get _categories {
    final out = <String, String>{};
    for (final info in CropService.cropTypeInfo.values) {
      final key = info.category;
      if (key != null) out[key] = info.categoryName ?? key;
    }
    return out;
  }

  Future<void> _propose() async {
    final categories = _categories;
    if (categories.isEmpty) return;
    final name = TextEditingController(text: _search.text.trim());
    String category = categories.keys.first;
    final sent = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: const TrText('Propose a new crop type'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: name,
                maxLength: 60,
                decoration: InputDecoration(labelText: context.tr('Crop name'), border: const OutlineInputBorder()),
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                initialValue: category,
                decoration: InputDecoration(labelText: context.tr('Category'), border: const OutlineInputBorder()),
                items: [
                  for (final e in categories.entries) DropdownMenuItem(value: e.key, child: TrText(e.value)),
                ],
                onChanged: (v) => setLocal(() => category = v ?? category),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const TrText('Cancel')),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: widget.accent),
              onPressed: () {
                if (name.text.trim().isNotEmpty) Navigator.pop(ctx, true);
              },
              child: const TrText('Send to Staff'),
            ),
          ],
        ),
      ),
    );
    if (sent != true || !mounted) return;
    final result = await FarmerInsightsService.propose(name.text, category);
    if (!mounted) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (result.proposal != null) {
      widget.onProposed?.call();
      Navigator.pop(context);
      messenger?.showSnackBar(SnackBar(
        content: Text(context.trf('{crop} was sent to Staff. You can list it once they approve it.', {'crop': name.text.trim()})),
      ));
      return;
    }
    final existing = result.existingName;
    if (existing != null && widget.types.any((t) => t.toLowerCase() == existing.toLowerCase())) {
      Navigator.pop(context, widget.types.firstWhere((t) => t.toLowerCase() == existing.toLowerCase()));
      messenger?.showSnackBar(SnackBar(content: Text(result.error ?? context.trf('{crop} is already a crop type: use it.', {'crop': existing}))));
      return;
    }
    messenger?.showSnackBar(SnackBar(content: TrText(result.error ?? 'Couldn\'t send your proposal.')));
  }

  Widget _tile(String name) {
    final waiting = CropService.cropTypeInfo[name.toLowerCase()]?.isWaiting ?? false;
    return ListTile(
      dense: false,
      title: TrText(name),
      trailing: waiting
          ? Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(color: Colors.orange.shade50, borderRadius: BorderRadius.circular(8)),
              child: TrText('Waiting for Staff', style: TextStyle(fontSize: 12, color: Colors.orange.shade900)),
            )
          : null,
      enabled: !waiting,
      onTap: waiting ? null : () => Navigator.pop(context, name),
    );
  }
}

/// "Reference price: ₱40.00–55.00/kg · Balintawak Market · DA Bantay Presyo,
/// Dec 18": shown with its date and source, and always as a reference, not a
/// set price (AniHatid does not set prices).
class ReferencePriceNote extends StatelessWidget {
  final ReferencePrice? price;

  const ReferencePriceNote({super.key, required this.price});

  @override
  Widget build(BuildContext context) {
    final p = price;
    if (p == null) return const SizedBox.shrink();
    String peso(double v) => '₱${v.toStringAsFixed(2)}';
    final range = p.low != null && p.high != null && p.low != p.high
        ? '${peso(p.low!)}–${peso(p.high!)}'
        : peso((p.low ?? p.high)!);
    final where = [
      if (p.market != null) p.market!,
      [if (p.source != null) p.source!, if (p.observedOn != null) DateFormat('MMM d, y').format(p.observedOn!)].join(', '),
    ].where((s) => s.isNotEmpty).join(' · ');
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: AppColors.pale(Colors.blueGrey.shade50),
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            context.trf('Reference price: {range}/kg', {'range': range}),
            style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
          ),
          if (where.isNotEmpty) Text(where, style: TextStyle(fontSize: 12, color: AppColors.textMuted)),
          Text(
            p.isOld
                ? context.tr('A reference, not a set price. Over 2 weeks old.')
                : context.tr('A reference, not a set price.'),
            style: TextStyle(fontSize: 12, color: AppColors.textMuted),
          ),
        ],
      ),
    );
  }
}
