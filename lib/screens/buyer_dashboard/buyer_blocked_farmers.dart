import 'package:flutter/material.dart';
import 'package:farmm/theme/app_theme.dart';
import '../../models/conversation_models.dart';
import '../../services/conversation_service.dart';
import '../../services/crop_service.dart';
import 'buyer_messages.dart';
import 'marketplace_widgets.dart';
import '../../localization/app_phrases.dart';
import '../../widgets/app_header.dart';
import '../../utils/capitalize_input.dart';

/// Farmers the bulk buyer blocked.
///
/// The backend blocks per conversation (POST/DELETE
/// `/api/businesses/conversations/<id>/block/`), so the blocked list is read
/// from the buyer's conversations (`blocked_by_me`) and blocking from a
/// profile or crop page opens (or reuses) the chat with that farmer first.
///
/// Everything from a blocked farmer is hidden from the buyer: their listings
/// (Browse, Farmers, search, saved, compare), their profile and their chat
/// thread. See [CropService.hiddenFarmerIds].
class BlockedFarmers {
  BlockedFarmers._();

  static ConversationService get _service => ConversationService.buyer;
  static BuyerMessagesController get _inbox => BuyerMessagesController.instance;

  /// Ids of the farmers this buyer blocked, from the loaded conversations.
  static Set<String> ids() => {
        for (final c in _inbox.conversations)
          if (c.blockedByMe && c.participant.userId != null) c.participant.userId!.trim(),
      };

  /// Real names of the farmers this buyer has chats with, by farmer id
  /// (the listings feed has only farm names). See [CropService.knownFarmerNames].
  static Map<String, String> farmerNames() => {
        for (final c in _inbox.conversations)
          if (c.participant.isFarmer &&
              c.participant.userId != null &&
              c.participant.name.trim().isNotEmpty &&
              c.participant.name != 'Unavailable user')
            c.participant.userId!.trim(): c.participant.name.trim(),
      };

  static bool isBlocked(String? farmerId) {
    final id = farmerId?.trim();
    return id != null && id.isNotEmpty && ids().contains(id);
  }

  /// Conversations with blocked farmers (for the Blocked Farmers screen).
  static List<ChatConversation> blockedConversations() =>
      [for (final c in _inbox.conversations) if (c.blockedByMe && c.participant.userId != null) c];

  /// Asks to confirm (with an optional reason for the FTH team), then
  /// blocks [farmerId]. Returns true when blocked. The message after it has
  /// an Unblock button to undo it right away.
  static Future<bool> confirmAndBlock(BuildContext context, {required String farmerId, String? farmerName}) async {
    final name = (farmerName == null || farmerName.trim().isEmpty) ? 'this farmer' : farmerName.trim();
    final reason = await showDialog<String>(
      context: context,
      builder: (_) => _BlockFarmerDialog(name: name),
    );
    // null: cancelled; '' : blocked without a reason.
    if (reason == null || !context.mounted) return false;
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      final conversation = await _service.startConversation(farmerId);
      final updated = await _service.block(conversation.id, reason: reason);
      _inbox.upsert(updated);
      CropService.applyHiddenFarmers();
      messenger
        ?..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
          content: TrText('$name is blocked. Their listings are now hidden.'),
          duration: const Duration(seconds: 6),
          action: SnackBarAction(label: 'Unblock', onPressed: () => unblockWith(messenger, updated)),
        ));
      return true;
    } on ConversationException catch (e) {
      messenger?.showSnackBar(SnackBar(content: TrText(e.message)));
      return false;
    }
  }

  /// Unblocks the farmer in [conversation] and reloads the listings so their
  /// crops show again.
  static Future<bool> unblock(BuildContext context, ChatConversation conversation) =>
      unblockWith(ScaffoldMessenger.maybeOf(context), conversation);

  /// [unblock] for when the screen that blocked may already be closed.
  static Future<bool> unblockWith(ScaffoldMessengerState? messenger, ChatConversation conversation) async {
    try {
      final updated = await _service.unblock(conversation.id);
      _inbox.upsert(updated);
      messenger
        ?..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: TrText('${conversation.participant.name} is unblocked.')));
      try {
        await CropService.loadMarketplaceListings();
      } catch (_) {
        // The next refresh brings their listings back.
      }
      return true;
    } on ConversationException catch (e) {
      messenger?.showSnackBar(SnackBar(content: TrText(e.message)));
      return false;
    }
  }

  /// The chat with [farmerId] when this buyer blocked them, else null.
  static ChatConversation? blockedChatWith(String farmerId) {
    for (final c in blockedConversations()) {
      if (c.participant.userId?.trim() == farmerId.trim()) return c;
    }
    return null;
  }

  /// Asks for a reason, then reports [farmerId] to the FTH team.
  static Future<void> report(BuildContext context, {required String farmerId, String? farmerName}) async {
    final name = (farmerName == null || farmerName.trim().isEmpty) ? 'this farmer' : farmerName.trim();
    final reason = await showDialog<String>(context: context, builder: (_) => _ReportFarmerDialog(name: name));
    if (reason == null || !context.mounted) return;
    final messenger = ScaffoldMessenger.maybeOf(context);
    try {
      final conversation = await _service.startConversation(farmerId);
      await _service.report(conversation.id, reason);
      messenger?.showSnackBar(const SnackBar(content: TrText('Report sent. The FTH team will review it.')));
    } on ConversationException catch (e) {
      messenger?.showSnackBar(SnackBar(content: TrText(e.message)));
    }
  }
}

