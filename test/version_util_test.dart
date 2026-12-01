import 'package:flutter_test/flutter_test.dart';
import 'package:jhentai/src/utils/version_util.dart';

void main() {
  test('version checks compare the numeric version of a marked build', () {
    expect(compareVersion('v8.0.18-history-favorites+345', 'v8.0.18'), 0);
    expect(compareVersion('v8.0.18-history-favorites', 'v8.0.19'), -1);
  });
}
