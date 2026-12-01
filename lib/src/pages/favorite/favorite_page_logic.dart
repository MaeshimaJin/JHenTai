import 'dart:convert';
import 'dart:math';

import 'package:dio/dio.dart';
import 'package:get/get_core/src/get_main.dart';
import 'package:get/get_navigation/get_navigation.dart';
import 'package:get/get_utils/get_utils.dart';
import 'package:jhentai/src/extension/dio_exception_extension.dart';
import 'package:jhentai/src/model/gallery_page.dart';
import 'package:jhentai/src/network/eh_request.dart';
import 'package:jhentai/src/widget/eh_favorite_sort_order_dialog.dart';

import '../../enum/config_enum.dart';
import '../../exception/eh_site_exception.dart';
import '../../model/search_config.dart';
import '../../service/favorite_gallery_service.dart';
import '../../service/local_config_service.dart';
import '../../setting/history_and_favorite_setting.dart';
import '../../setting/user_setting.dart';
import '../../utils/eh_spider_parser.dart';
import '../../service/log.dart';
import '../../utils/snack_util.dart';
import '../../widget/eh_search_config_dialog.dart';
import '../../widget/loading_state_indicator.dart';
import '../base/base_page_logic.dart';
import 'favorite_page_state.dart';

class FavoritePageLogic extends BasePageLogic {
  @override
  bool get useSearchConfig => true;

  @override
  bool get autoLoadNeedLogin => true;

  @override
  final FavoritePageState state = FavoritePageState();
  static const int _titlePageSize = 100;
  GalleryPageInfo? _titleResults;
  int? _titleResultsAccount;

  bool get showingTitleOrder => state.favoriteSortOrder == FavoriteSortOrder.title;

  bool get _busy => state.refreshState == LoadingState.loading || state.loadingState == LoadingState.loading;

  Future<void> handleChangeSortOrder() async {
    if (_busy || !userSetting.hasLoggedIn()) {
      return;
    }

    final current = state.favoriteSortOrder ?? (historyAndFavoriteSetting.favoriteSortByTitle.value ? FavoriteSortOrder.title : null);
    final result = await Get.dialog<FavoriteSortOrder>(EHFavoriteSortOrderDialog(init: current));
    if (result == null || result == current || _busy || !userSetting.hasLoggedIn()) {
      return;
    }

    if (result == FavoriteSortOrder.title) {
      await historyAndFavoriteSetting.setFavoriteSortByTitle(true);
      return handleClearAndRefresh();
    }

    final previousLoadingState = state.loadingState;
    state.loadingState = LoadingState.loading;
    try {
      await ehRequest.requestChangeFavoriteSortOrder(result, parser: EHSpiderParser.galleryPage2GalleryPageInfo);
    } on DioException catch (e) {
      /// handle with domain fronting, manually load more
      if (e.response?.statusCode != 403 || e.response!.redirects.isEmpty) {
        state.loadingState = previousLoadingState;
        log.error('change favorite sort order fail', e.errorMsg);
        snack('failed'.tr, e.errorMsg ?? '');
        return;
      }
    } on EHSiteException catch (e) {
      state.loadingState = previousLoadingState;
      log.error('change favorite sort order fail', e.message);
      snack('failed'.tr, e.message);
      return;
    } catch (e) {
      state.loadingState = previousLoadingState;
      log.error('change favorite sort order fail', e);
      snack('failed'.tr, e.toString());
      return;
    }

    await historyAndFavoriteSetting.setFavoriteSortByTitle(false);
    state.loadingState = previousLoadingState;
    return handleClearAndRefresh();
  }

  @override
  Future<GalleryPageInfo> getGalleryPage({String? prevGid, String? nextGid, DateTime? seek}) async {
    final firstPage = nextGid == null && prevGid == null && seek == null;
    // Keep the active cursor format if an import changes the saved order mid-list.
    final byTitle = firstPage ? historyAndFavoriteSetting.favoriteSortByTitle.value : showingTitleOrder;
    if (!byTitle) {
      _titleResults = null;
      return super.getGalleryPage(prevGid: prevGid, nextGid: nextGid, seek: seek);
    }

    await state.searchConfigInitCompleter.future;
    final account = userSetting.ipbMemberId.value;
    if (account == null) {
      return GalleryPageInfo(galleries: [], favoriteSortOrder: FavoriteSortOrder.title);
    }
    if (nextGid == null || _titleResults == null || _titleResultsAccount != account) {
      _titleResults = await favoriteGalleryService.loadByTitle(state.searchConfig, account);
      _titleResultsAccount = account;
    }
    final results = _titleResults!;
    final offset = min(int.tryParse(nextGid ?? '') ?? 0, results.galleries.length);
    final end = min(offset + _titlePageSize, results.galleries.length);
    return GalleryPageInfo(
      galleries: results.galleries.sublist(offset, end),
      totalCount: results.totalCount,
      favoriteSortOrder: FavoriteSortOrder.title,
      nextGid: end < results.galleries.length ? end.toString() : null,
    );
  }

  @override
  Future<void> handleTapFilterButton([EHSearchConfigDialogType type = EHSearchConfigDialogType.filter]) async {
    if (!_busy) {
      await super.handleTapFilterButton(type);
    }
  }

  @override
  Future<void> saveSearchConfig(SearchConfig searchConfig) async {
    await localConfigService.write(
      configKey: ConfigEnum.searchConfig,
      subConfigKey: searchConfigKey,
      value: jsonEncode(searchConfig.copyWith(keyword: '', tags: [])),
    );
  }
}
