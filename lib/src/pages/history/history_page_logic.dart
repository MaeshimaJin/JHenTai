import 'package:flutter/widgets.dart';
import 'package:get/get.dart';
import 'package:jhentai/src/config/ui_config.dart';
import 'package:jhentai/src/widget/eh_alert_dialog.dart';
import 'package:jhentai/src/widget/eh_context_menu.dart';

import '../../enum/history_read_filter.dart';
import '../../model/gallery.dart';
import '../../model/gallery_history_model.dart';
import '../../service/history_service.dart';
import '../../service/log.dart';
import '../../service/read_progress_service.dart';
import '../../setting/history_and_favorite_setting.dart';
import '../../utils/convert_util.dart';
import '../base/old_base_page_logic.dart';
import 'history_page_state.dart';

class HistoryPageLogic extends OldBasePageLogic {
  @override
  final HistoryPageState state = HistoryPageState();

  @override
  bool get useSearchConfig => false;

  final List<Worker> _workers = [];
  Future<void>? _pageLoad;
  bool _refreshPending = false;

  @override
  Future<void> onInit() async {
    _workers.addAll([
      ever(historyAndFavoriteSetting.readFilter, (_) => _requestRefresh()),
      ever(historyService.restoreRevision, (_) => _requestRefresh()),
      ever(readProgressService.readStatusRevision, (_) {
        if (historyAndFavoriteSetting.readFilter.value != HistoryReadFilter.all) {
          _requestRefresh();
        }
      }),
    ]);
    await super.onInit();
  }

  @override
  void onClose() {
    for (final worker in _workers) {
      worker.dispose();
    }
    super.onClose();
  }

  void _requestRefresh() {
    if (_pageLoad != null) {
      _refreshPending = true;
    } else {
      handleRefresh();
    }
  }

  // A filter change or restore can arrive while an old page is still being appended.
  Future<void> _loadPage(Future<void> Function() load) {
    return _pageLoad ??= load().whenComplete(() {
      _pageLoad = null;
      if (_refreshPending && !isClosed) {
        _refreshPending = false;
        return handleRefresh();
      }
    });
  }

  @override
  Future<void> handleRefresh({String? updateId}) => _loadPage(() => super.handleRefresh(updateId: updateId));

  @override
  Future<void> loadMore({bool checkLoadingState = true}) => _loadPage(() => super.loadMore(checkLoadingState: checkLoadingState));

  @override
  Future<void> loadBefore() => _loadPage(super.loadBefore);

  @override
  Future<void> jumpPageByIndex(int pageIndex) => _loadPage(() => super.jumpPageByIndex(pageIndex));

  @override
  Future<List<dynamic>> getGalleriesAndPageInfoByPage(int pageIndex) async {
    log.info('Get history by page index $pageIndex');

    final filter = historyAndFavoriteSetting.readFilter.value;
    int pageCount = await historyService.getPageCount(filter: filter);
    List<GalleryHistoryModel> galleryModels = await historyService.getByPageIndex(pageIndex, filter: filter);
    List<Gallery> galleries = galleryModels.map(galleryHistoryModel2Gallery).toList();

    return [
      galleries,
      pageCount,
      pageIndex >= 1 ? pageIndex - 1 : null,
      pageIndex < pageCount - 1 ? pageIndex + 1 : null,
    ];
  }

  Future<void> handleTapDeleteButton() async {
    bool? result = await Get.dialog(EHDialog(title: 'delete'.tr + '?'));

    if (result == true) {
      await historyService.deleteAll();
      _requestRefresh();
    }
  }

  @override
  void handleLongPressCard(BuildContext context, Gallery gallery, {Offset? position}) {
    showEHContextMenu(
      context,
      position: position,
      actions: [
        EHContextMenuAction(
          text: 'delete'.tr,
          color: UIConfig.alertColor(context),
          onTap: () => delete(gallery.gid),
        ),
      ],
    );
  }

  @override
  void handleSecondaryTapCard(BuildContext context, Gallery gallery, {Offset? position}) {
    handleLongPressCard(context, gallery, position: position);
  }

  Future<void> delete(int gid) async {
    await historyService.delete(gid);
    _requestRefresh();
  }
}
