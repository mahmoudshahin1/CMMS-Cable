const Map<String, String> enRedesignAssetsStrings = {
  // Concept C redesign strings (assets).

  // Machine status (shared pills / cards)
  'c_status_running': 'Running',
  'c_status_idle': 'Idle',
  'c_status_stopped': 'Stopped',
  'c_status_repair': 'Under repair',
  'c_status_offline': 'Offline',

  // Plant floor
  'pf_title': 'Plant Floor',
  'pf_stat_running': 'Running',
  'pf_stat_idle': 'Idle',
  'pf_stat_stopped': 'Stopped',
  'pf_stat_repair': 'Repair',
  'pf_all': 'All',
  'pf_quick_report': 'Quick breakdown report',
  'pf_report_issue': 'Report issue',
  'pf_view_downtime': 'View downtime',

  // Analytics
  'an_title': 'OEE Analytics',
  'an_overall_oee': 'Overall OEE',
  'an_basis_actual': 'Performance based on logged actual speed',
  'an_basis_mixed':
      'Performance: {actual} of {total} machines on actual speed, the rest on design speed',
  'an_basis_design': 'Performance based on design speed (no actual readings)',
  'an_performance_note_design':
      'Performance is estimated from design speed. Log actual speed from the machine scan screen.',
  'an_performance_note_actual': 'Performance is calculated from logged actual speed',
  'an_min_short': '{val} min',
  'an_hour_short': '{val} h',
  'an_scrap': 'Scrap',
  'an_scrap_est': 'Scrap (est.)',
  'an_reliability_baseline':
      'Not enough completed work orders, MTTR / MTBF are estimates',
  'an_downtime_reasons': 'Downtime reasons',
  'an_downtime_baseline': 'No downtime logged, the figures shown are estimates',
  'an_dept_compare': 'Department comparison',
  'an_production_summary': 'Production summary',
  'an_prod_output': 'Output',
  'an_total_downtime': 'Total downtime',
  'an_scrap_rate': 'Scrap',
  'an_parts_cost': 'Parts cost',

  // QR scanner
  'qs_title': 'Scan Machine',
  'qs_manual_hint': 'Enter code manually...',
  'qs_last_scanned': 'Last scanned',
  'qs_no_scan_yet': 'No machine scanned yet',
  'qs_report_breakdown': 'Report breakdown',
  'qs_maint_log': 'Maintenance log',
  'qs_maint_today': 'Serviced today',
  'qs_maint_ago': 'Serviced {n} days ago',

  // Downtime report sheet
  'ds_title': 'Log downtime',
  'ds_starts_now': 'Starts now',
  'ds_category': 'Downtime category',
  'ds_quick_reasons': 'Quick reasons',
  'ds_desc_hint': 'Describe the cause (optional)...',
  'ds_urgent': 'Request urgent maintenance',
  'ds_detailed_wo': 'Detailed repair request',
  'ds_confirm': 'Confirm downtime',
  'ds_r_wire_break': 'Wire break',
  'ds_r_temp_high': 'Crosshead temp high',
  'ds_r_overload': 'Motor overload trip',
  'ds_r_material': 'Material shortage',
  'ds_r_pressure': 'Pressure drop',
  'ds_r_belt_slip': 'Belt slip',
  'ds_r_voltage': 'Power voltage dip',

  // Scanned machine sheet
  'sm_speed': 'Current speed',
  'sm_speed_value': '{val} m/min',
  'sm_last_maint': 'Last service',
  'sm_open_orders': 'Open orders',
  'sm_days': '{n} d',
  'sm_today': 'Today',
  'sm_log_downtime': 'Log downtime',
  'sm_update_production': 'Update speed & output',

  // Production / speed update form
  'pu_title': 'Update speed & output',
  'pu_speed': 'Current speed (m/min)',
  'pu_meters': 'Meters produced since last entry',
  'pu_notes_hint': 'Notes (optional)...',
  'pu_invalid': 'Enter a valid speed and a non-negative meter count',
  'pu_saved_snack': 'Speed and output recorded',
  'pu_failed_snack': 'Could not save the reading',
  'pu_local_note':
      'The reading is stored on this device and used for performance / OEE.',
  'pu_save': 'Save reading',
};
