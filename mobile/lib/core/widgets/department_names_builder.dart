import 'package:flutter/material.dart';

import '../departments/department_catalog.dart';

/// Rebuilds when department names arrive or change. Right after the first
/// sign-in the names are still on their way and only codes are known.
class DepartmentNamesBuilder extends StatelessWidget {
  final WidgetBuilder builder;
  const DepartmentNamesBuilder({super.key, required this.builder});

  @override
  Widget build(BuildContext context) {
    final listenable = DepartmentCatalog.listenable();
    if (listenable == null) return builder(context);
    return ValueListenableBuilder(
      valueListenable: listenable,
      builder: (context, _, __) => builder(context),
    );
  }
}
