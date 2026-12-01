import 'package:drift/drift.dart';
import 'package:jhentai/src/database/database.dart';
import 'package:jhentai/src/enum/config_enum.dart';
import 'package:jhentai/src/enum/history_read_filter.dart';

import '../../model/search_config.dart';
import '../../service/favorite_gallery_service.dart';

class GalleryHistoryDao {
  static Expression<bool> _matchesReadFilter($GalleryHistoryV2Table history, HistoryReadFilter filter) {
    if (filter == HistoryReadFilter.all) {
      return const Constant(true);
    }

    final config = appDb.localConfig;
    final progress = appDb.selectOnly(config)
      ..addColumns([config.subConfigKey])
      ..where(config.configKey.equals(ConfigEnum.readIndexRecord.key) & config.subConfigKey.equalsExp(history.gid.cast<String>()));
    return filter == HistoryReadFilter.read ? existsQuery(progress) : notExistsQuery(progress);
  }

  static Expression<bool> _matchesFilters($GalleryHistoryV2Table history, HistoryReadFilter filter, SearchConfig? search, int? account) {
    final conditions = [_matchesReadFilter(history, filter)];
    if (search != null) {
      Expression<T> field<T extends Object>(String path) => FunctionCallExpression<T>('json_extract', [history.jsonBody, Variable(path)]);
      final categories = search.galleryCategories;
      if (categories.containsValue(false)) {
        conditions.add(field<String>(r'$.category').isIn(categories.entries.where((entry) => entry.value).map((entry) => entry.key)));
      }
      if (search.onlySearchExpungedGalleries) {
        conditions.add(field<bool>(r'$.isExpunged').equals(true));
      }
      if (search.onlyShowGalleriesWithTorrents) {
        conditions.add(field<int>(r'$.torrentCount').isBiggerThanValue(0));
      }
      final minimumPages = search.pageAtLeast;
      final maximumPages = search.pageAtMost;
      final pages = field<int>(r'$.pageCount');
      if (minimumPages != null) {
        conditions.add(pages.isBiggerOrEqualValue(minimumPages));
      }
      if (maximumPages != null && (minimumPages == null || maximumPages >= minimumPages)) {
        conditions.add(pages.isSmallerOrEqualValue(maximumPages));
      }
      if (search.minimumRating > 1) {
        conditions.add(field<double>(r'$.rating').isBiggerOrEqualValue(search.minimumRating.toDouble()));
      }
      if (!search.includeFavorited && account != null) {
        final config = appDb.localConfig;
        final favorite = appDb.selectOnly(config)
          ..addColumns([config.subConfigKey])
          ..where(config.configKey.equals(ConfigEnum.historyFavoriteStatus.key) &
              config.subConfigKey.equalsExp(Constant('$account:') + history.gid.cast<String>()));
        conditions.add(notExistsQuery(favorite));
      }
    }
    return Expression.and(conditions);
  }

  static Future<int> selectTotalCount({HistoryReadFilter filter = HistoryReadFilter.all, SearchConfig? search, int? account}) {
    return appDb.galleryHistoryV2.count(where: (history) => _matchesFilters(history, filter, search, account)).getSingle();
  }

  static Future<List<GalleryHistoryV2Data>> selectAll() {
    return (appDb.select(appDb.galleryHistoryV2)
          ..orderBy([
            (tbl) => OrderingTerm(expression: tbl.lastReadTime, mode: OrderingMode.asc),
            (tbl) => OrderingTerm(expression: tbl.gid, mode: OrderingMode.asc),
          ]))
        .get();
  }

  static Future<List<GalleryHistoryV2Data>> selectByPageIndex(
    int pageIndex,
    int pageSize, {
    HistoryReadFilter filter = HistoryReadFilter.all,
    SearchConfig? search,
    int? account,
  }) {
    return (appDb.select(appDb.galleryHistoryV2)
          ..where((history) => _matchesFilters(history, filter, search, account))
          ..orderBy([
            (tbl) => OrderingTerm(expression: tbl.lastReadTime, mode: OrderingMode.desc),
            (tbl) => OrderingTerm(expression: tbl.gid, mode: OrderingMode.desc),
          ])
          ..limit(pageSize, offset: pageIndex * pageSize))
        .get();
  }

  static Future<Map<int, int>> selectFavoriteFolders(int account, Iterable<int> gids) async {
    final table = appDb.localConfig;
    final keys = {for (final gid in gids) FavoriteGalleryService.storageKey(account, gid): gid};
    final rows = await (appDb.select(table)
          ..where((row) => row.configKey.equals(ConfigEnum.historyFavoriteStatus.key) & row.subConfigKey.isIn(keys.keys)))
        .get();
    return {for (final row in rows) keys[row.subConfigKey]!: int.parse(row.value)};
  }

  static Future<int> replaceHistory(GalleryHistoryV2Data history) {
    return appDb.into(appDb.galleryHistoryV2).insertOnConflictUpdate(history);
  }

  static Future<void> batchReplaceHistory(List<GalleryHistoryV2Data> histories) async {
    if (histories.isEmpty) {
      return;
    }

    return appDb.batch((batch) {
      return batch.insertAllOnConflictUpdate(appDb.galleryHistoryV2, histories);
    });
  }

  static Future<int> deleteHistory(int gid) {
    return (appDb.delete(appDb.galleryHistoryV2)..where((tbl) => tbl.gid.equals(gid))).go();
  }

  static Future<int> deleteAllHistory() {
    return appDb.delete(appDb.galleryHistoryV2).go();
  }

  static Future<int> selectTotalCountOld() {
    return appDb.galleryHistory.count().getSingle();
  }

  static Future<List<GalleryHistoryData>> selectLargerThanLastReadTimeAndGidOld(String lastReadTime, int limit) {
    return (appDb.select(appDb.galleryHistory)
          ..where((tbl) => tbl.lastReadTime.isBiggerOrEqualValue(lastReadTime))
          ..orderBy([
            (tbl) => OrderingTerm(expression: tbl.lastReadTime, mode: OrderingMode.asc),
            (tbl) => OrderingTerm(expression: tbl.gid, mode: OrderingMode.asc),
          ])
          ..limit(limit))
        .get();
  }

  static Future<void> batchDeleteHistoryByGidOld(List<int> gids) {
    return appDb.batch((batch) {
      batch.deleteWhere(appDb.galleryHistory, (tbl) => tbl.gid.isIn(gids));
    });
  }

  static Future<int> deleteAllHistoryOld() {
    return appDb.delete(appDb.galleryHistory).go();
  }
}
