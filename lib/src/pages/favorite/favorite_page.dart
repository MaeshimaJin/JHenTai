import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../setting/history_and_favorite_setting.dart';
import '../../widget/eh_favorite_alias_dialog.dart';
import '../base/base_page.dart';
import 'favorite_page_logic.dart';
import 'favorite_page_state.dart';

class FavoritePage extends BasePage {
  const FavoritePage({
    Key? key,
    bool showMenuButton = false,
    bool showTitle = false,
    String? name,
  }) : super(
          key: key,
          showMenuButton: showMenuButton,
          showJumpButton: true,
          showFilterButton: true,
          showScroll2TopButton: true,
          showTitle: showTitle,
          name: name,
        );

  @override
  FavoritePageLogic get logic => Get.put<FavoritePageLogic>(FavoritePageLogic(), permanent: true);

  @override
  FavoritePageState get state => Get.find<FavoritePageLogic>().state;

  @override
  List<Widget> buildAppBarActions() {
    return [
      IconButton(
        tooltip: 'favoriteAliases'.tr,
        icon: const Icon(Icons.drive_file_rename_outline),
        onPressed: () async {
          final aliases = await Get.dialog<Map<String, String>>(const EHFavoriteAliasDialog());
          if (aliases != null) {
            await historyAndFavoriteSetting.setFavoriteAliases(aliases);
          }
        },
      ),
      if (!logic.showingTitleOrder && state.galleries.isNotEmpty) IconButton(icon: const Icon(Icons.send, size: 20), onPressed: logic.handleTapJumpButton),
      IconButton(tooltip: 'orderBy'.tr, icon: const Icon(Icons.sort), onPressed: logic.handleChangeSortOrder),
      IconButton(icon: const Icon(Icons.filter_alt_outlined, size: 28), onPressed: logic.handleTapFilterButton),
    ];
  }
}
