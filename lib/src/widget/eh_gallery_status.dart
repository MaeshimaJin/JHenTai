import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../config/ui_config.dart';
import '../model/gallery.dart';
import '../service/read_progress_service.dart';

class EHGalleryFavoriteIcon extends StatelessWidget {
  final Gallery gallery;
  final double size;
  final double right;

  const EHGalleryFavoriteIcon({super.key, required this.gallery, this.size = 11, this.right = 4});

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder(
      valueListenable: gallery.favorite,
      builder: (context, favorite, _) {
        final index = favorite.index;
        if (index == null && favorite.name == null) {
          return const SizedBox.shrink();
        }
        final color = index != null && index >= 0 && index < UIConfig.favoriteTagColor.length
            ? UIConfig.favoriteTagColor[index]
            : UIConfig.galleryCardTextColor(context);
        return Icon(Icons.favorite, size: size, color: color).marginOnly(right: right);
      },
    );
  }
}

class EHGalleryReadingProgress extends StatelessWidget {
  final Gallery gallery;

  const EHGalleryReadingProgress({super.key, required this.gallery});

  @override
  Widget build(BuildContext context) {
    final pageCount = gallery.pageCount;
    if (pageCount == null || pageCount <= 0) {
      return const SizedBox.shrink();
    }
    return GetBuilder<ReadProgressService>(
      init: readProgressService,
      id: '${ReadProgressService.readProgressUpdateId}::${gallery.gid}',
      builder: (_) => FutureBuilder<int?>(
        future: readProgressService.getStoredReadProgress(gallery.gid),
        builder: (context, snapshot) {
          final index = snapshot.data;
          if (snapshot.connectionState != ConnectionState.done || index == null) {
            return const SizedBox.shrink();
          }
          final color = UIConfig.galleryCardTextColor(context);
          return SizedBox.square(
            dimension: UIConfig.galleryCardReadProgressIndicatorSize,
            child: CircularProgressIndicator(
              value: ((index + 1) / pageCount).clamp(0.0, 1.0),
              strokeWidth: 2,
              backgroundColor: color.withValues(alpha: 0.2),
              color: color,
            ),
          ).marginOnly(right: 4);
        },
      ),
    );
  }
}
