import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:jhentai/src/database/dao/gallery_history_dao.dart';
import 'package:jhentai/src/database/database.dart';
import 'package:jhentai/src/enum/config_enum.dart';
import 'package:jhentai/src/enum/config_type_enum.dart';
import 'package:jhentai/src/enum/history_read_filter.dart';
import 'package:jhentai/src/model/config.dart';
import 'package:jhentai/src/model/gallery_history_model.dart';
import 'package:jhentai/src/model/gallery_page.dart';
import 'package:jhentai/src/model/gallery_url.dart';
import 'package:jhentai/src/model/search_config.dart';
import 'package:jhentai/src/service/cloud_service.dart';
import 'package:jhentai/src/service/favorite_gallery_service.dart';
import 'package:jhentai/src/service/history_service.dart';
import 'package:jhentai/src/service/isolate_service.dart';
import 'package:jhentai/src/service/local_config_service.dart';
import 'package:jhentai/src/service/log.dart';
import 'package:jhentai/src/service/path_service.dart';
import 'package:jhentai/src/service/read_progress_service.dart';
import 'package:jhentai/src/setting/favorite_setting.dart';
import 'package:jhentai/src/setting/history_and_favorite_setting.dart';
import 'package:jhentai/src/utils/convert_util.dart';
import 'package:sqlite3/open.dart';

class _TestLog extends LogService {
  @override
  void info(Object msg, [bool withStack = false]) {}

  @override
  void trace(Object msg, [bool withStack = false]) {}
}

class _TestCodec extends IsolateService {
  @override
  Future<String> jsonEncodeAsync(Object object) async => jsonEncode(object);

  @override
  Future<dynamic> jsonDecodeAsync(String string) async => jsonDecode(string);
}

class _PagedFavorites extends FavoriteGalleryService {
  final List<GalleryPageInfo> source;

  _PagedFavorites(this.source);

  @override
  Stream<GalleryPageInfo> pages(SearchConfig search, int account) => Stream.fromIterable(source);
}

GalleryHistoryModel _gallery(int gid, String title, {String category = 'Manga', bool expunged = true, int? torrents = 1}) {
  return GalleryHistoryModel(
    galleryUrl: GalleryUrl.parse('https://e-hentai.org/g/$gid/abc123abcd/'),
    title: title,
    category: category,
    coverUrl: '',
    pageCount: 20,
    rating: 4,
    language: 'japanese',
    uploader: 'user',
    publishTime: '',
    isExpunged: expunged,
    torrentCount: torrents,
    tags: [],
  );
}