/// ⋮ menu with Report farmer / Block farmer, for the farmer profile and the
/// crop page. Hidden when the listing has no farmer id (unverified farmer).
class FarmerSafetyMenu extends StatelessWidget {
  final String? farmerId;
  final String? farmerName;

  /// Called after a successful block (e.g. to close the screen).
  final VoidCallback? onBlocked;

  final Color? iconColor;

  const FarmerSafetyMenu({super.key, required this.farmerId, this.farmerName, this.onBlocked, this.iconColor});

  @override
  Widget build(BuildContext context) {
    final id = farmerId?.trim();
    if (id == null || id.isEmpty) return const SizedBox.shrink();
    return PopupMenuButton<String>(
      tooltip: 'More',
      icon: Icon(Icons.more_vert, color: iconColor),
      onSelected: (value) async {
        if (value == 'report') {
          await BlockedFarmers.report(context, farmerId: id, farmerName: farmerName);
        } else if (value == 'block') {
          final blocked = await BlockedFarmers.confirmAndBlock(context, farmerId: id, farmerName: farmerName);
          if (blocked) onBlocked?.call();
        } else if (value == 'unblock') {
          final chat = BlockedFarmers.blockedChatWith(id);
          if (chat != null && context.mounted) await BlockedFarmers.unblock(context, chat);
        }
      },
      // A blocked farmer shows Unblock instead of Block.
      itemBuilder: (_) => [
        const PopupMenuItem(
          value: 'report',
          child: ListTile(contentPadding: EdgeInsets.zero, leading: Icon(Icons.flag_outlined), title: TrText('Report farmer')),
        ),
        if (BlockedFarmers.isBlocked(id))
          const PopupMenuItem(
            value: 'unblock',
            child: ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.lock_open_outlined, color: BuyerColors.orange),
              title: TrText('Unblock farmer'),
            ),
          )
        else
          const PopupMenuItem(
            value: 'block',
            child: ListTile(
              contentPadding: EdgeInsets.zero,
              leading: Icon(Icons.block, color: Colors.red),
              title: TrText('Block farmer'),
            ),
          ),
      ],
    );
  }
}

class _ReportFarmerDialog extends StatefulWidget {
  final String name;
  const _ReportFarmerDialog({required this.name});

  @override
  State<_ReportFarmerDialog> createState() => _ReportFarmerDialogState();
}

class _ReportFarmerDialogState extends State<_ReportFarmerDialog> {
  static const List<String> _reasons = [
    'Misleading crop listing or price',
    'Did not deliver / no-show',
    'Inappropriate or abusive messages',
    'Suspected scam or fraud',
    'Other',
  ];
  String _reason = _reasons.first;
  final TextEditingController _details = TextEditingController();

