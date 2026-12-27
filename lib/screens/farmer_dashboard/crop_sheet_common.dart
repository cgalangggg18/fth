// Shared pieces for the farmer crop detail sheet and its tabs: colours,
// formatters, state widgets, and thin adapters over FarmerService so every
// tab reports success / failure the same way.
import 'dart:async';
import 'package:farmm/theme/app_theme.dart';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:intl/intl.dart';

import '../../models/buyer_marketplace_models.dart';
import '../../services/api_constants.dart';
import '../../services/auth_service.dart';
import '../../services/farmer_service.dart';
import '../../services/listing_management_service.dart';
import '../../localization/app_phrases.dart';

const Color kSheetGreen = Color(0xFF4CAF50);
const Color kSheetGreenDark = Color(0xFF2E7D32);
const Color kSheetGreenLight = Color(0xFFE8F5E9);

final NumberFormat sheetPeso = NumberFormat.currency(locale: 'en_PH', symbol: '₱', decimalDigits: 2);
final NumberFormat _kgNumber = NumberFormat.decimalPattern('en_PH');
final DateFormat sheetDateFormat = DateFormat('MMM d, yyyy');

String formatPeso(double value) => sheetPeso.format(value);
String formatKg(double value) => '${_kgNumber.format(value)} kg';
String formatSheetDate(DateTime date) => sheetDateFormat.format(date);

/// Shows a "YYYY-MM-DD" (or ISO) string from the server as "Dec 14, 2026",
/// or the raw text if it is not a date. Returns null for null / blank input.
String? formatServerDate(String? raw) {
  if (raw == null || raw.trim().isEmpty) return null;
  final parsed = DateTime.tryParse(raw.trim());
  return parsed == null ? raw : formatSheetDate(parsed);
}

/// Parses user input such as "1,250.50" or "₱ 50". Null when not a number.
/// "NaN" / "Infinity" (which double.tryParse accepts) are rejected: they
/// would pass range checks and then break the JSON request.
double? parseAmount(String input) {
  final cleaned = input.replaceAll(RegExp(r'[₱,\s]'), '');
  if (cleaned.isEmpty) return null;
  final value = double.tryParse(cleaned);
  return (value == null || !value.isFinite) ? null : value;
}

/// [value] as it will be sent (2 decimals). Validators use this so an input
/// like 0.001 can't pass a "> 0" check and then be saved as 0.00.
double roundedToCents(double value) => double.parse(value.toStringAsFixed(2));

/// Turns a photo path from the server into a full URL, or null if unusable.
String? resolveMediaUrl(String? raw) {
  if (raw == null) return null;
  final s = raw.trim();
  if (s.isEmpty) return null;
  if (s.startsWith('http://') || s.startsWith('https://')) return s;
  if (s.startsWith('/')) return '${ApiConstants.baseUrl}$s';
  return null;
}

void showSheetSnack(BuildContext context, String message, {bool error = false}) {
  final messenger = ScaffoldMessenger.maybeOf(context);
  if (messenger == null) return;
  messenger
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(
      content: TrText(message),
      backgroundColor: error ? Colors.red.shade700 : kSheetGreenDark,
      behavior: SnackBarBehavior.floating,
    ));
}

/// Result of one write made from the sheet. [message] is safe to show.
class SheetOpResult {
  final bool success;
  final String message;
  const SheetOpResult(this.success, this.message);
}

/// FarmerService methods return either a bool or a `({bool success, String
/// message})` record depending on the method (and may be upgraded from one to
/// the other). Read both shapes so the sheet always gets a usable message.
SheetOpResult _normalise(Object raw, {required String okMessage, required String failMessage}) {
  if (raw is bool) return SheetOpResult(raw, raw ? okMessage : failMessage);
  try {
    final dynamic result = raw;
    final ok = result.success == true;
    final String? message = result.message?.toString();
    final text = (message == null || message.trim().isEmpty) ? (ok ? okMessage : failMessage) : message;
    return SheetOpResult(ok, text);
  } catch (_) {
    return SheetOpResult(false, failMessage);
  }
}

/// `PATCH /api/farmers/listings/{id}/` through FarmerService (the variant
/// that returns the server's message, so failures can be explained).
Future<SheetOpResult> sheetUpdateListing(
  String listingId, {
  String? title,
  String? batchNumber,
  double? availableStockKg,
  double? pricePerKg,
  bool? isActive,
  bool? farmerDelivers,
}) async {
  try {
    final Object raw = await FarmerService().updateListingWithMessage(
      listingId,
      title: title,
      batchNumber: batchNumber,
      availableStockKg: availableStockKg,
      pricePerKg: pricePerKg,
      isActive: isActive,
      farmerDelivers: farmerDelivers,
    );
    return _normalise(
      raw,
      okMessage: 'Listing updated.',
      failMessage: 'Couldn\'t save the change. Check your connection and try again.',
    );
  } catch (_) {
    return const SheetOpResult(false, 'Couldn\'t reach the server. Check your connection and try again.');
  }
}

