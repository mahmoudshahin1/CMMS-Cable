import 'package:flutter/material.dart';

import '../iso_icons.g.dart';

/// The machine a department works with.
IsoIcons isoForDepartment(String? code) => switch (code) {
      'drawing' => IsoIcons.drawing,
      'extrusion' || 'ccv' || 'tel_extrusion' => IsoIcons.extruder,
      'stranding' || 'tel_bunching' || 'tel_twisting' => IsoIcons.strander,
      'tapeArmour' || 'screening' => IsoIcons.armour,
      'tel_mica' => IsoIcons.tape,
      'assembly' || 'tel_rewinding' || 'tel_coiling' => IsoIcons.rewind,
      _ => IsoIcons.gear,
    };

/// What a report is about: its trade for a breakdown, its kind for the rest.
IsoIcons isoForOrder({required String type, String? breakdownType}) => switch ((type, breakdownType)) {
      ('preventive' || 'inspection', _) => IsoIcons.calendar,
      (_, 'mechanical') => IsoIcons.gear,
      (_, 'electrical') => IsoIcons.bolt,
      ('corrective', _) || (_, 'mechanical_electrical') => IsoIcons.wrench,
      _ => IsoIcons.alarm,
    };

/// The app's own drawing for a stock icon, so every tile speaks the same language.
IsoIcons? isoForIcon(IconData? icon) => _byIcon[icon];

final _byIcon = <IconData, IsoIcons>{
  for (final (icons, iso) in <(List<IconData>, IsoIcons)>[
    ([Icons.warning_amber_rounded, Icons.report_problem_outlined, Icons.warning_rounded, Icons.error_outline_rounded], IsoIcons.alarm),
    ([Icons.timer_outlined, Icons.schedule_rounded, Icons.timelapse_rounded, Icons.access_time_rounded, Icons.hourglass_top_rounded], IsoIcons.clock),
    ([Icons.build_circle_outlined, Icons.build_rounded, Icons.build_outlined, Icons.handyman_rounded], IsoIcons.wrench),
    ([Icons.check_circle_rounded, Icons.play_circle_outline_rounded, Icons.task_alt_rounded, Icons.check_circle_outline_rounded, Icons.check_circle_outline], IsoIcons.check),
    ([Icons.assignment_outlined, Icons.assignment_rounded, Icons.assignment_turned_in_rounded, Icons.description_outlined], IsoIcons.report),
    ([Icons.notifications_active_outlined, Icons.notifications_active_rounded, Icons.notifications_none_rounded], IsoIcons.bell),
    ([Icons.groups_rounded, Icons.groups_2_rounded, Icons.people_alt_rounded, Icons.person_rounded], IsoIcons.people),
    ([Icons.hardware_rounded], IsoIcons.hammer),
    ([Icons.precision_manufacturing_rounded, Icons.settings_rounded, Icons.settings_suggest_rounded, Icons.settings_outlined, Icons.autorenew_rounded], IsoIcons.gear),
    ([Icons.electric_bolt_rounded, Icons.bolt_rounded, Icons.electrical_services_rounded], IsoIcons.bolt),
    ([Icons.bar_chart_rounded, Icons.insights_rounded, Icons.trending_up_rounded], IsoIcons.chart),
    ([Icons.qr_code_scanner_rounded, Icons.qr_code_2_rounded], IsoIcons.scan),
    ([Icons.inventory_2_outlined, Icons.inventory_2_rounded], IsoIcons.parts),
    ([Icons.event_rounded, Icons.event_available_rounded, Icons.calendar_month_rounded], IsoIcons.calendar),
    ([Icons.factory_outlined, Icons.factory_rounded], IsoIcons.factory),
    ([Icons.local_shipping_rounded], IsoIcons.truck),
    ([Icons.ac_unit_rounded], IsoIcons.cooler),
    ([Icons.inbox_outlined, Icons.support_agent_rounded, Icons.chat_bubble_outline_rounded], IsoIcons.message),
    ([Icons.lock_person_rounded, Icons.lock_rounded], IsoIcons.lock),
    ([Icons.shopping_cart_rounded], IsoIcons.truck),
  ])
    for (final i in icons) i: iso,
};
