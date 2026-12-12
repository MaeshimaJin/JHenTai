import 'dart:async';
import 'dart:convert';
import 'dart:ffi';
import 'dart:io';

import 'package:flutter/material.dart';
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
import 'package:jhentai/src/pages/history/history_page_logic.dart';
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
import 'package:jhentai/src/setting/user_setting.dart';
import 'package:jhentai/src/utils/convert_util.dart';
import 'package:jhentai/src/widget/eh_gallery_status.dart';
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

class _DelayedFavorites extends FavoriteGalleryService {
  final result = Completer<GalleryPageInfo>();

  @override
  Stream<GalleryPageInfo> pages(SearchConfig search, int account) => Stream.fromFuture(result.future);
}

GalleryHistoryModel _gallery(int gid, String title, {String category = 'Manga'}) {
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
    isExpunged: false,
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
    await GalleryHistoryDao.replaceHistory(const GalleryHistoryV2Data(gid: 8, jsonBody: '{}', lastReadTime: '2026-01-01'));
    await readProgressService.updateReadProgress('8', 3);
    await historyAndFavoriteSetting.setHistoryFilters(
      HistoryReadFilter.unread,
      SearchConfig(searchType: SearchType.history, includeFavorited: false, includeMisc: false),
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
    expect(reloaded.historySearch.value.includeMisc, false);
    expect(reloaded.historySearch.value.includeFavorited, false);
    expect(reloaded.favoriteSortByTitle.value, true);

    reloaded.applyBeanConfig('{"readFilter":"read","favoriteAliases":{"0":"Old backup"}}');
    expect(reloaded.historySearch.value.includeFavorited, true);
    expect(reloaded.favoriteSortByTitle.value, false);
  });

  test('history ignores removed filters and only excludes the current account’s favorites', () async {
    for (final gallery in [_gallery(1, 'A'), _gallery(2, 'B'), _gallery(3, 'C', category: 'Misc')]) {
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
      pageAtLeast: 40,
      pageAtMost: 50,
      minimumRating: 5,
      includeFavorited: false,
    );
    final rows = await GalleryHistoryDao.selectByPageIndex(0, 1, filter: HistoryReadFilter.read, search: search, account: 100);
    expect(rows.map((row) => row.gid), [2]);
    expect(await GalleryHistoryDao.selectTotalCount(filter: HistoryReadFilter.read, search: search, account: 100), 1);
    final otherPages = await historyService.getFilteredPages(filter: HistoryReadFilter.read, search: search, account: 200);
    final otherAccount = await otherPages.getPage(0);
    expect(otherAccount.galleries.map((gallery) => gallery.galleryUrl.gid), [1]);

    search.includeFavorited = true;
    final pages = await historyService.getFilteredPages(filter: HistoryReadFilter.read, search: search, account: 100);
    final all = await pages.getPage(0);
    expect(all.galleries.map((gallery) => gallery.galleryUrl.gid), unorderedEquals([1, 2]));
    expect(all.favoriteFolders, {1: 0});
    await favoriteGalleryService.recordChange(100, 1, null);
    expect(await GalleryHistoryDao.selectFavoriteFolders(100, [1, 2]), isEmpty);
  });

  test('title sorting combines all pages and syncing replaces only the selected account', () async {
    final first = galleryHistoryModel2Gallery(_gallery(1, 'Zebra'))..setFavorite(0, null);
    final second = galleryHistoryModel2Gallery(_gallery(2, 'alpha'))..setFavorite(2, null);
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

  test('changes made while a sync is in flight win over the downloaded folders', () async {
    final favorites = _DelayedFavorites();
    final sync = favorites.sync(100);
    await favorites.recordChange(100, 1, 2);
    await favorites.recordChange(100, 2, null);
    final event = favorites.changes.first;
    favorites.result.complete(GalleryPageInfo(galleries: [
      galleryHistoryModel2Gallery(_gallery(1, 'Moved'))..setFavorite(1, null),
      galleryHistoryModel2Gallery(_gallery(2, 'Removed'))..setFavorite(1, null),
    ]));
    await sync;
    expect((await event).folders, {1: 2});
    expect(await GalleryHistoryDao.selectFavoriteFolders(100, [1, 2]), {1: 2});
  });

  testWidgets('sync during a drag and reading or favoriting on page two preserve the list until refresh', (tester) async {
    late _DelayedFavorites favorites;
    late HistoryPageLogic logic;
    await tester.runAsync(() async {
      await GalleryHistoryDao.batchReplaceHistory([
        for (var id = 1; id <= 205; id++)
          GalleryHistoryV2Data(gid: id, jsonBody: jsonEncode(_gallery(id, 'Book $id')), lastReadTime: '2026-01-01'),
      ]);
      userSetting.ipbMemberId.value = 100;
      historyAndFavoriteSetting.readFilter.value = HistoryReadFilter.unread;
      historyAndFavoriteSetting.historySearch.value = SearchConfig(searchType: SearchType.history, includeFavorited: false);
      favorites = _DelayedFavorites();
      logic = HistoryPageLogic(favorites: favorites);
      await logic.onInit();
      await logic.loadMore(); // Wait for the initial load started in onInit.
      await logic.loadMore();
      await readProgressService.getStoredReadProgress(logic.state.galleries[125].gid);
    });
    addTearDown(() {
      logic.onClose();
      userSetting.ipbMemberId.value = null;
      historyAndFavoriteSetting.readFilter.value = HistoryReadFilter.all;
      historyAndFavoriteSetting.historySearch.value = SearchConfig(searchType: SearchType.history);
    });

    final state = logic.state;
    final key = state.galleryCollectionKey;
    final original = state.galleries;
    expect(original, hasLength(200));
    expect(logic.syncingFavorites.value, isTrue);
    var refreshes = 0;
    logic.addListener(() => refreshes++);
    await tester.pumpWidget(MaterialApp(
      home: ListView.builder(
        key: key,
        controller: state.scrollController,
        itemExtent: 60,
        itemCount: original.length,
        itemBuilder: (_, i) => Row(children: [
          if (i == 125) EHGalleryReadingProgress(gallery: original[i]),
          EHGalleryFavoriteIcon(gallery: original[i]),
        ]),
      ),
    ));
    state.scrollController.jumpTo(120 * 60);
    await tester.pump();
    final drag = await tester.startGesture(const Offset(300, 400));
    await drag.moveBy(const Offset(0, -80));
    await tester.pump();
    final offset = state.scrollController.offset;
    final target = original[124];
    expect(find.byIcon(Icons.favorite), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsNothing);

    await tester.runAsync(() async {
      final synced = favorites.changes.first;
      final remote = target.copyWith(favoriteTagIndex: 3);
      favorites.result.complete(GalleryPageInfo(galleries: [remote]));
      await synced;
    });
    await tester.pump();
    expect(find.byIcon(Icons.favorite), findsOneWidget);
    expect(state.scrollController.offset, offset);
    await drag.moveBy(const Offset(0, -40));
    await tester.pump();
    expect(state.scrollController.offset, greaterThan(offset));
    await drag.cancel();
    await tester.pumpAndSettle();
    final settled = state.scrollController.offset;

    await tester.runAsync(() async {
      await favorites.recordChange(100, target.gid, null);
      await favorites.recordChange(200, target.gid, 1);
    });
    await tester.pump();
    expect(find.byIcon(Icons.favorite), findsNothing);
    await tester.runAsync(() async {
      await historyService.record(_gallery(target.gid, target.title));
      await favorites.recordChange(100, target.gid, 2);
      await readProgressService.updateReadProgress(original[125].gid.toString(), 19);
    });
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.favorite), findsOneWidget);
    expect(tester.widget<CircularProgressIndicator>(find.byType(CircularProgressIndicator)).value, 1);
    expect(state.scrollController.offset, settled);
    expect(state.galleryCollectionKey, same(key));
    expect(state.galleries, same(original));
    expect(state.nextPageIndexToLoad, 2);
    expect(refreshes, 0);

    await tester.runAsync(() async {
      await logic.loadMore();
      expect(state.galleries.map((g) => g.gid), List.generate(205, (i) => 205 - i));
      await historyService.record(_gallery(1, 'Book 1'));
      await logic.handlePullDown();
      expect(state.galleries.first.gid, 1);
      await logic.loadMore();
      expect(state.galleries.map((g) => g.gid), isNot(contains(target.gid)));
      expect(state.galleries.map((g) => g.gid), isNot(contains(original[125].gid)));
    });
    await tester.pumpWidget(const SizedBox.shrink());
  });
}