/// Replaces the crop's main photo (the one buyers see on the listing).
Future<SheetOpResult> sheetUploadCropPhoto(String cropId, String localPath) async {
  try {
    final Object raw = await FarmerService().uploadCropPhoto(cropId: cropId, localPath: localPath);
    return _normalise(raw, okMessage: 'Photo updated.', failMessage: 'The photo could not be uploaded.');
  } catch (_) {
    return const SheetOpResult(false, 'Couldn\'t reach the server. Check your connection and try again.');
  }
}

/// Removes the crop's main photo.
Future<SheetOpResult> sheetRemoveCropPhoto(String cropId) async {
  final result = await ListingManagementService.instance.deleteCropPhoto(cropId);
  return SheetOpResult(result.success, result.message);
}

Future<SheetOpResult> sheetUploadStagePhoto({
  required String cropId,
  required String localPath,
  required String stage,
  required String takenOn,
  required String caption,
}) async {
  try {
    final Object raw = await FarmerService().uploadStagePhoto(
      cropId: cropId,
      localPath: localPath,
      stage: stage,
      takenOn: takenOn,
      caption: caption,
    );
    return _normalise(raw, okMessage: 'Photo uploaded.', failMessage: 'The photo could not be uploaded.');
  } catch (_) {
    return const SheetOpResult(false, 'Couldn\'t reach the server. Check your connection and try again.');
  }
}

Future<SheetOpResult> sheetDeleteStagePhoto(String cropId, String photoId) async {
  try {
    final Object raw = await FarmerService().deleteStagePhoto(cropId, photoId);
    // deleteStagePhoto only returns true/false, so the cause (server refusal
    // or no connection) is unknown here; don't claim it was the connection.
    return _normalise(
      raw,
      okMessage: 'Photo deleted.',
      failMessage: 'Couldn\'t delete the photo. The server did not confirm the delete. Please try again.',
    );
  } catch (_) {
    return const SheetOpResult(false, 'Couldn\'t reach the server. Check your connection and try again.');
  }
}

/// `GET /api/farmers/v2/crops/{crop_id}/stage-photos/` (route exists and allows
/// GET; its exact body is not verified yet, so parse defensively).
/// FarmerService has no list method for these, so the sheet reads them here.
Future<ListingOpResult<List<StagePhoto>>> fetchStagePhotos(String cropId) async {
  const failMessage = 'Couldn\'t load growth photos.';
  final url = Uri.parse('${ApiConstants.baseUrl}/api/farmers/v2/crops/$cropId/stage-photos/');
  try {
    final r = await AuthService.sendAuthorized(
      () => http.get(url, headers: AuthService.authenticatedHeaders),
    ).timeout(const Duration(seconds: 20));
    if (r.statusCode < 200 || r.statusCode >= 300) {
      return ListingOpResult(success: false, message: ListingManagementService.errorFrom(r, failMessage));
    }
    final decoded = r.body.isEmpty ? const [] : jsonDecode(r.body);
    List? list;
    if (decoded is List) {
      list = decoded;
    } else if (decoded is Map) {
      for (final key in const ['results', 'stage_photos', 'photos', 'data', 'items']) {
        if (decoded[key] is List) {
          list = decoded[key] as List;
          break;
        }
      }
    }
    if (list == null) {
      return const ListingOpResult(
        success: false,
        message: 'The server sent the photo list in a format this app does not understand yet.',
      );
    }
    final photos = list.whereType<Map>().map((e) => StagePhoto.fromJson(Map<String, dynamic>.from(e))).toList();
    return ListingOpResult(success: true, message: '', data: photos);
  } on TimeoutException {
    return const ListingOpResult(success: false, message: '$failMessage The server took too long to answer.');
  } catch (_) {
    return const ListingOpResult(success: false, message: '$failMessage Check your internet connection.');
  }
}

/// Centered message used for loading errors, with a retry button.
class SheetErrorState extends StatelessWidget {
  final String message;
  final VoidCallback? onRetry;
  final bool compact;

  const SheetErrorState({super.key, required this.message, this.onRetry, this.compact = false});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: EdgeInsets.all(compact ? 14 : 20),
      decoration: BoxDecoration(
        color: AppColors.pale(Colors.red.shade50),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.red.shade100),
      ),
      child: Column(
        children: [
          Icon(Icons.cloud_off_outlined, color: Colors.red.shade400, size: compact ? 24 : 32),
          const SizedBox(height: 8),
          TrText(
            message,
            textAlign: TextAlign.center,
            style: TextStyle(fontSize: 13, color: AppColors.ink(Colors.red.shade800)),
          ),
          if (onRetry != null) ...[
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: onRetry,
              icon: const Icon(Icons.refresh, size: 18),
              label: const TrText('Retry'),
              style: OutlinedButton.styleFrom(foregroundColor: AppColors.ink(Colors.red.shade700)),
            ),
          ],
        ],
      ),
    );
  }
}

