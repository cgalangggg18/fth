import 'package:flutter/material.dart';

import '../localization/app_phrases.dart';
import '../theme/app_theme.dart';
import '../utils/crop_photos.dart';
import '../widgets/app_header.dart';

/// Who took each ready-made crop photo and its licence. The licences (most
/// are CC BY and CC BY-SA) ask the app to show this.
class PhotoCreditsScreen extends StatelessWidget {
  const PhotoCreditsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final photos = cropPhotos.values.toList();
    return Scaffold(
      backgroundColor: AppColors.page,
      appBar: pageAppBar(title: 'Photo credits'),
      body: ListView.builder(
        padding: const EdgeInsets.fromLTRB(16, 18, 16, 28),
        itemCount: photos.length + 1,
        itemBuilder: (context, i) {
          if (i == 0) {
            return Padding(
              padding: const EdgeInsets.only(bottom: 14),
              child: TrText(
                'These ready-made photos show when a farmer has not added one. They are from Wikimedia Commons, and some are cropped.',
                style: TextStyle(fontSize: 14, height: 1.4, color: AppColors.textMuted),
              ),
            );
          }
          final photo = photos[i - 1];
          return Container(
            margin: const EdgeInsets.only(bottom: 8),
            padding: const EdgeInsets.all(10),
            decoration: BoxDecoration(color: AppColors.surface, borderRadius: BorderRadius.circular(18)),
            child: Row(
              children: [
                CropPicture(names: [photo.name], size: 48),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        context.cropName(photo.name),
                        style: TextStyle(fontSize: 15, fontWeight: FontWeight.bold, color: AppColors.text),
                      ),
                      const SizedBox(height: 2),
                      Text(photo.credit, style: TextStyle(fontSize: 13, color: AppColors.textMuted)),
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}
