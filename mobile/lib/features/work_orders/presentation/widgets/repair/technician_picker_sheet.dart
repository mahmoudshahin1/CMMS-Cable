import 'package:flutter/material.dart';

import '../../../../../core/design/components/components.dart';
import '../../../../../core/di/service_locator.dart';
import '../../../../../core/localization/app_strings.dart';
import '../../../../auth/domain/models/user_model.dart';
import '../../../../auth/domain/repositories/auth_repository.dart';

/// The technicians of one trade; a tap chooses.
Future<UserModel?> showTechnicianPicker(BuildContext context, String specialty) {
  final technicians = getIt<AuthRepository>()
      .getUsersByRole('TECHNICIAN', speciality: specialty);
  return showAppSheet<UserModel>(
    context,
    title: context.isArabic ? 'اختار فني' : 'Choose a technician',
    body: (sheet) => FutureBuilder<List<UserModel>>(
      future: technicians,
      builder: (context, answer) {
        final people = answer.data ?? const <UserModel>[];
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
                onTap: () => Navigator.of(sheet).pop(person),
              ),
          ],
        );
      },
    ),
  );
}
