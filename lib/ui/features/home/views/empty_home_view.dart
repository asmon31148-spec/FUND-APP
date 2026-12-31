import 'package:material_ui/material_ui.dart';
import 'package:mandli/ui/core/theme/mandli_colors.dart';
import 'package:mandli/ui/core/theme/mandli_theme.dart';
import 'package:mandli/ui/core/widgets/mandli_pill_button.dart';
import 'package:mandli/ui/core/widgets/mandli_ring.dart';
import 'package:mandli/ui/features/auth/view_models/auth_view_model.dart';

/// Empty Home ("My funds") screen for Phase 1.
class EmptyHomeView extends StatelessWidget {
  const EmptyHomeView({super.key, required this.viewModel});

  final AuthViewModel viewModel;

  void _showPhaseThreeNotice(BuildContext context, String actionName) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('$actionName opens in Phase 3 (Funds and members).'),
          behavior: SnackBarBehavior.floating,
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: ListenableBuilder(
              listenable: viewModel,
              builder: (context, _) {
                final name = viewModel.user?.displayName ?? 'Friend';

                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              'My funds',
                              style: MandliTheme.headingStyle(fontSize: 26),
                            ),
                          ),
                          InkWell(
                            borderRadius: BorderRadius.circular(20),
                            onTap: viewModel.startEditingName,
                            child: Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 10,
                                vertical: 6,
                              ),
                              child: Row(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(
                                    Icons.person_outline_rounded,
                                    size: 18,
                                    color: MandliColors.plum,
                                  ),
                                  const SizedBox(width: 6),
                                  Text(
                                    name,
                                    style: MandliTheme.bodyStyle(
                                      fontSize: 15,
                                      fontWeight: FontWeight.w600,
                                      color: MandliColors.plum,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ),
                          IconButton(
                            tooltip: 'Sign out',
                            icon: const Icon(
                              Icons.logout_rounded,
                              color: MandliColors.mutedText,
                            ),
                            onPressed: viewModel.signOut,
                          ),
                        ],
                      ),
                    ),
                    const Divider(),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 16,
                          vertical: 24,
                        ),
                        child: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          children: [
                            const MandliRing(
                              size: 132,
                              strokeWidth: 14,
                              totalSegments: 10,
                              paidSegments: 0,
                              dueSegments: 0,
                              centerChild: Icon(
                                Icons.group_outlined,
                                size: 34,
                                color: MandliColors.mutedText,
                              ),
                            ),
                            const SizedBox(height: 24),
                            Text(
                              'No funds yet',
                              style: MandliTheme.headingStyle(fontSize: 22),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              'Start a new fund with friends or join one with an 8-character invite code.',
                              textAlign: TextAlign.center,
                              style: MandliTheme.bodyStyle(
                                color: MandliColors.mutedText,
                              ),
                            ),
                            const Spacer(),
                            MandliPillButton(
                              label: 'Create fund',
                              backgroundColor: MandliColors.plum,
                              onPressed: () =>
                                  _showPhaseThreeNotice(context, 'Create fund'),
                            ),
                            const SizedBox(height: 12),
                            MandliPillButton(
                              label: 'Join with code',
                              backgroundColor: MandliColors.ink,
                              onPressed: () => _showPhaseThreeNotice(
                                context,
                                'Join with code',
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ),
      ),
    );
  }
}
