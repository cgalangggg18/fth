import 'package:farmm/theme/app_theme.dart';
import 'package:flutter/material.dart';
import '../../localization/app_phrases.dart';
import '../../services/crop_service.dart';
import '../../services/farm_service.dart';
import '../../services/farmer_insights_service.dart';
import '../../widgets/crop_type_picker.dart';
import '../../widgets/app_header.dart';

const Color _green = Color(0xFF2E7D32);

/// The crop types this Farmer proposed and what Staff decided (capstone
/// ticket 43). A waiting or approved one can be added as a Crop on a Farm
/// now (not listed); a Crop of a rejected one can take another crop type.
class CropProposalsScreen extends StatefulWidget {
  const CropProposalsScreen({super.key});

  @override
  State<CropProposalsScreen> createState() => _CropProposalsScreenState();
}

class _CropProposalsScreenState extends State<CropProposalsScreen> {
  bool _loading = true;
  String? _error;
  List<CropTypeProposal> _proposals = const [];
  List<FarmerCrop> _crops = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    final (p, c) = await (FarmerInsightsService.proposals(), FarmerAccountService.crops()).wait;
    if (!mounted) return;
    setState(() {
      _loading = false;
      _proposals = p.data;
      _crops = c.crops;
      _error = p.error;
    });
  }

  void _say(String text) => ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: TrText(text)));

  bool _requesting = false;

  Future<void> _request() async {
    setState(() => _requesting = true);
    // The form's categories come with the crop types.
    if (CropService.cropTypeInfo.isEmpty) await CropService.fetchCropTypes();
    if (!mounted) return;
    final asked = await requestNewCrop(context, accent: _green);
    if (!mounted) return;
    setState(() => _requesting = false);
    if (asked == null) return;
    if (asked.outcome.proposal == null) {
      _say(asked.outcome.error ?? 'Couldn\'t send your request.');
      return;
    }
    ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(
      content: Text(context.trf('{crop} was sent to Staff. You can list it once they approve it.', {'crop': asked.name})),
    ));
    await _load();
  }

  Future<void> _addCrop(CropTypeProposal p) async {
    final farms = await FarmService.instance.fetchFarms();
    if (!mounted) return;
    if (farms.isEmpty) {
      _say('Add a farm first.');
      return;
    }
    final farm = farms.length == 1
        ? farms.first
        : await showDialog<FarmModel>(
            context: context,
            builder: (ctx) => SimpleDialog(
              title: const TrText('Which farm?'),
              children: [
                for (final f in farms)
                  SimpleDialogOption(
                    onPressed: () => Navigator.pop(ctx, f),
                    child: Text(f.name.isEmpty ? context.tr('My farm') : f.name),
                  ),
              ],
            ),
          );
    if (farm == null || !mounted) return;
    final r = await FarmerAccountService.addCrop(farmId: farm.id, cropTypeId: p.cropTypeId);
    if (!mounted) return;
    _say(r.error ?? 'Crop added. You can set its calendar and photos now, and list it once Staff approve it.');
    if (r.error == null) _load();
  }

  Future<void> _changeType(FarmerCrop crop) async {
    await CropService.fetchCropTypes();
    if (!mounted) return;
    final types = [
      for (final t in CropService.cropTypes)
        if (!(CropService.cropTypeInfo[t.toLowerCase()]?.isWaiting ?? true)) t,
    ];
    final picked = await showCropTypePicker(context, types: types, otherValue: '__none__', accent: _green);
    if (picked == null || picked == '__none__' || !mounted) return;
    final id = CropService.getCropTypeId(picked);
    if (id == null) return;
    final error = await FarmerAccountService.changeCropType(crop.cropId, id);
    if (!mounted) return;
    _say(error ?? 'Crop type changed. You can list it now.');
    if (error == null) _load();
  }

  static String _day(DateTime d) =>
      '${d.year.toString().padLeft(4, '0')}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

  /// The Crop's own harvest plan (`crops/{id}/calendar/`): harvesting dates
  /// and expected kg. With both dates and kg, its Listing takes Preorders.
  Future<void> _harvestPlan(FarmerCrop crop) async {
    final current = await FarmerAccountService.cropCalendar(crop.cropId);
    if (!mounted) return;
    final cal = current.calendar;
    DateTime? start = cal?.harvestingStart;
    DateTime? end = cal?.harvestingEnd;
    final kg = TextEditingController(text: cal?.expectedQuantityKg == null ? '' : cal!.expectedQuantityKg!.toStringAsFixed(0));
    final saved = await showDialog<bool>(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setLocal) => AlertDialog(
          title: const TrText('Harvest plan'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              OutlinedButton.icon(
                onPressed: () async {
                  final now = DateTime.now();
                  final range = await showDateRangePicker(
                    context: ctx,
                    firstDate: DateTime(now.year - 1),
                    lastDate: DateTime(now.year + 2),
                    initialDateRange: start != null && end != null ? DateTimeRange(start: start!, end: end!) : null,
                  );
                  if (range != null) {
                    setLocal(() {
                      start = range.start;
                      end = range.end;
                    });
                  }
                },
                icon: const Icon(Icons.date_range),
                label: Text(start == null ? context.tr('Harvesting dates') : '${_day(start!)} – ${_day(end ?? start!)}'),
              ),
              const SizedBox(height: 10),
              TextField(
                controller: kg,
                keyboardType: const TextInputType.numberWithOptions(decimal: true),
                decoration: InputDecoration(
                  labelText: context.tr('Expected harvest (kg)'),
                  border: const OutlineInputBorder(),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: const TrText('Cancel')),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: _green),
              onPressed: () => Navigator.pop(ctx, true),
              child: const TrText('Save'),
            ),
          ],
        ),
      ),
    );
    if (saved != true || !mounted) return;
    final expected = double.tryParse(kg.text.trim());
    final error = await FarmerAccountService.updateCropCalendar(crop.cropId, {
      if (start != null) 'harvesting_start': _day(start!),
      if (end != null || start != null) 'harvesting_end': _day(end ?? start!),
      'expected_quantity_kg': expected?.toStringAsFixed(2),
    });
    if (!mounted) return;
    _say(error ?? 'Harvest plan saved.');
  }

  ({String label, Color color}) _status(CropTypeProposal p) => switch (p.status) {
        'approved' => (label: 'Approved', color: _green),
        'rejected' => (label: 'Not approved', color: Colors.red.shade700),
        'matched' => (label: 'Matched', color: const Color(0xFF0277BD)),
        _ => (label: 'Waiting for Staff', color: Colors.orange.shade800),
      };

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.page,
      appBar: pageAppBar(title: 'Request a new crop'),
      body: RefreshIndicator(
        color: _green,
        onRefresh: _load,
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(16),
          children: [
            TrText(
              'Can\'t find your crop in the list? Ask Staff to add it.',
              style: TextStyle(fontSize: 14, color: AppColors.text),
            ),
            const SizedBox(height: 12),
            ElevatedButton.icon(
              onPressed: _requesting ? null : _request,
              style: ElevatedButton.styleFrom(
                backgroundColor: const Color(0xFF2E7D32),
                foregroundColor: Colors.white,
                minimumSize: const Size(0, 46),
              ),
              icon: _requesting
                  ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white))
                  : const Icon(Icons.add),
              label: const TrText('Request a crop', style: TextStyle(fontWeight: FontWeight.bold)),
            ),
            const SizedBox(height: 20),
            const TrText('Your requests', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
            const SizedBox(height: 10),
            if (_loading)
              const Padding(padding: EdgeInsets.all(32), child: Center(child: CircularProgressIndicator(color: _green)))
            else if (_error != null)
              TrText(_error!, textAlign: TextAlign.center)
            else if (_proposals.isEmpty)
              Padding(
                padding: const EdgeInsets.all(24),
                child: TrText(
                  'No requests yet.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: AppColors.textMuted),
                ),
              ),
            for (final p in _proposals) _card(p),
          ],
        ),
      ),
    );
  }

  Widget _card(CropTypeProposal p) {
    final status = _status(p);
    final myCrops = [for (final c in _crops) if (c.cropTypeId == p.cropTypeId) c];
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.all(16),
      decoration: AppTheme.cardBox(),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(child: Text(p.proposedName, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold))),
              TrText(status.label, style: TextStyle(color: status.color, fontWeight: FontWeight.bold, fontSize: 12.5)),
            ],
          ),
          if (p.categoryName != null) TrText(p.categoryName!, style: TextStyle(color: AppColors.textMuted, fontSize: 12.5)),
          if (p.status == 'approved' && p.cropName != p.proposedName)
            Text(context.trf('Approved as {name}', {'name': context.cropName(p.cropName)}), style: const TextStyle(fontSize: 13)),
          if (p.status == 'matched' && p.matchedTo != null)
            Text(context.trf('Now {name}: your crops use it.', {'name': p.matchedTo}), style: const TextStyle(fontSize: 13)),
          if (p.status == 'rejected' && p.rejectionReason != null)
            Text(context.trf('Reason: {reason}', {'reason': p.rejectionReason}), style: const TextStyle(fontSize: 13)),
          if (myCrops.isNotEmpty)
            Text(
              context.trf('{count} of your crops', {'count': myCrops.length}),
              style: TextStyle(fontSize: 12.5, color: AppColors.textMuted),
            ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 8,
            children: [
              if (p.status == 'waiting' || p.status == 'approved')
                OutlinedButton.icon(
                  onPressed: () => _addCrop(p),
                  style: OutlinedButton.styleFrom(foregroundColor: _green, minimumSize: const Size(0, 44)),
                  icon: const Icon(Icons.add),
                  label: const TrText('Add as a crop'),
                ),
              if (p.status != 'rejected')
                for (final c in myCrops)
                  OutlinedButton.icon(
                    onPressed: () => _harvestPlan(c),
                    style: OutlinedButton.styleFrom(foregroundColor: _green, minimumSize: const Size(0, 44)),
                    icon: const Icon(Icons.event_note_outlined),
                    label: Text(c.batchNumber == null
                        ? context.tr('Harvest plan')
                        : context.trf('Harvest plan: {batch}', {'batch': c.batchNumber})),
                  ),
              if (p.status == 'rejected')
                for (final c in myCrops)
                  OutlinedButton.icon(
                    onPressed: () => _changeType(c),
                    style: OutlinedButton.styleFrom(foregroundColor: _green, minimumSize: const Size(0, 44)),
                    icon: const Icon(Icons.swap_horiz),
                    label: Text(c.batchNumber == null
                        ? context.tr('Change its crop type')
                        : context.trf('Change crop type: {batch}', {'batch': c.batchNumber})),
                  ),
            ],
          ),
        ],
      ),
    );
  }
}
