import 'package:farmm/theme/app_theme.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart' show DateFormat;
import '../localization/app_phrases.dart';
import '../services/crop_service.dart';
import '../services/farmer_insights_service.dart';
import 'drop_section.dart' show DropArrow;
import '../utils/capitalize_input.dart';

/// Picks a crop type from the server's list (128 in Region III): a search
/// box and one group per Produce Category ("Fruit", "Vegetable", …, as Staff
/// name them). A crop type this Farmer proposed and Staff have not decided
/// shows "Waiting for Staff" and can't be picked for a Listing.
///
/// "Can't find your crop?" stays in view under the list, with the two ways to
/// add one: type it and list it now, or request it from Staff.
///
/// Returns the chosen name, or [otherValue] for "Type my crop".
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
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(24))),
    builder: (_) => _CropTypePicker(types: types, otherValue: otherValue, accent: accent, onProposed: onProposed),
  );
}

class _CropTypePicker extends StatefulWidget {
  final List<String> types;
  final String otherValue;
  final Color accent;

  /// Set to offer "Request a new crop" (capstone ticket 43); called
  /// once a proposal was sent, so the list can be loaded again.
  final VoidCallback? onProposed;

  const _CropTypePicker({required this.types, required this.otherValue, required this.accent, this.onProposed});

  @override
  State<_CropTypePicker> createState() => _CropTypePickerState();
}

class _CropTypePickerState extends State<_CropTypePicker> {
  final _search = TextEditingController();

  /// "Can't find your crop?" is open.
  bool _addOpen = false;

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
      // "talong" finds Eggplant too, in any language.
      if (q.isNotEmpty && !name.toLowerCase().contains(q) && !cropLocalNames(name).any((n) => n.contains(q))) continue;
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
    // In the order the names are shown in.
    int byShownName(String a, String b) => context.cropName(a).toLowerCase().compareTo(context.cropName(b).toLowerCase());
    return {for (final k in keys) k: (groups[k]!..sort(byShownName))};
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
                // Closed while typing: the keyboard needs the room.
                onTap: () => setState(() => _addOpen = false),
                onChanged: (_) => setState(() => _addOpen = false),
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
                  // Nothing found: the two choices show right here.
                  if (groups.isEmpty) ...[
                    const Padding(
                      padding: EdgeInsets.fromLTRB(24, 20, 24, 8),
                      child: TrText('No crop matches your search. You can add it:', textAlign: TextAlign.center),
                    ),
                    ..._addChoices(),
                  ],
                  const SizedBox(height: 8),
                ],
              ),
            ),
            if (groups.isNotEmpty) _cantFind(),
          ],
        ),
      ),
    );
  }

  /// Always in view under the list, so nobody has to scroll past every crop.
  Widget _cantFind() => Material(
        color: AppColors.surface,
        child: SafeArea(
          top: false,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Divider(height: 1),
              ListTile(
                leading: Icon(Icons.help_outline, color: widget.accent),
                title: TrText(
                  "Can't find your crop?",
                  style: TextStyle(fontWeight: FontWeight.bold, color: widget.accent),
                ),
                trailing: DropArrow(open: _addOpen, color: widget.accent),
                onTap: () {
                  FocusScope.of(context).unfocus();
                  setState(() => _addOpen = !_addOpen);
                },
              ),
              if (_addOpen) ..._addChoices(),
            ],
          ),
        ),
      );

  List<Widget> _addChoices() => [
        ListTile(
          leading: Icon(Icons.edit_outlined, color: widget.accent),
          title: const TrText('Type my crop', style: TextStyle(fontWeight: FontWeight.w600)),
          subtitle: const TrText('List it now under the name you type.'),
          onTap: () => Navigator.pop(context, widget.otherValue),
        ),
        if (widget.onProposed != null)
          ListTile(
            leading: Icon(Icons.add_circle_outline, color: widget.accent),
            title: const TrText('Request a new crop', style: TextStyle(fontWeight: FontWeight.w600)),
            subtitle: const TrText('FTH Staff check it first. You can list it once they approve it.'),
            onTap: _propose,
          ),
      ];

  Future<void> _propose() async {
    final asked = await requestNewCrop(context, accent: widget.accent, initialName: _search.text.trim());
    if (asked == null) return;
    final result = asked.outcome;
    if (!mounted) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    if (result.proposal != null) {
      widget.onProposed?.call();
      Navigator.pop(context);
      messenger?.showSnackBar(SnackBar(
        content: Text(context.trf('{crop} was sent to Staff. You can list it once they approve it.', {'crop': asked.name})),
      ));
      return;
    }
    final existing = result.existingName;
    if (existing != null && widget.types.any((t) => t.toLowerCase() == existing.toLowerCase())) {
      Navigator.pop(context, widget.types.firstWhere((t) => t.toLowerCase() == existing.toLowerCase()));
      messenger?.showSnackBar(SnackBar(content: Text(result.error ?? context.trf('{crop} is already a crop type: use it.', {'crop': context.cropName(existing)}))));
      return;
    }
    messenger?.showSnackBar(SnackBar(content: TrText(result.error ?? 'Couldn\'t send your request.')));
  }

  Widget _tile(String name) {
    final waiting = CropService.cropTypeInfo[name.toLowerCase()]?.isWaiting ?? false;
    return ListTile(
      dense: false,
      title: Text(context.cropName(name)),
      trailing: waiting
          ? Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(color: Colors.orange.shade50, borderRadius: BorderRadius.circular(20)),
              child: TrText('Waiting for Staff', style: TextStyle(fontSize: 12, color: Colors.orange.shade900)),
            )
          : null,
      enabled: !waiting,
      onTap: waiting ? null : () => Navigator.pop(context, name),
    );
  }
}

