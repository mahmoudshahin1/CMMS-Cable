import 'package:flutter/material.dart';

import '../../../../../core/design/components/components.dart';
import '../../../../../core/di/service_locator.dart';
import '../../../../../core/localization/app_strings.dart';
import '../../../../auth/domain/repositories/auth_repository.dart';
import '../../../data/field_service.dart';
import '../../../domain/field_facts.dart';

/// Who may take this trade; those of the trade first, the free ones on top. A tap chooses.
Future<TechnicianLoad?> showTechnicianPicker(BuildContext context, String specialty) {
  final technicians = _candidates(specialty);
  return showAppSheet<TechnicianLoad>(
    context,
    title: context.isArabic ? 'اختار فني' : 'Choose a technician',
    body: (sheet) => FutureBuilder<List<TechnicianLoad>>(
      future: technicians,
      builder: (context, answer) {
        final people = answer.data ?? const <TechnicianLoad>[];
        final isAr = context.isArabic;
        if (answer.connectionState != ConnectionState.done) {
          return const LoadingView(itemCount: 3);
        }
        if (people.isEmpty) {
          return EmptyView(
            icon: Icons.people_outline_rounded,
            title: context.tr('cwo_no_techs'),
          );
        }
        return Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            for (final person in people)
              ListTile(
                key: Key('technician_${person.id}'),
                contentPadding: EdgeInsets.zero,
                title: Text(person.name),
                subtitle: Text([
                  specialtyLabel(person.specialty, isAr: isAr),
                  person.text(isAr: isAr),
                ].where((t) => t.isNotEmpty).join(' · ')),
                onTap: () => Navigator.of(sheet).pop(person),
              ),
          ],
        );
      },
    ),
  );
}

Future<List<TechnicianLoad>> _candidates(String specialty) async {
  try {
    final all = await const FieldService().technicians();
    bool fits(TechnicianLoad t) => t.specialty == specialty || t.specialty == 'both';
    if (all.isNotEmpty) return [...all.where(fits), ...all.where((t) => !fits(t))];
  } catch (e) {
    debugPrint('showTechnicianPicker: $e');
  }
  final known = await getIt<AuthRepository>().getUsersByRole('TECHNICIAN', speciality: specialty);
  return [for (final u in known) TechnicianLoad(id: u.id, name: u.name, specialty: (u.speciality ?? '').toLowerCase())];
}
