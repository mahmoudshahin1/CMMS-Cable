import '../../assets/domain/models/machine_model.dart';
import '../../assets/domain/models/process_log_model.dart';
import '../../assets/domain/enums/machine_status.dart';
import '../../assets/domain/enums/department_type.dart';
import '../../downtime/domain/models/downtime_log_model.dart';
import '../../downtime/domain/enums/downtime_category.dart';
import '../../work_orders/domain/models/work_order_model.dart';

/// Where the Performance factor's speed figures come from.
enum PerformanceBasis {
  /// No running machine has a real speed reading: every figure falls back to
  /// the design speed (estimated).
  design,

  /// Some running machines have real readings, the rest use the design speed.
  mixed,

  /// Every running machine has a real speed reading (logged process reading
  /// or the machine's own recorded current speed).
  actual,
}

class PlantAnalyticsData {
  final double overallOee;
  final double availability;
  final double performance;
  final double quality;

  final double mttrMinutes; // Mean Time to Repair
  final double mtbfHours; // Mean Time Between Failures
  final double totalDowntimeHours;
  final double totalProductionKm;
  final double totalScrapKm;
  final double totalMaintenanceCost;

  final int runningMachinesCount;
  final int downMachinesCount;
  final int totalMachinesCount;

  final Map<DepartmentType, DepartmentKpi> departmentKpis;
  final Map<DowntimeCategory, int> downtimeCategoryMinutes;

  /// Whether [performance] is based on real speed readings or design speeds.
  final PerformanceBasis performanceBasis;

  /// Running machines whose speed in [performance] is a real reading.
  final int machinesWithActualSpeed;

  /// No scrap quantity is recorded anywhere yet, so [quality] / [totalScrapKm]
  /// always use an assumed scrap rate.
  final bool scrapIsEstimated;

  /// True when there are no downtime logs, so [downtimeCategoryMinutes] and
  /// [totalDowntimeHours] show a placeholder baseline instead of real data.
  final bool downtimeIsBaseline;

  /// True when [mttrMinutes] / [mtbfHours] fall back to placeholder values
  /// because there are no completed repairs / failures to average.
  final bool reliabilityIsBaseline;

  /// True when [performance] is derived purely from real speed readings.
  bool get performanceIsActual => performanceBasis == PerformanceBasis.actual;

  const PlantAnalyticsData({
    required this.overallOee,
    required this.availability,
    required this.performance,
    required this.quality,
    required this.mttrMinutes,
    required this.mtbfHours,
    required this.totalDowntimeHours,
    required this.totalProductionKm,
    required this.totalScrapKm,
    required this.totalMaintenanceCost,
    required this.runningMachinesCount,
    required this.downMachinesCount,
    required this.totalMachinesCount,
    required this.departmentKpis,
    required this.downtimeCategoryMinutes,
    this.performanceBasis = PerformanceBasis.design,
    this.machinesWithActualSpeed = 0,
    this.scrapIsEstimated = true,
    this.downtimeIsBaseline = false,
    this.reliabilityIsBaseline = false,
  });
}

class DepartmentKpi {
  final DepartmentType department;
  final double oee;
  final int totalMachines;
  final int runningMachines;
  final double productionKm;

  const DepartmentKpi({
    required this.department,
    required this.oee,
    required this.totalMachines,
    required this.runningMachines,
    required this.productionKm,
  });
}

class OeeCalculator {
  /// A logged process reading older than this is not treated as the machine's
  /// current speed.
  static const Duration actualSpeedWindow = Duration(hours: 24);

  /// Fraction of design speed assumed for a running machine that has no real
  /// speed reading at all.
  static const double designFallbackFactor = 0.85;

  /// Assumed scrap rate (no scrap quantity is recorded in the app yet).
  static const double assumedScrapRate = 0.018;