/// Light grey panel for "nothing here yet" states.
class SheetEmptyState extends StatelessWidget {
  final IconData icon;
  final String title;
  final String? message;
  final Widget? action;

  const SheetEmptyState({super.key, required this.icon, required this.title, this.message, this.action});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(20),
      decoration: BoxDecoration(
        color: AppColors.page,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: Colors.grey.shade200),
      ),
      child: Column(
        children: [
          Icon(icon, color: Colors.grey.shade400, size: 32),
          const SizedBox(height: 8),
          TrText(title, textAlign: TextAlign.center, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold)),
          if (message != null) ...[
            const SizedBox(height: 4),
            TrText(message!, textAlign: TextAlign.center, style: TextStyle(fontSize: 12, color: AppColors.ink(Colors.grey.shade600))),
          ],
          if (action != null) ...[
            const SizedBox(height: 12),
            action!,
          ],
        ],
      ),
    );
  }
}

/// White rounded card used by every tab.
class SheetCard extends StatelessWidget {
  final Widget child;
  final EdgeInsetsGeometry padding;

  const SheetCard({super.key, required this.child, this.padding = const EdgeInsets.all(16)});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: padding,
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: Colors.grey.shade200),
      ),
      child: child,
    );
  }
}

/// Spinner shown inside buttons while their request is running.
class ButtonSpinner extends StatelessWidget {
  final Color color;
  const ButtonSpinner({super.key, this.color = Colors.white});

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 20,
      height: 20,
      child: CircularProgressIndicator(strokeWidth: 2.4, color: color),
    );
  }
}

/// Inline red error text used inside forms that stay open on failure.
class FormErrorBanner extends StatelessWidget {
  final String message;
  const FormErrorBanner(this.message, {super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.pale(Colors.red.shade50),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.red.shade100),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.error_outline, size: 18, color: AppColors.ink(Colors.red.shade700)),
          const SizedBox(width: 8),
          Expanded(
            child: TrText(message, style: TextStyle(fontSize: 13, color: AppColors.ink(Colors.red.shade800))),
          ),
        ],
      ),
    );
  }
}

/// A numbered step: a green circle (a check once filled in) and its name.
class SheetStepHeader extends StatelessWidget {
  final int number;
  final String title;
  final bool optional;
  final bool done;

  const SheetStepHeader(this.number, this.title, {super.key, this.optional = false, this.done = false});

  @override
  Widget build(BuildContext context) => Row(
        children: [
          Container(
            width: 28,
            height: 28,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: done ? kSheetGreen : AppColors.surface,
              border: Border.all(color: kSheetGreen, width: 2),
            ),
            child: done
                ? const Icon(Icons.check, size: 16, color: Colors.white)
                : Text('$number', style: const TextStyle(fontWeight: FontWeight.bold, color: kSheetGreenDark)),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Wrap(
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 6,
              children: [
                // The number and the line show the order; no "Step" word.
                TrText(
                  title,
                  style: const TextStyle(fontSize: 14, fontWeight: FontWeight.bold, color: kSheetGreenDark),
                ),
                if (optional)
                  TrText('(optional)', style: TextStyle(fontSize: 12, color: AppColors.ink(Colors.grey.shade600))),
              ],
            ),
          ),
        ],
      );
}

/// The fields of a step, with a line down to the next step.
class SheetStepBody extends StatelessWidget {
  final List<Widget> children;
  final bool last;

  const SheetStepBody({super.key, required this.children, this.last = false});

  @override
  Widget build(BuildContext context) => Container(
        margin: const EdgeInsets.only(left: 13),
        padding: EdgeInsets.fromLTRB(23, 10, 0, last ? 4 : 20),
        decoration: BoxDecoration(
          border: last ? null : Border(left: BorderSide(color: kSheetGreen.withValues(alpha: 0.35), width: 2)),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children),
      );
}

/// Who brings the orders of a listing to the buyers: a logistics company, or
/// the farmer (`farmer_delivers`). Used when publishing and when editing.
class FarmerDeliversSwitch extends StatelessWidget {
  final bool value;

  /// Null while the form is being saved.
  final ValueChanged<bool>? onChanged;

  const FarmerDeliversSwitch({super.key, required this.value, required this.onChanged});

  @override
  Widget build(BuildContext context) {
    return SwitchListTile(
      contentPadding: EdgeInsets.zero,
      activeThumbColor: kSheetGreen,
      title: const TrText('I will deliver it myself', style: TextStyle(fontSize: 13, fontWeight: FontWeight.bold)),
      subtitle: TrText(
        value
            ? 'You bring new orders to the buyers. Logistics companies won\'t see them.'
            : 'A logistics company picks it up at your farm.',
        style: const TextStyle(fontSize: 12),
      ),
      value: value,
      onChanged: onChanged,
    );
  }
}
