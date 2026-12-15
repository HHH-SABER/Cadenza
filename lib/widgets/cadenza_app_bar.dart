import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/cupertino.dart';
import 'package:flutter/material.dart';

import '../layout/root_layout.dart';
import '../utils/app_name.dart';

class CadenzaAppBar extends StatelessWidget implements PreferredSizeWidget {
  const CadenzaAppBar({this.trailing, super.key});

  final Widget? trailing;
  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);

  @override
  Widget build(BuildContext context) {
    return CupertinoNavigationBar(
      backgroundColor: Theme.of(context).colorScheme.surface,
      leading: rootScaffoldKey.currentState?.hasDrawer ?? false
          ? IconButton(
              tooltip: 'menu.main_menu'.tr(),
              icon: const Icon(CupertinoIcons.bars),
              onPressed: () {
                rootScaffoldKey.currentState?.openDrawer();
              },
            )
          : null,
      middle: Text(appName),
      trailing: trailing,
    );
  }
}
