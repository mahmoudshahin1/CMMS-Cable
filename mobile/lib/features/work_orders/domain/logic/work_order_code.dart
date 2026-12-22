import '../models/work_order_model.dart';

/// `DT01-012`: machine code + order number on that machine. A report that has
/// not reached the server yet has no number, so it shows the machine alone.
String woNumber(WorkOrderModel wo, [String? machineCode]) =>
    wo.code ?? machineCode ?? wo.machineId;
