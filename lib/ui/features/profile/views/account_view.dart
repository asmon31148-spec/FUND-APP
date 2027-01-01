import 'package:mandli/data/services/update_service.dart';
import 'package:mandli/ui/core/theme/mandli_colors.dart';
import 'package:mandli/ui/core/theme/mandli_theme.dart';
import 'package:mandli/ui/core/widgets/mandli_pill_button.dart';
import 'package:mandli/ui/core/widgets/update_dialog.dart';
import 'package:mandli/ui/features/auth/view_models/auth_view_model.dart';
import 'package:material_ui/material_ui.dart';

/// Dedicated Account page opened from HomeView's top-right profile button.
class AccountView extends StatefulWidget {
  const AccountView({super.key, required this.authViewModel});

  final AuthViewModel authViewModel;

  @override
  State<AccountView> createState() => _AccountViewState();
}

class _AccountViewState extends State<AccountView> {
  late final TextEditingController _nameController;
  bool _checkingUpdate = false;
  String? _statusMessage;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(
      text: widget.authViewModel.user?.displayName ?? '',
    );
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _saveName() async {
    final ok = await widget.authViewModel.saveDisplayName(_nameController.text);
    if (!mounted) return;
    if (ok) {
      setState(() => _statusMessage = 'Name updated.');
    }
  }

  Future<void> _checkUpdates() async {
    setState(() {
      _checkingUpdate = true;
      _statusMessage = null;
    });
    final update = await AppUpdateService.checkForUpdate();
    if (!mounted) return;
    setState(() => _checkingUpdate = false);

    if (update == null) {
      setState(
        () => _statusMessage =
            'You are on the latest version (v${AppUpdateService.currentVersion}).',
      );
      return;
    }

    await showOrbitUpdateDialog(context, update);
  }

  Future<void> _confirmSignOut() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(
          'Sign out?',
          style: MandliTheme.headingStyle(fontSize: 19),
        ),
        content: Text(
          'You will return to the sign-in screen.',
          style: MandliTheme.bodyStyle(fontSize: 14),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(backgroundColor: MandliColors.red),
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('Sign out'),
          ),
        ],
      ),
    );

    if (confirmed == true && mounted) {
      Navigator.of(context).pop();
      await widget.authViewModel.signOut();
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: Text('Account', style: MandliTheme.headingStyle(fontSize: 22)),
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: ListenableBuilder(
              listenable: widget.authViewModel,
              builder: (context, _) {
                final vm = widget.authViewModel;
                final user = vm.user;

                return ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    const SizedBox(height: 12),
                    Center(
                      child: Container(
                        padding: const EdgeInsets.all(4),
                        decoration: BoxDecoration(
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: MandliColors.plum.withValues(alpha: 0.25),
                            width: 3,
                          ),
                        ),
                        child: CircleAvatar(
                          radius: 42,
                          backgroundColor: MandliColors.plum,
                          child: Text(
                            (user?.displayName.isNotEmpty ?? false)
                                ? user!.displayName[0].toUpperCase()
                                : 'O',
                            style: MandliTheme.headingStyle(
                              fontSize: 32,
                              color: MandliColors.surface,
                            ),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      user?.displayName ?? 'Friend',
                      textAlign: TextAlign.center,
                      style: MandliTheme.headingStyle(fontSize: 24),
                    ),
                    if ((user?.email ?? '').isNotEmpty) ...[
                      const SizedBox(height: 6),
                      Center(
                        child: Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: MandliColors.plum.withValues(alpha: 0.08),
                            borderRadius: BorderRadius.circular(20),
                          ),
                          child: Text(
                            user!.email,
                            style: MandliTheme.bodyStyle(
                              fontSize: 13,
                              color: MandliColors.plum,
                              fontWeight: FontWeight.w500,
                            ),
                          ),
                        ),
                      ),
                    ],
                    const SizedBox(height: 28),
                    Text(
                      'Profile name',
                      style: MandliTheme.bodyStyle(
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                        color: MandliColors.mutedText,
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _nameController,
                      textCapitalization: TextCapitalization.words,
                      decoration: const InputDecoration(
                        labelText: 'Display name',
                        hintText: 'e.g. Riya',
                      ),
                    ),
                    const SizedBox(height: 12),
                    MandliPillButton(
                      label: 'Save name',
                      backgroundColor: MandliColors.plum,
                      isLoading: vm.isBusy,
                      onPressed: _saveName,
                    ),
                    if (_statusMessage != null) ...[
                      const SizedBox(height: 12),
                      Text(
                        _statusMessage!,
                        style: MandliTheme.bodyStyle(
                          fontSize: 14,
                          color: MandliColors.jade,
                        ),
                      ),
                    ],
                    if (vm.errorMessage != null) ...[
                      const SizedBox(height: 12),
                      Text(
                        vm.errorMessage!,
                        style: MandliTheme.bodyStyle(
                          fontSize: 14,
                          color: MandliColors.red,
                        ),
                      ),
                    ],
                    const SizedBox(height: 24),
                    const Divider(),
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: const Icon(
                        Icons.system_update_rounded,
                        color: MandliColors.plum,
                      ),
                      title: const Text('Check for updates'),
                      subtitle: const Text(
                        'Orbit v${AppUpdateService.currentVersion}',
                      ),
                      trailing: _checkingUpdate
                          ? const SizedBox(
                              width: 20,
                              height: 20,
                              child: CircularProgressIndicator(strokeWidth: 2),
                            )
                          : const Icon(Icons.chevron_right_rounded),
                      onTap: _checkingUpdate ? null : _checkUpdates,
                    ),
                    const Divider(),
                    const SizedBox(height: 24),
                    MandliPillButton(
                      label: 'Sign out',
                      backgroundColor: MandliColors.red,
                      onPressed: _confirmSignOut,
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
