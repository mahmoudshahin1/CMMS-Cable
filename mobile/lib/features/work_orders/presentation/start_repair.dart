import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

import '../../../core/errors/friendly_error.dart';
import '../../../core/localization/app_strings.dart';
import '../../auth/domain/models/user_model.dart';
import '../data/specialty_tracks_service.dart';
import '../domain/enums/work_order_type.dart';
import '../domain/logic/repair_rights.dart';
import '../domain/models/work_order_model.dart';
import 'cubit/work_order_cubit.dart';

/// A maintenance lead begins the repair at once, without giving it out first.
/// With two trades on the order their own trade starts; whoever leads both starts both.
Future<bool> startRepairNow(BuildContext context, WorkOrderModel wo, UserModel user) async {
  final orders = context.read<WorkOrderCubit>();
  final messenger = ScaffoldMessenger.of(context);
  final isAr = context.isArabic;
  if (wo.type == WorkOrderType.breakdown) {
    try {
      final service = SpecialtyTracksService();
      final tracks = await service.fetchTracks(wo.id).timeout(const Duration(seconds: 6));
      if (tracks.length > 1) {
        for (final t in tracks) {
          if (leadsTrade(user, t.specialty) && (t.status == 'open' || t.status == 'assigned')) {
            await service.startTrack(wo.id, t.specialty);
          }
        }
        await orders.refreshOrder(wo.id);
        return true;
      }
    } on PostgrestException catch (e) {
      messenger.showSnackBar(SnackBar(content: Text(friendlyError(e, isAr))));
      return false;
    } catch (e) {
      // No connection: the order itself starts now and is sent later.
      debugPrint('startRepairNow: $e');
    }
  }
  return orders.selfAssignAndStart(wo.id, caller: user);
}
