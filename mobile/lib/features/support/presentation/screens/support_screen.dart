import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/localization/app_strings.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/c_palette.dart';
import '../../../../core/widgets/c_brand_header.dart';
import '../../../../core/widgets/c_kit.dart';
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
    return Scaffold(
      backgroundColor: context.isDarkMode ? AppColors.darkNavy : CPalette.bg,
      appBar: CAppBar(title: context.tr('support_title')),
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
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
              child: Row(
                children: [
                  Expanded(
                    child: CChip(
                      label: context.tr('support_tab_new'),
                      selected: _tabIndex == 0,
                      onTap: () => setState(() => _tabIndex = 0),
                    ),
                  ),
                  const SizedBox(width: 10),
                  CChip(
                    label: context.tr('support_tab_mine'),
                    selected: _tabIndex == 1,
                    onTap: () => setState(() => _tabIndex = 1),
                  ),
                ],
              ),
            ),
            Expanded(
              child: _tabIndex == 0
                  ? ListView(
                      padding: const EdgeInsets.fromLTRB(16, 8, 16, 28),
                      children: [
                        NewTicketForm(
                          onSubmitted: () => setState(() => _tabIndex = 1),
                        ),
                      ],
                    )
                  : BlocBuilder<SupportCubit, SupportState>(
                      builder: (context, state) {
                        if (state.loading && state.tickets.isEmpty) {
                          return const Center(
                            child: CircularProgressIndicator(),
                          );
                        }
                        return RefreshIndicator(
                          onRefresh: () => context.read<SupportCubit>().load(),
                          child: state.tickets.isEmpty
                              ? ListView(
                                  physics:
                                      const AlwaysScrollableScrollPhysics(),
                                  padding: const EdgeInsets.all(24),
                                  children: [
                                    const SizedBox(height: 40),
                                    Center(
                                      child: Text(
                                        state.offline
                                            ? context.tr(
                                                'support_offline_notice',
                                              )
                                            : context.tr('support_empty'),
                                        textAlign: TextAlign.center,
                                        style: TextStyle(
                                          color: cMutedColor(context),
                                          fontSize: 14,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                  ],
                                )
                              : ListView.builder(
                                  physics:
                                      const AlwaysScrollableScrollPhysics(),
                                  padding: const EdgeInsets.fromLTRB(
                                    16,
                                    8,
                                    16,
                                    28,
                                  ),
                                  itemCount: state.tickets.length,
                                  itemBuilder: (_, i) =>
                                      TicketCard(ticket: state.tickets[i]),
                                ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
    );
  }
}