  @override
  void dispose() {
    _details.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: TrText('Report ${widget.name}'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            RadioGroup<String>(
              groupValue: _reason,
              onChanged: (value) => setState(() => _reason = value ?? _reason),
              child: Column(
                children: [
                  for (final r in _reasons)
                    RadioListTile<String>(
                      value: r,
                      dense: true,
                      contentPadding: EdgeInsets.zero,
                      activeColor: BuyerColors.orange,
                      title: TrText(r),
                    ),
                ],
              ),
            ),
            TextField(
              inputFormatters: [CapitalizeInput.sentences],
              textCapitalization: TextCapitalization.sentences,
              controller: _details,
              maxLines: 3,
              maxLength: 1500,
              decoration: const InputDecoration(hintText: 'Add details (optional)'),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const TrText('Cancel')),
        TextButton(
          onPressed: () {
            final extra = _details.text.trim();
            Navigator.pop(context, extra.isEmpty ? _reason : '$_reason: $extra');
          },
          child: const TrText('Send report', style: TextStyle(color: Colors.red, fontWeight: FontWeight.bold)),
        ),
      ],
    );
  }
}

/// Profile → Blocked farmers: everyone this buyer blocked, with Unblock.
class BlockedFarmersScreen extends StatefulWidget {
  const BlockedFarmersScreen({super.key});

  @override
  State<BlockedFarmersScreen> createState() => _BlockedFarmersScreenState();
}

class _BlockedFarmersScreenState extends State<BlockedFarmersScreen> {
  final Set<int> _busy = {};

  @override
  void initState() {
    super.initState();
    BuyerMessagesController.instance.refresh();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.pale(BuyerColors.cream),
      appBar: pageAppBar(
          title: 'Blocked farmers',
        ),
      body: ListenableBuilder(
        listenable: BuyerMessagesController.instance,
        builder: (context, _) {
          final inbox = BuyerMessagesController.instance;
          final blocked = BlockedFarmers.blockedConversations();
          if (blocked.isEmpty) {
            if (!inbox.hasLoaded && inbox.error == null) {
              return const Center(child: CircularProgressIndicator(color: BuyerColors.orange));
            }
            return Center(
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: TrText(
                  inbox.error?.message ?? 'You haven\'t blocked any farmers.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: AppColors.ink(Colors.grey.shade700)),
                ),
              ),
            );
          }
          return ListView(
            padding: const EdgeInsets.all(16),
            children: [
              for (final c in blocked)
                Card(
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                  child: ListTile(
                    leading: const Icon(Icons.block, color: Colors.red),
                    title: TrText(c.participant.name, style: const TextStyle(fontWeight: FontWeight.bold)),
                    subtitle: const TrText('Profile, listings and chat are hidden'),
                    trailing: _busy.contains(c.id)
                        ? const SizedBox(width: 20, height: 20, child: CircularProgressIndicator(strokeWidth: 2))
                        : TextButton(
                            onPressed: () async {
                              setState(() => _busy.add(c.id));
                              await BlockedFarmers.unblock(context, c);
                              if (mounted) setState(() => _busy.remove(c.id));
                            },
                            child: const TrText('Unblock', style: TextStyle(color: BuyerColors.orange)),
                          ),
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}


/// "Block (name)?" with an optional reason box (sent to the FTH team
/// with the block). Pops the reason ('' for none), or null to cancel.
class _BlockFarmerDialog extends StatefulWidget {
  final String name;
  const _BlockFarmerDialog({required this.name});

  @override
  State<_BlockFarmerDialog> createState() => _BlockFarmerDialogState();
}

class _BlockFarmerDialogState extends State<_BlockFarmerDialog> {
  final TextEditingController _reason = TextEditingController();

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: TrText('Block ${widget.name}?'),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const TrText(
              'Their profile, crop listings and chat will be hidden from you, and neither of you can send messages. '
              'You can unblock them anytime in Profile → Blocked farmers.',
            ),
            const SizedBox(height: 14),
            TextField(
              inputFormatters: [CapitalizeInput.sentences],
              controller: _reason,
              maxLength: 300,
              minLines: 1,
              maxLines: 3,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(
                labelText: context.tr('Why are you blocking? (optional)'),
                helperText: context.tr('Sent to the FTH team with the block.'),
                border: OutlineInputBorder(borderRadius: BorderRadius.circular(12)),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context), child: const TrText('Cancel')),
        TextButton(
          onPressed: () => Navigator.pop(context, _reason.text.trim()),
          child: const TrText('Block', style: TextStyle(color: Colors.red, fontWeight: FontWeight.bold)),
        ),
      ],
    );
  }
}