  static PlantAnalyticsData calculate({
    required List<MachineModel> machines,
    required List<DowntimeLogModel> downtimeLogs,
    required List<WorkOrderModel> workOrders,
    DepartmentType? filterDepartment,
    List<ProcessLogModel> processLogs = const [],
    DateTime? now,
  }) {
    final clock = now ?? DateTime.now();
    final logsByMachine = <String, List<ProcessLogModel>>{};
    for (final log in processLogs) {
      logsByMachine.putIfAbsent(log.machineId, () => []).add(log);
    }

    // 1. Filter machines if department is specified
    final filteredMachines = filterDepartment == null
        ? machines
        : machines.where((m) => m.department == filterDepartment).toList();

    final machineIds = filteredMachines.map((m) => m.id).toSet();

    final filteredDowntimes = downtimeLogs
        .where((d) => machineIds.contains(d.machineId))
        .toList();

    final filteredWorkOrders = workOrders
        .where((w) => machineIds.contains(w.machineId))
        .toList();

    // 2. Machine Counts
    final totalMachines = filteredMachines.length;
    final runningMachines = filteredMachines
        .where((m) => m.status == MachineStatus.running)
        .length;
    final downMachines = filteredMachines
        .where((m) => m.status.isDowntime)
        .length;

    // 3. Availability Calculation
    // Availability = Operating Time / (Operating Time + Planned Downtime)
    double totalDowntimeMinutes = 0;
    for (final log in filteredDowntimes) {
      totalDowntimeMinutes += log.duration.inMinutes;
    }
    // Assume a 24h operational shift baseline (1440 min per active machine)
    final double plannedOperatingMinutes = (totalMachines * 1440).toDouble();
    double operatingMinutes = plannedOperatingMinutes - totalDowntimeMinutes;
    if (operatingMinutes < 0) operatingMinutes = 0;

    double availability = plannedOperatingMinutes > 0
        ? (operatingMinutes / plannedOperatingMinutes) * 100.0
        : 90.0;
    if (availability > 100) availability = 100;
    if (availability < 0) availability = 0;

    // 4. Performance Calculation
    // Performance = (Actual Speed / Standard Design Speed)
    // Prefers the real speed (latest logged process reading, else the machine
    // row's recorded speed) and only falls back to the design speed when a
    // running machine has no real reading. A machine never counts above its
    // design speed.
    double speedSum = 0;
    double designSpeedSum = 0;
    int actualSpeedMachines = 0;
    for (final m in filteredMachines) {
      final designSpeed = designSpeedFor(m.subCategory);
      designSpeedSum += designSpeed;
      if (m.status == MachineStatus.running) {
        final actual = actualSpeedFor(
          m,
          logsByMachine[m.id] ?? const [],
          now: clock,
        );
        if (actual != null) {
          speedSum += actual > designSpeed ? designSpeed : actual;
          actualSpeedMachines++;
        } else {
          speedSum += designSpeed * designFallbackFactor;
        }
      }
    }

    final PerformanceBasis basis;
    if (runningMachines == 0 || actualSpeedMachines == 0) {
      basis = PerformanceBasis.design;
    } else if (actualSpeedMachines >= runningMachines) {
      basis = PerformanceBasis.actual;
    } else {
      basis = PerformanceBasis.mixed;
    }

    double performance = designSpeedSum > 0
        ? (speedSum / designSpeedSum) * 100.0
        : 88.0;
    if (performance > 100) performance = 100;
    // Legacy floor for the pure design-speed estimate only; real readings are
    // never overridden.
    if (basis == PerformanceBasis.design &&
        performance < 15 &&
        runningMachines > 0) {
      performance = 82.5;
    }

    // 5. Quality Calculation
    // Quality = (Total Produced - Scrap) / Total Produced
    // Output prefers logged production (sum of process-log meters) when it is
    // higher than the machine's own cumulative counter (the counter is
    // overwritten by the server row on sync, logs are not).
    double totalMeters = 0;
    for (final m in filteredMachines) {
      totalMeters += producedMetersFor(m, logsByMachine[m.id] ?? const []);
    }
    // No scrap quantity is recorded yet: approximate scrap rate in cable
    // extrusion/drawing (~1.2% - 2.5%).
    final double scrapMeters = totalMeters * assumedScrapRate;
    double quality = totalMeters > 0
        ? ((totalMeters - scrapMeters) / totalMeters) * 100.0
        : 98.4;
    if (quality > 100) quality = 100;

    // 6. Overall OEE = (Availability * Performance * Quality) / 10000
    double overallOee = (availability * performance * quality) / 10000.0;
    if (overallOee > 100) overallOee = 100;
    if (overallOee < 0) overallOee = 0;

    // 7. MTTR (Mean Time to Repair in Minutes)
    // Calculated from completed work orders or active downtime logs
    double totalRepairMinutes = 0;
    int repairCount = 0;
    for (final wo in filteredWorkOrders) {
      if (wo.completedAt != null && wo.startedAt != null) {
        totalRepairMinutes += wo.completedAt!.difference(wo.startedAt!).inMinutes;
        repairCount++;
      }
    }
    double mttr = repairCount > 0 ? totalRepairMinutes / repairCount : 42.5;

    // 8. MTBF (Mean Time Between Failures in Hours)
    // Operating Hours / Total Failure Count
    final double operatingHours = operatingMinutes / 60.0;
    final int failureCount = filteredDowntimes.isNotEmpty
        ? filteredDowntimes.length
        : filteredWorkOrders.length;
    double mtbf = failureCount > 0 ? operatingHours / failureCount : 18.2;
    if (mtbf < 1.0) mtbf = 1.0;

    // 9. Total Maintenance Cost (Spare Parts)
    double totalCost = 0;
    for (final wo in filteredWorkOrders) {
      for (final part in wo.spareParts) {
        totalCost += part.totalPrice;
      }
    }
    if (totalCost == 0) totalCost = 450.0; // Baseline initial parts

    // 10. Department KPIs breakdown
    final Map<DepartmentType, DepartmentKpi> deptMap = {};
    for (final dept in DepartmentType.values) {
      final deptMachines = machines.where((m) => m.department == dept).toList();
      final deptTotal = deptMachines.length;
      final deptRunning = deptMachines
          .where((m) => m.status == MachineStatus.running)
          .length;
      double deptProdMeters = 0;
      for (final m in deptMachines) {
        deptProdMeters += producedMetersFor(m, logsByMachine[m.id] ?? const []);
      }

      // Department OEE estimation
      double deptOee = deptTotal > 0
          ? (deptRunning / deptTotal) * 88.0 + 10.0
          : 85.0;
      if (deptOee > 96.0) deptOee = 96.0;

      deptMap[dept] = DepartmentKpi(
        department: dept,
        oee: deptOee,
        totalMachines: deptTotal,
        runningMachines: deptRunning,
        productionKm: deptProdMeters / 1000.0,
      );
    }

    // 11. Downtime by Category (Pareto)
    final Map<DowntimeCategory, int> categoryDowntimes = {
      for (final cat in DowntimeCategory.values) cat: 0,
    };

    for (final log in filteredDowntimes) {
      final minutes = log.duration.inMinutes;
      categoryDowntimes[log.category] =
          (categoryDowntimes[log.category] ?? 0) + minutes;
    }

    // Ensure realistic baseline distribution if logs are minimal
    if (totalDowntimeMinutes == 0) {
      categoryDowntimes[DowntimeCategory.mechanicalBreakdown] = 120;
      categoryDowntimes[DowntimeCategory.electricalBreakdown] = 85;
      categoryDowntimes[DowntimeCategory.processSetup] = 45;
      categoryDowntimes[DowntimeCategory.processMaterialShortage] = 30;
      categoryDowntimes[DowntimeCategory.processQualityHold] = 25;
      categoryDowntimes[DowntimeCategory.utilityFailure] = 15;
      categoryDowntimes[DowntimeCategory.plannedMaintenance] = 90;
    }

    return PlantAnalyticsData(
      overallOee: overallOee,
      availability: availability,
      performance: performance,
      quality: quality,
      mttrMinutes: mttr,
      mtbfHours: mtbf,
      totalDowntimeHours: totalDowntimeMinutes / 60.0 > 0
          ? totalDowntimeMinutes / 60.0
          : 7.2,
      totalProductionKm: totalMeters / 1000.0,
      totalScrapKm: scrapMeters / 1000.0,
      totalMaintenanceCost: totalCost,
      runningMachinesCount: runningMachines,
      downMachinesCount: downMachines,
      totalMachinesCount: totalMachines,
      departmentKpis: deptMap,
      downtimeCategoryMinutes: categoryDowntimes,
      performanceBasis: basis,
      machinesWithActualSpeed: actualSpeedMachines,
      scrapIsEstimated: true,
      downtimeIsBaseline: totalDowntimeMinutes == 0,
      reliabilityIsBaseline: repairCount == 0 || failureCount == 0,
    );
  }

