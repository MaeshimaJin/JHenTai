/// Compare the upstream numeric versions, ignoring local suffixes and build numbers.
int compareVersion(String a, String b) {
  final suffix = RegExp(r'[-+]');
  final numberA = a.replaceFirst('v', '').split(suffix).first.split('.');
  final numberB = b.replaceFirst('v', '').split(suffix).first.split('.');

  if (numberA.length != numberB.length) {
    return 0;
  }

  for (int i = 0; i < numberA.length; i++) {
    int a = int.parse(numberA[i]);
    int b = int.parse(numberB[i]);
    if (a > b) {
      return 1;
    } else if (a < b) {
      return -1;
    }
  }

  return 0;
}
