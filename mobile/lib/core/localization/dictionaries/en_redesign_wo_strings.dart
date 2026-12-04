const Map<String, String> enRedesignWoStrings = {
  // Concept C redesign strings (wo).

  // Status labels (short)
  'cwo_st_open': 'New',
  'cwo_st_assigned': 'Assigned',
  'cwo_st_inProgress': 'In repair',
  'cwo_st_pendingParts': 'Awaiting parts',
  'cwo_st_completed': 'Completed',
  'cwo_st_verified': 'Tested',
  'cwo_st_verifiedClosed': 'Closed',

  // Priority labels (short)
  'cwo_pr_low': 'Low',
  'cwo_pr_medium': 'Medium',
  'cwo_pr_high': 'High',
  'cwo_pr_critical': 'Critical',

  // Age
  'cwo_age_now': 'Just now',
  'cwo_age_min': '{n}m ago',
  'cwo_age_hour': '{n}h ago',
  'cwo_age_day': '{n}d ago',

  // List screen
  'cwo_stat_new': 'New',
  'cwo_stat_done': 'Done',
  'cwo_machine_fallback': 'Machine: {id}',
  'cwo_open_forms': 'OPEN FORMS',

  // Detail screen
  'cwo_priority_pill': '{p} priority',
  'cwo_downtime': 'Downtime',
  'cwo_repair_timer': 'Repair timer',
  'cwo_spare_parts_short': 'Spare parts',
  'cwo_step_report': 'Report',
  'cwo_step_triage': 'Triage',
  'cwo_step_repair': 'Repair',
  'cwo_step_fixed': 'Fixed',
  'cwo_step_test': 'Test run',
  'cwo_step_closed': 'Closed',
  'cwo_step_parts': 'Parts',
  'cwo_swipe_complete': 'Swipe to complete field repair',
  'cwo_swipe_done': 'Done!',
  'cwo_snack_repair_done':
      'Field repair completed! Order forwarded for Operator test run.',

  // Repair documentation
  'cwo_repair_doc': 'Repair documentation',
  'cwo_root_cause': 'Root cause',
  'cwo_actions_taken': 'Actions taken',
  'cwo_spare_parts': 'Spare parts consumed',
  'cwo_no_parts': 'No spare parts recorded for this work order.',
  'cwo_part_name_hint': 'Part name (e.g. O-Ring)',
  'cwo_qty_hint': 'Qty',
  'cwo_steps_title': 'STRUCTURED REPAIR STEPS',
  'cwo_steps_unit': 'steps',
  'cwo_no_steps': 'No structured repair steps recorded for this work order.',
  'cwo_step_action_hint': 'Step action (e.g. Replaced carbon brushes)',
  'cwo_step_part_hint': 'Part name (optional)',
  'cwo_part_prefix': 'Part:',
  'cwo_add': 'Add',
  'cwo_voice_fault_label': 'Fault Voice Note (Operator)',
  'cwo_voice_repair_label': 'Repair Remarks Audio (Technician)',
  'cwo_voice_fault_optional': 'Fault Voice Note (Optional)',
  'cwo_voice_record': 'Tap to Record Voice Note',

  // Handshake action card
  'cwo_handshake_title': '5-step maintenance handshake',
  'cwo_hs_assign_prompt':
      'Action required: triage the breakdown and dispatch an Electrical or Mechanical technician.',
  'cwo_hs_assign_btn': 'Assign technician',
  'cwo_hs_start_prompt':
      'Action required: accept the ticket and begin on-site diagnostic and repair.',
  'cwo_hs_start_btn': 'Start repair',
  'cwo_hs_starting': 'Starting repair...',
  'cwo_hs_rejected_title': 'Test run rejected — production feedback',
  'cwo_hs_complete_prompt':
      'Action required: record replaced spare parts and root cause, then complete the field repair.',
  'cwo_hs_complete_btn': 'Complete field repair',
  'cwo_hs_completing': 'Completing...',
  'cwo_hs_test_prompt':
      'Action required: perform a line test run with raw material and confirm the machine outcome.',
  'cwo_hs_outcome_fixed': 'Fixed',
  'cwo_hs_outcome_followup': 'Follow-up',
  'cwo_hs_outcome_notfixed': 'Not fixed',
  'cwo_hs_notes_label': 'Production feedback / rejection notes *',
  'cwo_hs_notes_hint_followup': 'Describe what still requires attention...',
  'cwo_hs_notes_hint_notfixed': 'State why the repair failed...',
  'cwo_hs_notes_required': 'Rejection notes are required for this outcome.',
  'cwo_hs_submitting': 'Submitting...',
  'cwo_hs_btn_fixed': 'Confirm test run',
  'cwo_hs_btn_followup': 'Needs follow-up',
  'cwo_hs_btn_notfixed': 'Reject: not fixed',
  'cwo_hs_close_prompt':
      'Action required: review MTTR duration and spare parts consumed, then officially close the ticket.',
  'cwo_hs_close_btn': 'Approve & close order',
  'cwo_hs_closing': 'Closing...',
  'cwo_wait_open':
      'Step 1 complete. Awaiting Maintenance Supervisor to dispatch a technician.',
  'cwo_wait_assigned':
      'Step 2 complete. Awaiting assigned Maintenance Technician to accept & start repair.',
  'cwo_wait_inProgress':
      'Step 3 in progress. Field repair and diagnostic underway by Technician.',
  'cwo_wait_pendingParts':
      'Waiting on spare parts delivery before repair can proceed.',
  'cwo_wait_completed':
      'Step 3 complete. Awaiting Line Operator to perform test run and confirm machine readiness.',
  'cwo_wait_verified':
      'Step 4 complete. Awaiting Supervisor to review downtime and close order.',
  'cwo_wait_closed': 'Work order is closed.',
  'cwo_closed_complete':
      'Ticket lifecycle complete: handshake verified, line operational, order closed.',

  // Create request
  'cwo_which_machine': 'Which machine?',
  'cwo_type_priority_title': 'Request type & priority',
  'cwo_quick_presets': 'Common faults',
  'cwo_details_title': 'Details',
  'cwo_add_description': '+ Description',
  'cwo_step_progress': 'Step {n} of {total}',
  'cwo_qf_wire_break': 'Wire Break on Capstan',
  'cwo_qf_motor_overload': 'Motor Overload Inverter Trip',
  'cwo_qf_belt_slip': 'Capstan Puller Belt Slip',
  'cwo_qf_heater_high': 'Zone 3 Barrel Heater Temp High',
  'cwo_qf_spark_arc': 'Spark Tester Insulation Arc',
  'cwo_qf_pressure_drop': 'Extruder Head Pressure Drop',
  'cwo_qf_dancer_limit': 'Tension Dancer Limit Reached',
  'cwo_qf_traverse_jam': 'Take-up Traverse Mechanism Jam',
  'cwo_qf_pump_trip': 'Cooling Trough Water Pump Trip',

  // Technician inbox
  'cwo_good_morning': 'Good morning, {name}',
  'cwo_good_evening': 'Good evening, {name}',
  'cwo_greeting_sub': 'Your task summary for this shift',
  'cwo_stat_new_tasks': 'New',
  'cwo_stat_in_progress': 'In progress',
  'cwo_stat_completed': 'Completed',
  'cwo_accept_task': 'Accept task',

  // Assign technician sheet
  'cwo_assign_title': 'Assign order {no}',
  'cwo_assign_sub': '{title} · {p} priority',
  'cwo_dept_all': 'All',
  'cwo_spec_electrical': 'Electrical',
  'cwo_spec_mechanical': 'Mechanical',
  'cwo_tech_available': 'Available now',
  'cwo_tech_active_tasks': '{n} active tasks',
  'cwo_assign_notify': 'Assign & notify technician',
  'cwo_assign_snack': 'Dispatched ticket to {name}',
  'cwo_no_techs': 'No technicians available',
  'cwo_show_all_techs': 'Show all technicians',
  'notif_inbox_title': 'Task inbox',
  'notif_new_title': 'New tasks for you',
  'notif_active_title': 'Repairs in progress',
  'notif_done_title': 'Recently repaired',
  'notif_accept_start': 'Accept & start',
  'notif_load_error': 'Could not load your tasks',
  'notif_empty_title': 'No work orders assigned to you',
  'notif_empty_sub': 'Work orders appear here as soon as they are assigned to you',
};
