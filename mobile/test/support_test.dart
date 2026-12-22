import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:orning_and_evening_remembrances/core/config/support_config.dart';
import 'package:orning_and_evening_remembrances/features/auth/presentation/widgets/login/login_help_links.dart';
import 'package:orning_and_evening_remembrances/features/support/data/support_repository.dart';
import 'package:orning_and_evening_remembrances/features/support/presentation/cubit/support_cubit.dart';

class _FakeSupportRepository extends SupportRepository {
  int submitCalls = 0;

  @override
  Future<String> fetchAdminEmail() async => SupportConfig.adminEmailFallback;

  @override
  Future<List<SupportTicket>> myTickets() async => const [];

  @override
  Future<void> submit({
    required String kind,
    String? category,
    required String subject,
    required String body,
  }) async {
    submitCalls++;
  }
}

void main() {
  test('buildAdminMailto encodes Arabic subject and admin email', () {
    final uri = buildAdminMailto(
      'mahmoud.mohamed@energyacables.com',
      userName: 'أحمد',
    );
    expect(uri.scheme, 'mailto');
    expect(uri.path, 'mahmoud.mohamed@energyacables.com');
    expect(uri.toString(), contains('subject=CMMS%20-%20'));
    expect(uri.queryParameters['subject'], 'CMMS - طلب دعم');
    expect(uri.queryParameters['body'], contains('أحمد'));
  });

  test('SupportCubit.submit with empty subject emits validation error without calling repo', () async {
    final repo = _FakeSupportRepository();
    final cubit = SupportCubit(repo);

    final ok = await cubit.submit(
      kind: 'message',
      subject: '   ',
      body: 'Details here',
    );

    expect(ok, isFalse);
    expect(cubit.state.errorKey, 'support_err_subject');
    expect(repo.submitCalls, 0);
    await cubit.close();
  });

  testWidgets('tapping c_login_contact_admin opens the message form', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(
        locale: Locale('ar'),
        home: Scaffold(
          body: Center(child: LoginHelpLinks()),
        ),
      ),
    );

    await tester.tap(find.byKey(const Key('c_login_contact_admin')));
    await tester.pumpAndSettle();

    expect(find.byKey(const Key('contact_name')), findsOneWidget);
    expect(find.byKey(const Key('contact_send')), findsOneWidget);
  });
}
