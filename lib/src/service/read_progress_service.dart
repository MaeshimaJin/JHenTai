import 'package:get/get.dart';
import 'package:jhentai/src/enum/config_enum.dart';
import 'package:jhentai/src/extension/get_logic_extension.dart';
import 'package:jhentai/src/service/jh_service.dart';
import 'package:jhentai/src/service/local_config_service.dart';

ReadProgressService readProgressService = ReadProgressService();

class ReadProgressService extends GetxController with JHLifeCircleBeanErrorCatch implements JHLifeCircleBean {
  static const String readProgressUpdateId = 'readProgress';

  @override
  List<JHLifeCircleBean> get initDependencies => super.initDependencies..addAll([localConfigService]);

  /// A missing record and a saved first page both resume at zero, but only the latter is read.
  final Map<String, int?> _progressCache = {};
  final readStatusRevision = 0.obs;

  @override
  Future<void> doInitBean() async {
    Get.put(this, permanent: true);
  }

  @override
  Future<void> doAfterBeanReady() async {}

  /// Get read progress for a gallery with cache
  Future<int> getReadProgress(int gid) async => await getStoredReadProgress(gid) ?? 0;

  Future<int?> getStoredReadProgress(int gid) async {
    // Return from cache if available
    if (_progressCache.containsKey(gid.toString())) {
      return _progressCache[gid.toString()];
    }

    // Read from storage
    final data = await localConfigService.read(
      configKey: ConfigEnum.readIndexRecord,
      subConfigKey: gid.toString(),
    );

    final progress = int.tryParse(data ?? '');
    _progressCache.putIfAbsent(gid.toString(), () => progress);
    return _progressCache[gid.toString()];
  }

  /// Delete read progress for a gallery and notify listeners
  Future<void> deleteReadProgress(String recordKey) async {
    await localConfigService.delete(
      configKey: ConfigEnum.readIndexRecord,
      subConfigKey: recordKey,
    );
    _progressCache[recordKey] = null;
    updateSafely(['$readProgressUpdateId::$recordKey']);
    readStatusRevision.value++;
  }

  /// Update read progress and notify listeners
  Future<void> updateReadProgress(String recordKey, int index) async {
    final firstRecord = _progressCache[recordKey] == null;
    await localConfigService.write(
      configKey: ConfigEnum.readIndexRecord,
      subConfigKey: recordKey,
      value: index.toString(),
    );
    _progressCache[recordKey] = index;
    updateSafely(['$readProgressUpdateId::$recordKey']);
    if (firstRecord) {
      readStatusRevision.value++;
    }
  }

  void invalidateAfterImport() {
    final ids = _progressCache.keys.map((key) => '$readProgressUpdateId::$key').toList();
    _progressCache.clear();
    updateSafely(ids);
    readStatusRevision.value++;
  }
}
