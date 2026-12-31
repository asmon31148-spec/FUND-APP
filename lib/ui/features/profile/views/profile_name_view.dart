import 'package:material_ui/material_ui.dart';
import 'package:mandli/ui/core/theme/mandli_colors.dart';
import 'package:mandli/ui/core/theme/mandli_theme.dart';
import 'package:mandli/ui/core/widgets/mandli_pill_button.dart';
import 'package:mandli/ui/features/auth/view_models/auth_view_model.dart';

/// Profile name screen (Section 03 & 06): prefilled from sign-in and editable.
class ProfileNameView extends StatefulWidget {
  const ProfileNameView({super.key, required this.viewModel});

  final AuthViewModel viewModel;

  @override
  State<ProfileNameView> createState() => _ProfileNameViewState();
}

class _ProfileNameViewState extends State<ProfileNameView> {
  late final TextEditingController _nameController;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(
      text: widget.viewModel.user?.displayName ?? '',
    );
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final canCancel = widget.viewModel.user?.hasDisplayName ?? false;

    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        leading: canCancel
            ? IconButton(
                icon: const Icon(Icons.arrow_back, color: MandliColors.ink),
                onPressed: widget.viewModel.cancelEditingName,
              )
            : null,
        actions: [
          TextButton(
            onPressed: widget.viewModel.signOut,
            child: Text(
              'Sign out',
              style: MandliTheme.bodyStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: MandliColors.plum,
              ),
            ),
          ),
        ],
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 16),
              child: ListenableBuilder(
                listenable: widget.viewModel,
                builder: (context, _) {
                  final vm = widget.viewModel;
                  final email = vm.user?.email ?? '';

                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'Your name',
                        style: MandliTheme.headingStyle(fontSize: 28),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        'Friends in your fund will see this name on the Ring, People list, and ledger.',
                        style: MandliTheme.bodyStyle(
                          color: MandliColors.mutedText,
                        ),
                      ),
                      if (email.isNotEmpty) ...[
                        const SizedBox(height: 12),
                        Text(
                          'Signed in as $email',
                          style: MandliTheme.bodyStyle(
                            fontSize: 14,
                            color: MandliColors.mutedText,
                          ),
                        ),
                      ],
                      const SizedBox(height: 28),
                      TextField(
                        controller: _nameController,
                        textCapitalization: TextCapitalization.words,
                        textInputAction: TextInputAction.done,
                        onSubmitted: (_) =>
                            vm.saveDisplayName(_nameController.text),
                        decoration: const InputDecoration(
                          labelText: 'Display name',
                          hintText: 'e.g. Riya',
                        ),
                      ),
                      if (vm.errorMessage != null) ...[
                        const SizedBox(height: 12),
                        Row(
                          children: [
                            const Icon(
                              Icons.error_outline,
                              size: 18,
                              color: MandliColors.red,
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                vm.errorMessage!,
                                style: MandliTheme.bodyStyle(
                                  fontSize: 14,
                                  color: MandliColors.red,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                      const Spacer(),
                      MandliPillButton(
                        label: 'Save and continue',
                        backgroundColor: MandliColors.plum,
                        isLoading: vm.isBusy,
                        onPressed: () =>
                            vm.saveDisplayName(_nameController.text),
                      ),
                      const SizedBox(height: 12),
                    ],
                  );
                },
              ),
            ),
          ),
        ),
      ),
    );
  }
}
