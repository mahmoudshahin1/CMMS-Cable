import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../cubit/auth_cubit.dart';
import '../cubit/auth_state.dart';
import 'home/home_kit.dart';
// switch_persona_bottom_sheet removed — persona switching is disabled

/// Display-only user chip for gradient headers: a translucent white pill with
/// the user's initial, first name and role label. No tap action (persona
/// switching is disabled).
class PersonaIndicatorChip extends StatelessWidget {
  final bool compact;

  const PersonaIndicatorChip({
    super.key,
    this.compact = false,
  });

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<AuthCubit, AuthState>(
      builder: (context, state) {
        if (state is! Authenticated) {
          return const SizedBox.shrink();
        }

        final user = state.user;
        final name = homeFirstName(context, user);

        return Container(
          padding: EdgeInsetsDirectional.fromSTEB(
            compact ? 4 : 6,
            compact ? 3 : 4,
            compact ? 10 : 12,
            compact ? 3 : 4,
          ),
          decoration: BoxDecoration(
            color: Colors.white.withValues(alpha: 0.18),
            borderRadius: BorderRadius.circular(30),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              CircleAvatar(
                radius: compact ? 11 : 13,
                backgroundColor: Colors.white.withValues(alpha: 0.28),
                child: Text(
                  name.characters.first,
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: compact ? 11 : 12.5,
                    fontWeight: FontWeight.w900,
                  ),
                ),
              ),
              const SizedBox(width: 7),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  ConstrainedBox(
                    constraints:
                        BoxConstraints(maxWidth: compact ? 72 : 110),
                    child: Text(
                      name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Colors.white,
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                        height: 1.15,
                      ),
                    ),
                  ),
                  ConstrainedBox(
                    constraints:
                        BoxConstraints(maxWidth: compact ? 72 : 110),
                    child: Text(
                      homeRoleLabel(context, user),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.82),
                        fontSize: 9.5,
                        fontWeight: FontWeight.w700,
                        height: 1.15,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        );
      },
    );
  }
}