void main() {
  late Directory directory;

  setUpAll(() {
    if (Platform.isWindows) {
      open.overrideFor(OperatingSystem.windows, () => DynamicLibrary.open('winsqlite3.dll'));
    }
    log = _TestLog();
    isolateService = _TestCodec();
  });

  setUp(() async {
    directory = await Directory.systemTemp.createTemp('jhentai-history-test');
    pathService.tempDir = directory;
    pathService.appSupportDir = directory;
    pathService.appDocDir = directory;
    appDb = AppDb();
    readProgressService = ReadProgressService();
  });

  tearDown(() async {
    await appDb.close();
    await directory.delete(recursive: true);
  });

  test('read status includes page zero and is filtered before counting and paging', () async {
    await GalleryHistoryDao.batchReplaceHistory([
      for (var gid = 1; gid <= 204; gid++) GalleryHistoryV2Data(gid: gid, jsonBody: '{}', lastReadTime: '2026-01-01'),
    ]);
    for (var gid = 2; gid <= 204; gid += 2) {
      await readProgressService.updateReadProgress(gid.toString(), 0);
    }
    await readProgressService.updateReadProgress('/local/203', 4);
    await localConfigService.write(configKey: ConfigEnum.isSpreadPage, subConfigKey: '203', value: '1');

    expect(await GalleryHistoryDao.selectTotalCount(), 204);
    for (final filter in [HistoryReadFilter.read, HistoryReadFilter.unread]) {
      expect(await GalleryHistoryDao.selectTotalCount(filter: filter), 102);
      expect(await historyService.getPageCount(filter: filter), 2);
      final lastPage = await GalleryHistoryDao.selectByPageIndex(1, HistoryService.pageSize, filter: filter);
      expect(lastPage.map((row) => row.gid), filter == HistoryReadFilter.read ? [4, 2] : [3, 1]);
    }
    await readProgressService.deleteReadProgress('2');
    expect(await GalleryHistoryDao.selectTotalCount(filter: HistoryReadFilter.unread), 103);
  });

  test('file backup restores progress, the selected filter and local aliases', () async {
    await GalleryHistoryDao.replaceHistory(GalleryHistoryV2Data(gid: 8, jsonBody: '{}', lastReadTime: '2026-01-01'));
    await readProgressService.updateReadProgress('8', 3);
    await historyAndFavoriteSetting.setHistoryFilters(
      HistoryReadFilter.unread,
      SearchConfig(searchType: SearchType.history, includeFavorited: false, minimumRating: 4),
    );
    await historyAndFavoriteSetting.setFavoriteSortByTitle(true);
    await historyAndFavoriteSetting.setFavoriteAliases({'0': '  待读  ', '2': '  '});
    final backup = jsonEncode([
      for (final type in [CloudConfigTypeEnum.history, CloudConfigTypeEnum.readIndexRecord, CloudConfigTypeEnum.historyAndFavorites])
        await cloudConfigService.getLocalConfig(type),
    ]);

    await GalleryHistoryDao.deleteAllHistory();
    await readProgressService.deleteReadProgress('8');
    await historyAndFavoriteSetting.setHistoryFilters(HistoryReadFilter.all, SearchConfig(searchType: SearchType.history));
    await historyAndFavoriteSetting.setFavoriteSortByTitle(false);
    await historyAndFavoriteSetting.setFavoriteAliases({});
    for (final item in jsonDecode(backup)) {
      await cloudConfigService.importConfig(CloudConfig.fromJson(item));
    }
    expect(await readProgressService.getReadProgress(8), 3);
    expect(await GalleryHistoryDao.selectTotalCount(filter: HistoryReadFilter.read), 1);
    expect(favoriteSetting.displayName(0, siteName: 'Server name'), '待读');
    expect(favoriteSetting.displayName(2, siteName: 'Server name'), 'Server name');
    final reloaded = HistoryAndFavoriteSetting();
    reloaded.applyBeanConfig((await localConfigService.read(configKey: reloaded.configEnum))!);
    expect(reloaded.readFilter.value, HistoryReadFilter.unread);
    expect(reloaded.favoriteAliases, {'0': '待读'});
    expect(reloaded.historySearch.value.minimumRating, 4);
    expect(reloaded.historySearch.value.includeFavorited, false);
    expect(reloaded.favoriteSortByTitle.value, true);

    reloaded.applyBeanConfig('{"readFilter":"read","favoriteAliases":{"0":"Old backup"}}');
    expect(reloaded.historySearch.value.includeFavorited, true);
    expect(reloaded.favoriteSortByTitle.value, false);
  });

  test('history filters combine before pagination and only exclude the current account’s favorites', () async {
    for (final gallery in [_gallery(1, 'A'), _gallery(2, 'B'), _gallery(3, 'C', category: 'Misc'), _gallery(4, 'D', torrents: null)]) {
      await historyService.record(gallery);
      await readProgressService.updateReadProgress(gallery.galleryUrl.gid.toString(), 0);
    }
    await favoriteGalleryService.recordChange(100, 1, 0);
    await favoriteGalleryService.recordChange(200, 2, 1);
    final search = SearchConfig(
      searchType: SearchType.history,
      includeMisc: false,
      onlySearchExpungedGalleries: true,
      onlyShowGalleriesWithTorrents: true,
      pageAtLeast: 20,
      pageAtMost: 20,
      minimumRating: 4,
      includeFavorited: false,
    );
    final rows = await GalleryHistoryDao.selectByPageIndex(0, 1, filter: HistoryReadFilter.read, search: search, account: 100);
    expect(rows.map((row) => row.gid), [2]);
    expect(await GalleryHistoryDao.selectTotalCount(filter: HistoryReadFilter.read, search: search, account: 100), 1);
    final otherAccount = await historyService.getFilteredPage(0, filter: HistoryReadFilter.read, search: search, account: 200);
    expect(otherAccount.galleries.map((gallery) => gallery.galleryUrl.gid), [1]);

    search.includeFavorited = true;
    final all = await historyService.getFilteredPage(0, filter: HistoryReadFilter.read, search: search, account: 100);
    expect(all.galleries.map((gallery) => gallery.galleryUrl.gid), unorderedEquals([1, 2]));
    expect(all.favoriteFolders, {1: 0});
    await favoriteGalleryService.recordChange(100, 1, null);
    expect(await GalleryHistoryDao.selectFavoriteFolders(100, [1, 2]), isEmpty);
  });

  test('title sorting combines all pages and syncing replaces only the selected account', () async {
    final first = galleryHistoryModel2Gallery(_gallery(1, 'Zebra'))..favoriteTagIndex = 0;
    final second = galleryHistoryModel2Gallery(_gallery(2, 'alpha'))..favoriteTagIndex = 2;
    final third = galleryHistoryModel2Gallery(_gallery(3, 'Alpha'));
    final favorites = _PagedFavorites([
      GalleryPageInfo(galleries: [first, third], nextGid: '3'),
      GalleryPageInfo(galleries: [second, first]),
    ]);
    final sorted = await favorites.loadByTitle(SearchConfig(searchType: SearchType.favorite), 100);
    expect(sorted.galleries.map((gallery) => gallery.gid), [2, 3, 1]);
    expect(sorted.nextGid, isNull);

    await favorites.recordChange(100, 4, 1);
    await favorites.recordChange(200, 4, 2);
    await favorites.sync(100);
    expect(await GalleryHistoryDao.selectFavoriteFolders(100, [1, 2, 3, 4]), {1: 0, 2: 2, 3: FavoriteGalleryService.unknownFolder});
    expect(await GalleryHistoryDao.selectFavoriteFolders(200, [4]), {4: 2});
  });
}
