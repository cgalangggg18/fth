import 'package:flutter/material.dart';
import '../../models/conversation_models.dart';
import '../../services/conversation_service.dart';
import '../../services/crop_service.dart';
import '../../widgets/chat/chat_widgets.dart';
import '../../widgets/chat/conversation_view.dart';
import 'buyer_farmer_profile_screen.dart';
import 'buyer_messages.dart';
import 'buyer_order_notifications.dart';
import 'buyer_session.dart';
import 'marketplace_widgets.dart';
import '../../localization/app_phrases.dart';

/// Orange and cream chat colours for bulk buyers.
const ChatPalette buyerChatPalette = ChatPalette(
  accent: BuyerColors.orange,
  // A deeper orange keeps white text readable in my bubbles.
  mine: Color(0xFFE65100),
  theirs: BuyerColors.cream,
  border: BuyerColors.creamBorder,
  badge: BuyerColors.orange,
);

/// The farmer's photo from the listings feed, when the feed has one.
String? farmerPhotoFor(String? farmerId) {
  if (farmerId == null) return null;
  for (final crop in CropService.lastMarketplaceListings) {
    final url = crop.farmerPhotoUrl;
    if (crop.farmerId == farmerId && url != null && url.isNotEmpty) return url;
  }
  return null;
}

/// A bulk buyer's chat with one farmer.
class BuyerChatScreen extends StatelessWidget {
  final ChatConversation conversation;

  const BuyerChatScreen({super.key, required this.conversation});

  @override
  Widget build(BuildContext context) {
    final name = conversation.participant.name;
    return ConversationView(
      service: ConversationService.buyer,
      conversation: conversation,
      myUserId: buyerAccountId(),
      palette: buyerChatPalette,
      inbox: BuyerMessagesController.instance,
      otherWord: 'farmer',
      // Labelled auto-reply when the farmer hasn't been active recently.
      farmerAutoReply: true,
      emptyHint: context.trf(
        'Say hello to {name}. You can ask about price, quantity, harvest dates or delivery.',
        {'name': name},
      ),
      onNeedsLogin: (message) {
        if (context.mounted) BuyerSession.showSessionExpired(context, message: message);
      },
      headerBuilder: (context, conversation) => _ChatHeader(conversation: conversation),
    );
  }
}

/// Avatar, name, verified badge and a "View profile" link.
class _ChatHeader extends StatelessWidget {
  final ChatConversation conversation;

  const _ChatHeader({required this.conversation});

  @override
  Widget build(BuildContext context) {
    final participant = conversation.participant;
    final farmerId = participant.userId;
    final canOpenProfile = farmerId != null && participant.isFarmer;
    return Row(
      children: [
        FarmerAvatar(name: participant.name, photoUrl: farmerPhotoFor(farmerId), size: 40),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Flexible(
                    child: TrText(
                      participant.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.bold, color: Colors.black87),
                    ),
                  ),
                  if (participant.verified && participant.isFarmer) ...[
                    const SizedBox(width: 4),
                    const VerifiedBadge(compact: true),
                  ],
                ],
              ),
              if (canOpenProfile)
                TextButton(
                  onPressed: () => Navigator.push(
                    context,
                    MaterialPageRoute(builder: (_) => BuyerFarmerProfileScreen(farmerId: farmerId)),
                  ),
                  style: TextButton.styleFrom(
                    foregroundColor: BuyerColors.orange,
                    padding: EdgeInsets.zero,
                    minimumSize: const Size(0, 32),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    alignment: Alignment.centerLeft,
                  ),
                  child: const TrText(
                    'View profile',
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600),
                  ),
                )
              else
                TrText(
                  participant.roleLabel,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                ),
            ],
          ),
        ),
      ],
    );
  }
}
