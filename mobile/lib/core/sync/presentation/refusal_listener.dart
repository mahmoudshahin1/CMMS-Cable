import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../features/work_orders/presentation/cubit/work_order_cubit.dart';
import '../../../features/work_orders/presentation/cubit/work_order_state.dart';
import '../../design/cmms_colors.dart';
import '../../localization/app_strings.dart';

/// The one place that tells the person their change was refused, on whatever
/// page they are now. Several refusals are shown one after the other.
class RefusalListener extends StatelessWidget {
  final Widget child;
  const RefusalListener({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return BlocListener<WorkOrderCubit, WorkOrderState>(
      listenWhen: (_, current) => current is WorkOrderError,
      listener: (context, state) {
        final error = state as WorkOrderError;
        final isAr = context.isArabic;
        final unsent = error.unsent;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            key: const Key('refusal_snack'),
            content: Text(error.text(isAr)),
            behavior: SnackBarBehavior.floating,
            backgroundColor: CmmsColors.of(context).danger,
            duration: Duration(seconds: unsent == null ? 5 : 10),
            action: unsent == null
                ? null
                : SnackBarAction(
                    label: isAr ? 'جرّب تاني' : 'Try again',
                    textColor: Colors.white,
                    onPressed: () =>
                        context.read<WorkOrderCubit>().sendAgain(unsent),
                  ),
          ),
        );
      },
      child: child,
    );
  }
}