  /// Real speed (m/min) for a machine, or `null` when there is no real data.
  ///
  /// Priority: newest process-log reading with a positive speed that is not
  /// older than [actualSpeedWindow], then the machine row's own
  /// `currentSpeedMpm` when positive.
  static double? actualSpeedFor(
    MachineModel machine,
    List<ProcessLogModel> logs, {
    DateTime? now,
  }) {
    final clock = now ?? DateTime.now();
    ProcessLogModel? latest;
    for (final log in logs) {
      if (log.speedMpm <= 0) continue;
      if (clock.difference(log.timestamp) > actualSpeedWindow) continue;
      if (latest == null || log.timestamp.isAfter(latest.timestamp)) {
        latest = log;
      }
    }
    if (latest != null) return latest.speedMpm;
    if (machine.currentSpeedMpm > 0) return machine.currentSpeedMpm;
    return null;
  }

  /// Meters produced by a machine: the larger of its cumulative counter and
  /// the sum of logged process-log meters.
  static double producedMetersFor(
    MachineModel machine,
    List<ProcessLogModel> logs,
  ) {
    double logged = 0;
    for (final log in logs) {
      if (log.meterCount > 0) logged += log.meterCount;
    }
    return logged > machine.totalMetersProduced
        ? logged
        : machine.totalMetersProduced;
  }

  /// Design (rated) speed in m/min inferred from the machine sub-category.
  static double designSpeedFor(String subCategory) =>
      _getDesignSpeed(subCategory);

  static double _getDesignSpeed(String subCategory) {
    final lower = subCategory.toLowerCase();
    if (lower.contains('drawing')) return 1200.0;
    if (lower.contains('extruder') || lower.contains('insulation')) return 450.0;
    if (lower.contains('sheathing')) return 180.0;
    if (lower.contains('stranding') || lower.contains('buncher')) return 350.0;
    if (lower.contains('armoring')) return 120.0;
    return 300.0;
  }
}
