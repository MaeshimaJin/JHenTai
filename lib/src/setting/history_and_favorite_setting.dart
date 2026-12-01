import 'dart:convert';

import 'package:get/get.dart';

import '../enum/config_enum.dart';
import '../enum/history_read_filter.dart';
import '../model/search_config.dart';
import '../service/jh_service.dart';

final historyAndFavoriteSetting = HistoryAndFavoriteSetting();

class HistoryAndFavoriteSetting with JHLifeCircleBeanWithConfigStorage implements JHLifeCircleBean {
  final readFilter = HistoryReadFilter.all.obs;
  final favoriteAliases = <String, String>{}.obs;
  final historySearch = SearchConfig(searchType: SearchType.history).obs;
  final favoriteSortByTitle = false.obs;

  @override
  ConfigEnum get configEnum => ConfigEnum.historyAndFavoriteSetting;

  @override
  Future<void> doInitBean() async {}

  @override
  void doAfterBeanReady() {}

  @override
  String toConfigString() => jsonEncode({
        'readFilter': readFilter.value.name,
        'favoriteAliases': favoriteAliases,
        'historySearch': historySearch.value,
        'favoriteSortByTitle': favoriteSortByTitle.value,
      });

  @override
  void applyBeanConfig(String configString) {
    final config = jsonDecode(configString) as Map<String, dynamic>;
    final filter = HistoryReadFilter.values.byName(config['readFilter'] as String);
    final aliases = Map<String, String>.from(config['favoriteAliases'] as Map);
    final search = config['historySearch'] as Map<String, dynamic>?;
    historySearch.value = search == null ? SearchConfig(searchType: SearchType.history) : SearchConfig.fromJson(search);
    favoriteSortByTitle.value = config['favoriteSortByTitle'] as bool? ?? false;
    favoriteAliases.value = aliases;
    readFilter.value = filter;
  }

  Future<void> setHistoryFilters(HistoryReadFilter filter, SearchConfig search) async {
    readFilter.value = filter;
    historySearch.value = search;
    await saveBeanConfig();
  }

  Future<void> setFavoriteSortByTitle(bool byTitle) async {
    favoriteSortByTitle.value = byTitle;
    await saveBeanConfig();
  }

  Future<void> setFavoriteAliases(Map<String, String> aliases) async {
    favoriteAliases.value = {
      for (final entry in aliases.entries)
        if (entry.value.trim().isNotEmpty) entry.key: entry.value.trim()
    };
    await saveBeanConfig();
  }
}