/// The "Request a new crop" form: the crop's name and category, sent to
/// Staff. Null when the farmer cancels.
Future<({String name, ProposalOutcome outcome})?> requestNewCrop(
  BuildContext context, {
  required Color accent,
  String initialName = '',
}) async {
  // The Produce Categories of the crop types already loaded (key -> name).
  final categories = <String, String>{
    for (final info in CropService.cropTypeInfo.values)
      if (info.category != null) info.category!: info.categoryName ?? info.category!,
  };
  if (categories.isEmpty) {
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(
      const SnackBar(content: TrText('Couldn\'t load the crop categories. Please try again.')),
    );
    return null;
  }
  var name = initialName;
  String? category;
  final send = await showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setLocal) => AlertDialog(
        title: const TrText('Request a new crop'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const SizedBox(height: 6),
              TextFormField(
                inputFormatters: [CapitalizeInput.words],
                textCapitalization: TextCapitalization.words,
                initialValue: initialName,
                maxLength: 60,
                decoration: InputDecoration(labelText: context.tr('Crop name'), hintText: context.tr('e.g. Dragon fruit')),
                onChanged: (v) => setLocal(() => name = v),
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                initialValue: category,
                isExpanded: true,
                decoration: InputDecoration(labelText: context.tr('Category')),
                items: [
                  for (final e in categories.entries) DropdownMenuItem(value: e.key, child: TrText(e.value)),
                ],
                onChanged: (v) => setLocal(() => category = v),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const TrText('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: accent),
            onPressed: name.trim().isEmpty || category == null ? null : () => Navigator.pop(ctx, true),
            child: const TrText('Send to Staff'),
          ),
        ],
      ),
    ),
  );
  final chosen = category;
  if (send != true || chosen == null) return null;
  return (name: name.trim(), outcome: await FarmerInsightsService.propose(name, chosen));
}

/// "Reference price: ₱40.00–55.00/kg · Balintawak Market · DA Bantay Presyo,
/// Dec 18": shown with its date and source, and always as a reference, not a
/// set price (FTH does not set prices).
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
