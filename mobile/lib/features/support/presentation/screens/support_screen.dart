import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/localization/app_strings.dart';
import '../../../../core/design/components/components.dart';
import '../../../../core/design/tokens.dart';
import '../../data/support_repository.dart';
import '../cubit/support_cubit.dart';
import '../widgets/new_ticket_form.dart';
import '../widgets/ticket_card.dart';

class SupportScreen extends StatelessWidget {
  final SupportRepository? repository;

  const SupportScreen({super.key, this.repository});

  @override
  Widget build(BuildContext context) {
    return BlocProvider(
      create: (_) => SupportCubit(repository ?? SupportRepository())..load(),
      child: const _SupportView(),
    );
  }
}

class _SupportView extends StatefulWidget {
  const _SupportView();

  @override
  State<_SupportView> createState() => _SupportViewState();
}

class _SupportViewState extends State<_SupportView> {
  int _tabIndex = 0;

  @override
  Widget build(BuildContext context) {
    // Compact header: Support is a utility screen, not a workflow opener
    // (UX plan section 9.2). The back button comes from ScreenHeader.
    return Scaffold(
      body: BlocListener<SupportCubit, SupportState>(
        listenWhen: (prev, curr) =>
            curr.successKey != null && curr.successKey != prev.successKey,
        listener: (context, state) {
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(content: Text(context.tr(state.successKey!))),
          );
        },
        child: Column(
          children: [
            ScreenHeader.compact(title: context.tr('support_title')),
            Padding(
              padding: const EdgeInsets.fromLTRB(
                AppSpace.md,
                AppSpace.md,
                AppSpace.md,
                AppSpace.sm,
              ),
              child: SegmentedTabs<int>(
                scrollable: false,
                selected: _tabIndex,
                onChanged: (i) => setState(() => _tabIndex = i),
                items: [
                  SegmentedTabItem(
                    key: const Key('support_tab_new'),
                    value: 0,
                    label: context.tr('support_tab_new'),
                  ),
                  SegmentedTabItem(
                    key: const Key('support_tab_mine'),
                    value: 1,
                    label: context.tr('support_tab_mine'),
                  ),
                ],
              ),
            ),
            Expanded(
              child: _tabIndex == 0
                  ? ListView(
                      padding: const EdgeInsets.fromLTRB(
                        AppSpace.md,
                        AppSpace.sm,
                        AppSpace.md,
                        AppSpace.xl,
                      ),
                      children: [
                        NewTicketForm(
                          onSubmitted: () => setState(() => _tabIndex = 1),
                        ),
                      ],
                    )
                  : BlocBuilder<SupportCubit, SupportState>(
                      builder: (context, state) => _myTickets(context, state),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _myTickets(BuildContext context, SupportState state) {
    final cubit = context.read<SupportCubit>();
    if (state.loading && state.tickets.isEmpty) {
      return const LoadingView(key: Key('support_loading'));
    }
    if (state.tickets.isEmpty && state.errorKey != null) {
      // Offline and server errors are distinct from "you have no tickets".
      return ErrorView(
        key: const Key('support_error'),
        title: context.tr(
          state.offline ? 'support_offline_notice' : 'support_err_generic',
        ),
        message: '',
        onRetry: cubit.load,
      );
    }
    return RefreshIndicator(
      onRefresh: cubit.load,
      child: state.tickets.isEmpty
          ? ListView(
              physics: const AlwaysScrollableScrollPhysics(),
              children: [
                const SizedBox(height: AppSpace.xl),
                EmptyView(
                  key: const Key('support_empty'),
                  icon: Icons.inbox_outlined,
                  title: context.tr('support_empty'),
                ),
              ],
            )
          : ListView.builder(
              physics: const AlwaysScrollableScrollPhysics(),
              padding: const EdgeInsets.fromLTRB(
                AppSpace.md,
                AppSpace.sm,
                AppSpace.md,
                AppSpace.xl,
              ),
              itemCount: state.tickets.length,
              itemBuilder: (_, i) => TicketCard(ticket: state.tickets[i]),
            ),
    );
  }
}
