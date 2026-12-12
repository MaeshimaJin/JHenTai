import 'dart:convert';

import 'package:get/get.dart';
import 'package:jhentai/src/database/dao/gallery_history_dao.dart';
import 'package:jhentai/src/database/database.dart';
import 'package:jhentai/src/enum/history_read_filter.dart';
import 'package:jhentai/src/extension/list_extension.dart';
import 'package:jhentai/src/model/gallery_history_model.dart';
import 'package:jhentai/src/model/search_config.dart';

import 'jh_service.dart';
import 'log.dart';

HistoryService historyService = HistoryService();

/// Freeze only membership and order. Re-reading a gallery changes its timestamp
/// and can also remove it from a filter, which would shift live SQL offsets.
class HistoryPages {
  final List<int> _ids;
  final int? account;

  HistoryPages._(this._ids, this.account);

  int get pageCount => (_ids.length + HistoryService.pageSize - 1) ~/ HistoryService.pageSize;

  Future<({List<GalleryHistoryModel> galleries, Map<int, int> favoriteFolders})> getPage(int pageIndex) async {
    final ids = _ids.skip(pageIndex * HistoryService.pageSize).take(HistoryService.pageSize).toList();
    final rows = await GalleryHistoryDao.selectByIds(ids);
    final folders = account == null || ids.isEmpty ? <int, int>{} : await GalleryHistoryDao.selectFavoriteFolders(account!, ids);
    return (
      galleries: rows.map((row) => GalleryHistoryModel.fromJson(jsonDecode(row.jsonBody))).toList(),
      favoriteFolders: folders,
    );
  }
}

class HistoryService with JHLifeCircleBeanErrorCatch implements JHLifeCircleBean {
  static const String historyUpdateId = 'historyUpdateId';

  static const int pageSize = 100;
  final restoreRevision = 0.obs;

  @override
  Future<void> doInitBean() async {}

  @override
  Future<void> doAfterBeanReady() async {}

  Future<int> getPageCount({HistoryReadFilter filter = HistoryReadFilter.all}) async {
    int totalCount = await GalleryHistoryDao.selectTotalCount(filter: filter);
    return totalCount == 0 ? 0 : (totalCount - 1) ~/ pageSize + 1;
  }

  Future<List<GalleryHistoryModel>> getByPageIndex(int pageIndex, {HistoryReadFilter filter = HistoryReadFilter.all}) async {
    List<GalleryHistoryV2Data> historys = await GalleryHistoryDao.selectByPageIndex(pageIndex, pageSize, filter: filter);
    return historys.map<GalleryHistoryModel>((h) => GalleryHistoryModel.fromJson(jsonDecode(h.jsonBody))).toList();
  }

  Future<HistoryPages> getFilteredPages({
    required HistoryReadFilter filter,
    required SearchConfig search,
    required int? account,
  }) async {
    return HistoryPages._(await GalleryHistoryDao.selectFilteredIds(filter, search, account), account);
  }

  Future<List<GalleryHistoryV2Data>> getLatest10000RawHistory() async {
    return appDb.managers.galleryHistoryV2.orderBy((o) => o.lastReadTime.desc() & o.gid.desc()).limit(10000).get();
  }

  Future<void> record(GalleryHistoryModel gallery) async {
    log.trace('Record history: ${gallery.galleryUrl.gid}');

    try {
      await GalleryHistoryDao.replaceHistory(
        GalleryHistoryV2Data(
          gid: gallery.galleryUrl.gid,
          jsonBody: jsonEncode(gallery),
          lastReadTime: DateTime.now().toString(),
        ),
      );
    } on Exception catch (e) {
      log.error('Record history failed!', e);
    }
  }

  Future<void> batchRecord(List<GalleryHistoryV2Data> galleries) async {
    log.trace('Batch record history, size: ${galleries.length}');

    try {
      for (List<GalleryHistoryV2Data> partition in galleries.partition(2000)) {
        await GalleryHistoryDao.batchReplaceHistory(partition);
        await Future.delayed(const Duration(milliseconds: 200));
      }
      restoreRevision.value++;
    } on Exception catch (e) {
      log.error('Record history failed!', e);
    }
  }

  Future<bool> delete(int gid) async {
    log.info('Delete history: $gid');

    return await GalleryHistoryDao.deleteHistory(gid) > 0;
  }

  Future<bool> deleteAll() async {
    log.info('Delete all historys');
    return await GalleryHistoryDao.deleteAllHistory() > 0;
  }
}
