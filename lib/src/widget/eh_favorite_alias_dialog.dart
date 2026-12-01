import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../setting/favorite_setting.dart';
import '../setting/history_and_favorite_setting.dart';
import '../utils/route_util.dart';

class EHFavoriteAliasDialog extends StatefulWidget {
  const EHFavoriteAliasDialog({super.key});

  @override
  State<EHFavoriteAliasDialog> createState() => _EHFavoriteAliasDialogState();
}

class _EHFavoriteAliasDialogState extends State<EHFavoriteAliasDialog> {
  final aliases = Map.of(historyAndFavoriteSetting.favoriteAliases);

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('favoriteAliases'.tr),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('favoriteAliasesHint'.tr),
          for (var i = 0; i < favoriteSetting.favoriteTagNames.length; i++)
            TextFormField(
              initialValue: aliases[i.toString()],
              decoration: InputDecoration(
                labelText: favoriteSetting.favoriteTagNames[i],
              ),
              onChanged: (value) => aliases[i.toString()] = value,
            ),
        ],
      ),
      actions: [
        TextButton(onPressed: backRoute, child: Text('cancel'.tr)),
        TextButton(onPressed: () => backRoute(result: aliases), child: Text('OK'.tr)),
      ],
    );
  }
}
