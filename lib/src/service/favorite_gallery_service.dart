import 'dart:async';

import 'package:drift/drift.dart';

import '../database/database.dart';
import '../enum/config_enum.dart';
import '../model/gallery.dart';
import '../model/gallery_page.dart';
import '../model/search_config.dart';
import '../network/eh_request.dart';
import '../setting/user_setting.dart';
import '../utils/eh_spider_parser.dart';
import 'local_config_service.dart' show localConfigService;

final favoriteGalleryService = FavoriteGalleryService();

typedef FavoriteChange = ({int account, Map<int, int?> folders, bool replaceAll});

class FavoriteGalleryService {
  static const unknownFolder = -1;
  final _changes = StreamController<FavoriteChange>.broadcast();
  Stream<FavoriteChange> get changes => _changes.stream;
  final _changesDuringSync = <int, Map<int, int?>>{};

  static String storageKey(int account, int gid) => '$account:$gid';

  Stream<GalleryPageInfo> pages(SearchConfig search, int account) async* {
    final cursors = <String>{};
    String? next;
    do {
      if (userSetting.ipbMemberId.value != account) {
        throw StateError('Favorite account changed during loading');
      }
      final page = await ehRequest.requestGalleryPage(
        nextGid: next,
        searchConfig: search,
        parser: EHSpiderParser.favoritePage2GalleryPageInfo,
      );
      if (userSetting.ipbMemberId.value != account) {
        throw StateError('Favorite account changed during loading');
      }
      yield page;
      next = page.nextGid;
      if (next != null && !cursors.add(next)) {
        throw StateError('Favorite pagination repeated cursor $next');
      }
    } while (next != null);
  }

  Future<GalleryPageInfo> loadByTitle(SearchConfig search, int account) async {
    final galleries = <int, Gallery>{};
    GalleryPageInfo? firstPage;
    await for (final page in pages(search, account)) {
      firstPage ??= page;
      for (final gallery in page.galleries) {
        galleries.putIfAbsent(gallery.gid, () => gallery);
      }
    }
    final sorted = galleries.values.toList()
      ..sort((first, second) {
        final comparison = first.title.toLowerCase().compareTo(second.title.toLowerCase());
        return comparison == 0 ? first.gid.compareTo(second.gid) : comparison;
      });
    return GalleryPageInfo(galleries: sorted, favoriteSortOrder: FavoriteSortOrder.title, totalCount: firstPage?.totalCount);
  }

  Future<void> sync(int account) async {
    if (_changesDuringSync.containsKey(account)) {
      return;
    }
    final changes = _changesDuringSync[account] = {};
    try {
      final folders = <int, int>{};
      await for (final page in pages(SearchConfig(searchType: SearchType.favorite), account)) {
        for (final gallery in page.galleries) {
          folders[gallery.gid] = gallery.favoriteTagIndex ?? unknownFolder;
        }
      }

      final table = appDb.localConfig;
      await appDb.transaction(() async {
        for (final entry in changes.entries) {
          final folder = entry.value;
          if (folder == null) {
            folders.remove(entry.key);
          } else {
            folders[entry.key] = folder;
          }
        }
        await (appDb.delete(table)
              ..where((row) => row.configKey.equals(ConfigEnum.historyFavoriteStatus.key) & row.subConfigKey.like('$account:%')))
            .go();
        final now = DateTime.now().toString();
        await appDb.batch((batch) {
          batch.insertAll(
            table,
            folders.entries.map((entry) => LocalConfigCompanion.insert(
                  configKey: ConfigEnum.historyFavoriteStatus.key,
                  subConfigKey: storageKey(account, entry.key),
                  value: entry.value.toString(),
                  utime: now,
                )),
          );
        });
      });
      _changes.add((account: account, folders: folders, replaceAll: true));
    } finally {
      _changesDuringSync.remove(account);
    }
  }

  Future<void> recordChange(int account, int gid, int? folder) async {
    _changesDuringSync[account]?[gid] = folder;
    final key = storageKey(account, gid);
    if (folder == null) {
      await localConfigService.delete(configKey: ConfigEnum.historyFavoriteStatus, subConfigKey: key);
    } else {
      await localConfigService.write(configKey: ConfigEnum.historyFavoriteStatus, subConfigKey: key, value: folder.toString());
    }
    _changes.add((account: account, folders: {gid: folder}, replaceAll: false));
  }
}
