import 'package:flutter/material.dart';
import '../../../../../core/design/cmms_colors.dart';

import '../../../domain/enums/work_order_status.dart';

/// Helper to get badge colors for the 5-Step Handshake.
Color getHandshakeStatusColor(WorkOrderStatus status) {
  switch (status) {
    case WorkOrderStatus.open:
      return CmmsColors.light.danger;
    case WorkOrderStatus.assigned:
    case WorkOrderStatus.pendingParts:
      return CmmsColors.light.warning;
    case WorkOrderStatus.inProgress:
      return CmmsColors.light.brand;
    case WorkOrderStatus.completed:
      return CmmsColors.light.info;
    case WorkOrderStatus.verified:
      return const Color(0xFF6D28D9);
    case WorkOrderStatus.verifiedClosed:
      return CmmsColors.light.success;
  }
}
