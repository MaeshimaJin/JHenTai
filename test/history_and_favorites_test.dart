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
import 'package:jhentai/src/service/cloud_service.dart';
import 'package:jhentai/src/service/history_service.dart';
import 'package:jhentai/src/service/isolate_service.dart';
import 'package:jhentai/src/service/local_config_service.dart';
import 'package:jhentai/src/service/log.dart';
import 'package:jhentai/src/service/path_service.dart';
import 'package:jhentai/src/service/read_progress_service.dart';
import 'package:jhentai/src/setting/favorite_setting.dart';
import 'package:jhentai/src/setting/history_and_favorite_setting.dart';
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
    await historyAndFavoriteSetting.setReadFilter(HistoryReadFilter.unread);
    await historyAndFavoriteSetting.setFavoriteAliases({'0': '  待读  ', '2': '  '});
    final backup = jsonEncode([
      for (final type in [CloudConfigTypeEnum.history, CloudConfigTypeEnum.readIndexRecord, CloudConfigTypeEnum.historyAndFavorites])
        await cloudConfigService.getLocalConfig(type),
    ]);

    await GalleryHistoryDao.deleteAllHistory();
    await readProgressService.deleteReadProgress('8');
    await historyAndFavoriteSetting.setReadFilter(HistoryReadFilter.all);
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
  });
}
