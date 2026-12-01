import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../setting/user_setting.dart';
import '../base/base_page.dart';
import 'history_page_logic.dart';
import 'history_page_state.dart';

class HistoryPage extends BasePage {
  HistoryPage({
    Key? key,
    bool showMenuButton = false,
    bool showTitle = false,
    String? name,
  }) : super(
          key: key,
          showMenuButton: showMenuButton,
          showTitle: showTitle,
          showJumpButton: true,
          showFilterButton: true,
          showScroll2TopButton: true,
          name: name,
        );

  @override
  HistoryPageLogic get logic => Get.put<HistoryPageLogic>(HistoryPageLogic(), permanent: true);

  @override
  HistoryPageState get state => Get.find<HistoryPageLogic>().state;

  @override
  bool get showGridReadingProgress => true;

  @override
  List<Widget> buildAppBarActions() {
    return [
      Obx(() {
        if (!userSetting.hasLoggedIn()) {
          return const SizedBox.shrink();
        }
        final controller = logic;
        final syncing = controller.syncingFavorites.value;
        return IconButton(
          tooltip: 'syncHistoryFavorites'.tr,
          icon: syncing
              ? const SizedBox.square(dimension: 18, child: CircularProgressIndicator(strokeWidth: 2))
              : const Icon(Icons.sync),
          onPressed: syncing ? null : () => controller.syncFavorites(showError: true),
        );
      }),
      IconButton(icon: const Icon(Icons.delete_outline_outlined, size: 27), onPressed: logic.handleTapDeleteButton),
      ...super.buildAppBarActions(),
    ];
  }
}
