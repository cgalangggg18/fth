import 'package:farmm/theme/app_theme.dart';
import 'package:flutter/material.dart';
import '../localization/app_phrases.dart';
import '../services/map_pins_service.dart';
import '../services/region3_address_service.dart';

/// "Add your map pin" (capstone ticket 48): shown while an address that a
/// distance needs (a Farm, the Business, the company) has no pin. The app
/// has no map, so the pin is the barangay's point from the Region III list,
/// as at sign-up; the server checks it falls in that barangay.
class MapPinBanner extends StatefulWidget {
  final Color accent;

  const MapPinBanner({super.key, required this.accent});

  @override
  State<MapPinBanner> createState() => _MapPinBannerState();
}

class _MapPinBannerState extends State<MapPinBanner> {
  final Set<int> _busy = {};

  @override
  void initState() {
    super.initState();
    MapPinsService.refresh();
  }

  void _say(String text) => ScaffoldMessenger.maybeOf(context)?.showSnackBar(SnackBar(content: TrText(text)));

  Future<void> _add(PinAddress a) async {
    final parts = a.placeParts;
    String? pin;
    try {
      final catalogue = await Region3AddressService.load();
      if (parts != null) {
        pin = catalogue.pinForNames(province: parts.province, city: parts.city, barangay: parts.barangay);
      }
    } catch (_) {}
    if (!mounted) return;
    if (pin == null) {
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const TrText('Add your map pin'),
          content: Text(context.trf(
            'We couldn\'t find {place} in the Region III list. Call AniHatid and Staff will add the pin for you.',
            {'place': a.place},
          )),
          actions: [TextButton(onPressed: () => Navigator.pop(ctx), child: const TrText('OK'))],
        ),
      );
      return;
    }
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const TrText('Add your map pin'),
        content: Text(context.trf(
          'Use the center of {place} as the map pin of {label}? Staff can move it later if needed.',
          {'place': a.place, 'label': a.label},
        )),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const TrText('Cancel')),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: widget.accent),
            onPressed: () => Navigator.pop(ctx, true),
            child: const TrText('Add map pin'),
          ),
        ],
      ),
    );
    if (ok != true || !mounted) return;
    setState(() => _busy.add(a.addressId));
    final result = await MapPinsService.add(a.addressId, pin);
    if (!mounted) return;
    setState(() => _busy.remove(a.addressId));
    _say(result.success ? 'Map pin added.' : result.message);
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<MapPins?>(
      valueListenable: MapPinsService.current,
      builder: (context, pins, _) {
        final needed = pins?.needed ?? const <PinAddress>[];
        if (needed.isEmpty) return const SizedBox.shrink();
        return Container(
          margin: const EdgeInsets.only(bottom: 14),
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: AppColors.pale(Colors.amber.shade50),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: Colors.amber.shade300),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.location_off_outlined, color: Colors.amber.shade900),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: TrText('Add your map pin', style: TextStyle(fontSize: 16, fontWeight: FontWeight.bold)),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              TrText(
                'Distances are worked out from the map pin. Everything else already works.',
                style: TextStyle(color: AppColors.textMuted, fontSize: 13),
              ),
              for (final a in needed)
                Padding(
                  padding: const EdgeInsets.only(top: 10),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(
                          a.neededFor == null
                              ? a.label
                              : context.trf('{label}: needed for {what}', {'label': a.label, 'what': context.tr(a.neededFor!)}),
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                      ),
                      const SizedBox(width: 8),
                      OutlinedButton(
                        onPressed: _busy.contains(a.addressId) ? null : () => _add(a),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: widget.accent,
                          side: BorderSide(color: widget.accent),
                          minimumSize: const Size(0, 44),
                        ),
                        child: _busy.contains(a.addressId)
                            ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                            : const TrText('Add map pin'),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}
