import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../../enum/history_read_filter.dart';
import '../../setting/history_and_favorite_setting.dart';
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
          showScroll2TopButton: true,
          name: name,
        );

  @override
  HistoryPageLogic get logic => Get.put<HistoryPageLogic>(HistoryPageLogic(), permanent: true);

  @override
  HistoryPageState get state => Get.find<HistoryPageLogic>().state;

  @override
  List<Widget> buildAppBarActions() {
    return [
      Obx(() {
        final filter = historyAndFavoriteSetting.readFilter.value;
        return PopupMenuButton<HistoryReadFilter>(
          tooltip: '${'filter'.tr} · ${filter.label.tr}',
          icon: Icon(filter == HistoryReadFilter.all ? Icons.filter_alt_outlined : Icons.filter_alt),
          initialValue: filter,
          onSelected: (value) {
            if (value != filter) {
              logic.jump2Top();
              historyAndFavoriteSetting.setReadFilter(value);
            }
          },
          itemBuilder: (_) => [
            for (final option in HistoryReadFilter.values)
              CheckedPopupMenuItem(value: option, checked: option == filter, child: Text(option.label.tr)),
          ],
        );
      }),
      IconButton(icon: const Icon(Icons.delete_outline_outlined, size: 27), onPressed: logic.handleTapDeleteButton),
      ...super.buildAppBarActions(),
    ];
  }
}
