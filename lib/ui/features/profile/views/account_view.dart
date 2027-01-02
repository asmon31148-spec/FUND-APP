import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:mandli/data/services/update_service.dart';
import 'package:mandli/ui/core/theme/mandli_colors.dart';
import 'package:mandli/ui/core/theme/mandli_theme.dart';
import 'package:mandli/ui/core/widgets/mandli_pill_button.dart';
import 'package:mandli/ui/core/widgets/update_dialog.dart';
import 'package:mandli/ui/features/auth/view_models/auth_view_model.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Dedicated Account page with profile photo picker, name edit, UPI quick-save,
/// cache reset, update check, about info, and sign out.
class AccountView extends StatefulWidget {
  const AccountView({super.key, required this.authViewModel});

  final AuthViewModel authViewModel;

  @override
  State<AccountView> createState() => _AccountViewState();
}

class _AccountViewState extends State<AccountView> {
  static const String _personalUpiKey = 'orbit_personal_upi_id';
  static const Color _heroDark = Color(0xFF042B1D);
  static const Color _heroMid = Color(0xFF0B4D34);

  late final TextEditingController _nameController;
  final ImagePicker _picker = ImagePicker();
  bool _checkingUpdate = false;
  String? _statusMessage;
  String? _savedUpiId;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(
      text: widget.authViewModel.user?.displayName ?? '',
    );
    _loadSavedUpi();
  }

  Future<void> _loadSavedUpi() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      if (!mounted) return;
      setState(() => _savedUpiId = prefs.getString(_personalUpiKey));
    } catch (_) {}
  }

  @override
  void dispose() {
    _nameController.dispose();
    super.dispose();
  }

  Future<void> _pickAvatar() async {
    final hasAvatar = widget.authViewModel.user?.avatarUrl != null;
    final action = await showModalBottomSheet<String>(
      context: context,
      backgroundColor: MandliColors.cream,
      builder: (ctx) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ListTile(
                leading: const Icon(Icons.photo_library_outlined),
                title: const Text('Choose from gallery'),
                onTap: () => Navigator.of(ctx).pop('pick'),
              ),
              if (hasAvatar)
                ListTile(
                  leading: const Icon(
                    Icons.delete_outline,
                    color: MandliColors.red,
                  ),
                  title: const Text(
                    'Remove photo',
                    style: TextStyle(color: MandliColors.red),
                  ),
                  onTap: () => Navigator.of(ctx).pop('remove'),
                ),
            ],
          ),
        ),
      ),
    );

    if (action == 'pick') {
      final picked = await _picker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 512,
        imageQuality: 75,
      );
      if (picked != null && mounted) {
        final bytes = await picked.readAsBytes();
        final ok = await widget.authViewModel.updateAvatar(bytes);
        if (ok && mounted) {
          setState(() => _statusMessage = 'Profile photo updated.');
        }
      }
    } else if (action == 'remove' && mounted) {
      final ok = await widget.authViewModel.updateAvatar(null);
      if (ok && mounted) {
        setState(() => _statusMessage = 'Profile photo removed.');
      }
    }
  }

  Future<void> _saveName() async {
    final ok = await widget.authViewModel.saveDisplayName(_nameController.text);
    if (!mounted) return;
    if (ok) {
      setState(() => _statusMessage = 'Name updated.');
    }
  }

  Future<void> _editPersonalUpi() async {
    final ctrl = TextEditingController(text: _savedUpiId ?? '');
    final saved = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(
          'Default UPI ID',
          style: MandliTheme.headingStyle(fontSize: 19),
        ),
        content: TextField(
          controller: ctrl,
          decoration: const InputDecoration(
            labelText: 'Your UPI ID',
            hintText: 'e.g. yourname@oksbi',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(ctx).pop(),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(ctx).pop(ctrl.text.trim()),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    ctrl.dispose();
    if (saved == null) return;
    try {
      final prefs = await SharedPreferences.getInstance();
      if (saved.isEmpty) {
        await prefs.remove(_personalUpiKey);
      } else {
        await prefs.setString(_personalUpiKey, saved);
      }
      if (mounted) {
        setState(() {
          _savedUpiId = saved.isEmpty ? null : saved;
          _statusMessage = saved.isEmpty
              ? 'Default UPI ID cleared.'
              : 'Default UPI ID saved.';
        });
      }
    } catch (_) {}
  }

  Future<void> _clearCache() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.remove('orbit_cached_funds_v1');
      if (mounted) {
        setState(() => _statusMessage = 'Cached data cleared.');
      }
    } catch (_) {}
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
        title: Text('Sign out?', style: MandliTheme.headingStyle(fontSize: 19)),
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

  ImageProvider? _avatarImage(String? url) {
    if (url == null || url.isEmpty) return null;
    if (url.startsWith('data:image/')) {
      final idx = url.indexOf('base64,');
      if (idx != -1) {
        try {
          return MemoryImage(base64Decode(url.substring(idx + 7)));
        } catch (_) {
          return null;
        }
      }
    }
    return NetworkImage(url);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: MandliColors.cream,
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 440),
          child: ListenableBuilder(
            listenable: widget.authViewModel,
            builder: (context, _) {
              final vm = widget.authViewModel;
              final user = vm.user;
              final avatarProvider = _avatarImage(user?.avatarUrl);
              final initial = (user?.displayName.isNotEmpty ?? false)
                  ? user!.displayName[0].toUpperCase()
                  : 'O';

              return ListView(
                padding: EdgeInsets.zero,
                children: [
                  Container(
                    decoration: const BoxDecoration(
                      gradient: LinearGradient(
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                        colors: [_heroDark, _heroMid],
                      ),
                      borderRadius: BorderRadius.vertical(
                        bottom: Radius.circular(28),
                      ),
                    ),
                    child: SafeArea(
                      bottom: false,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(8, 6, 16, 24),
                        child: Column(
                          children: [
                            Row(
                              children: [
                                const BackButton(color: Colors.white),
                                Text(
                                  'Account',
                                  style: MandliTheme.headingStyle(
                                    fontSize: 22,
                                    color: Colors.white,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 10),
                            Stack(
                              alignment: Alignment.bottomRight,
                              children: [
                                GestureDetector(
                                  onTap: vm.isBusy ? null : _pickAvatar,
                                  child: Container(
                                    padding: const EdgeInsets.all(3),
                                    decoration: BoxDecoration(
                                      shape: BoxShape.circle,
                                      border: Border.all(
                                        color: Colors.white.withValues(
                                          alpha: 0.35,
                                        ),
                                        width: 2.5,
                                      ),
                                    ),
                                    child: CircleAvatar(
                                      radius: 44,
                                      backgroundColor: MandliColors.plum,
                                      backgroundImage: avatarProvider,
                                      child: avatarProvider == null
                                          ? Text(
                                              initial,
                                              style: MandliTheme.headingStyle(
                                                fontSize: 32,
                                                color: MandliColors.surface,
                                              ),
                                            )
                                          : null,
                                    ),
                                  ),
                                ),
                                Material(
                                  color: MandliColors.marigold,
                                  shape: const CircleBorder(),
                                  child: InkWell(
                                    customBorder: const CircleBorder(),
                                    onTap: vm.isBusy ? null : _pickAvatar,
                                    child: const Padding(
                                      padding: EdgeInsets.all(7),
                                      child: Icon(
                                        Icons.camera_alt_rounded,
                                        size: 16,
                                        color: Colors.white,
                                      ),
                                    ),
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            Text(
                              user?.displayName ?? 'Friend',
                              textAlign: TextAlign.center,
                              style: MandliTheme.headingStyle(
                                fontSize: 22,
                                color: Colors.white,
                              ),
                            ),
                            if ((user?.email ?? '').isNotEmpty) ...[
                              const SizedBox(height: 6),
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 12,
                                  vertical: 4,
                                ),
                                decoration: BoxDecoration(
                                  color: Colors.white.withValues(alpha: 0.14),
                                  borderRadius: BorderRadius.circular(20),
                                ),
                                child: Text(
                                  user!.email,
                                  style: MandliTheme.bodyStyle(
                                    fontSize: 13,
                                    color: Colors.white.withValues(alpha: 0.9),
                                  ),
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Container(
                          padding: const EdgeInsets.all(16),
                          decoration: BoxDecoration(
                            color: MandliColors.surface,
                            borderRadius: BorderRadius.circular(18),
                            border: Border.all(color: MandliColors.divider),
                          ),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                'Profile details',
                                style: MandliTheme.headingStyle(fontSize: 16),
                              ),
                              const SizedBox(height: 10),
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
                            ],
                          ),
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
                        const SizedBox(height: 14),
                        Material(
                          color: MandliColors.surface,
                          borderRadius: BorderRadius.circular(18),
                          clipBehavior: Clip.antiAlias,
                          child: Container(
                            decoration: BoxDecoration(
                              borderRadius: BorderRadius.circular(18),
                              border: Border.all(color: MandliColors.divider),
                            ),
                            child: Column(
                              children: [
                                ListTile(
                                  leading: const Icon(
                                    Icons.account_balance_wallet_outlined,
                                    color: MandliColors.jade,
                                  ),
                                  title: const Text('Default UPI ID'),
                                  subtitle: Text(
                                    _savedUpiId ?? 'Not set · Tap to save',
                                  ),
                                  trailing: Row(
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      if (_savedUpiId != null)
                                        IconButton(
                                          tooltip: 'Copy UPI ID',
                                          icon: const Icon(
                                            Icons.copy_rounded,
                                            size: 18,
                                          ),
                                          onPressed: () {
                                            Clipboard.setData(
                                              ClipboardData(text: _savedUpiId!),
                                            );
                                            setState(
                                              () => _statusMessage =
                                                  'UPI ID copied.',
                                            );
                                          },
                                        ),
                                      const Icon(Icons.chevron_right_rounded),
                                    ],
                                  ),
                                  onTap: _editPersonalUpi,
                                ),
                                const Divider(height: 1),
                                ListTile(
                                  leading: const Icon(
                                    Icons.cleaning_services_outlined,
                                    color: MandliColors.plum,
                                  ),
                                  title: const Text('Clear cached data'),
                                  subtitle: const Text(
                                    'Refresh saved fund list cache',
                                  ),
                                  trailing: const Icon(
                                    Icons.chevron_right_rounded,
                                  ),
                                  onTap: _clearCache,
                                ),
                                const Divider(height: 1),
                                ListTile(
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
                                          child: CircularProgressIndicator(
                                            strokeWidth: 2,
                                          ),
                                        )
                                      : const Icon(Icons.chevron_right_rounded),
                                  onTap: _checkingUpdate ? null : _checkUpdates,
                                ),
                                const Divider(height: 1),
                                ListTile(
                                  leading: const Icon(
                                    Icons.verified_user_outlined,
                                    color: MandliColors.jade,
                                  ),
                                  title: const Text('About Orbit'),
                                  subtitle: const Text(
                                    'Orbit never holds or moves money.',
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        const SizedBox(height: 20),
                        MandliPillButton(
                          label: 'Sign out',
                          backgroundColor: MandliColors.red,
                          onPressed: _confirmSignOut,
                        ),
                        const SizedBox(height: 16),
                      ],
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
