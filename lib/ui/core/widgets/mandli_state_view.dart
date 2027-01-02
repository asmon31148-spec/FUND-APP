import 'package:mandli/ui/core/theme/mandli_colors.dart';
import 'package:mandli/ui/core/theme/mandli_theme.dart';
import 'package:mandli/ui/core/widgets/mandli_pill_button.dart';
import 'package:material_ui/material_ui.dart';

/// Shared empty, loading, and error states for every list screen (Section 04).
class MandliListStateView extends StatelessWidget {
  const MandliListStateView.loading({super.key, this.message = 'Loading...'})
    : icon = Icons.hourglass_top_rounded,
      isLoading = true,
      isError = false,
      onRetry = null,
      title = message;

  const MandliListStateView.empty({
    super.key,
    required this.icon,
    required this.title,
    required this.message,
  }) : isLoading = false,
       isError = false,
       onRetry = null;

  const MandliListStateView.error({
    super.key,
    required this.message,
    required this.onRetry,
    this.title = 'Could not load',
  }) : icon = Icons.cloud_off_rounded,
       isLoading = false,
       isError = true;

  final IconData icon;
  final String title;
  final String message;
  final bool isLoading;
  final bool isError;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    if (isLoading) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const CircularProgressIndicator(color: MandliColors.plum),
              const SizedBox(height: 14),
              Text(
                message,
                textAlign: TextAlign.center,
                style: MandliTheme.bodyStyle(color: MandliColors.mutedText),
              ),
            ],
          ),
        ),
      );
    }

    final color = isError ? MandliColors.red : MandliColors.mutedText;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(icon, size: 40, color: color),
            const SizedBox(height: 14),
            Text(
              title,
              textAlign: TextAlign.center,
              style: MandliTheme.headingStyle(fontSize: 20),
            ),
            const SizedBox(height: 8),
            Text(
              message,
              textAlign: TextAlign.center,
              style: MandliTheme.bodyStyle(color: MandliColors.mutedText),
            ),
            if (onRetry != null) ...[
              const SizedBox(height: 20),
              MandliPillButton(
                label: 'Try again',
                backgroundColor: MandliColors.plum,
                onPressed: onRetry,
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// 2-step mistouch-proof confirmation dialog for deleting a fund.
/// Step 1: Warn and tap "Continue".
/// Step 2: Type "DELETE" to unlock the red delete button.
Future<bool> showTwoStepDeleteFundDialog(
  BuildContext context, {
  required String fundName,
  required bool isDraft,
}) async {
  final step1 = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text(
        isDraft ? 'Delete draft fund?' : 'Delete "$fundName"?',
        style: MandliTheme.headingStyle(fontSize: 20),
      ),
      content: Text(
        isDraft
            ? 'Step 1 of 2: This will remove the draft fund and invite code for everyone.'
            : 'Step 1 of 2: This will hide "$fundName" from all members. Audit records stay preserved, and this cannot be undone.',
        style: MandliTheme.bodyStyle(fontSize: 14),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(ctx).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: MandliColors.amber),
          onPressed: () => Navigator.of(ctx).pop(true),
          child: const Text('Continue'),
        ),
      ],
    ),
  );
  if (step1 != true || !context.mounted) return false;

  final confirmController = TextEditingController();
  final step2 = await showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setDialogState) {
        final matches = confirmController.text.trim().toUpperCase() == 'DELETE';
        return AlertDialog(
          title: Text(
            'Confirm deletion',
            style: MandliTheme.headingStyle(
              fontSize: 20,
              color: MandliColors.red,
            ),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'Step 2 of 2: Type DELETE below to permanently delete "$fundName".',
                style: MandliTheme.bodyStyle(fontSize: 14),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: confirmController,
                textCapitalization: TextCapitalization.characters,
                onChanged: (_) => setDialogState(() {}),
                decoration: const InputDecoration(
                  labelText: 'Type DELETE',
                  hintText: 'DELETE',
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(backgroundColor: MandliColors.red),
              onPressed: matches ? () => Navigator.of(ctx).pop(true) : null,
              child: const Text('Delete fund'),
            ),
          ],
        );
      },
    ),
  );
  confirmController.dispose();
  return step2 == true;
}

/// Offline / connection warning banner shown when a network request fails.
class MandliOfflineBanner extends StatelessWidget {
  const MandliOfflineBanner({super.key, required this.message, this.onRetry});

  final String message;
  final VoidCallback? onRetry;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      color: MandliColors.red.withValues(alpha: 0.1),
      child: Row(
        children: [
          const Icon(Icons.wifi_off_rounded, size: 18, color: MandliColors.red),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: MandliTheme.bodyStyle(
                fontSize: 14,
                color: MandliColors.red,
              ),
            ),
          ),
          if (onRetry != null)
            TextButton(onPressed: onRetry, child: const Text('Retry')),
        ],
      ),
    );
  }
}

class _SkeletonPulse extends StatefulWidget {
  const _SkeletonPulse({required this.builder});

  final Widget Function(BuildContext context, Color boneColor) builder;

  @override
  State<_SkeletonPulse> createState() => _SkeletonPulseState();
}

class _SkeletonPulseState extends State<_SkeletonPulse>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;

  @override
  void initState() {
    super.initState();
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final reduceMotion = MediaQuery.disableAnimationsOf(context);
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final alpha = reduceMotion ? 0.5 : (0.35 + 0.3 * _controller.value);
        final boneColor = MandliColors.ringTrack.withValues(alpha: alpha);
        return widget.builder(context, boneColor);
      },
    );
  }
}

Widget _bone(Color color, double width, double height, {double radius = 8}) {
  return Container(
    width: width,
    height: height,
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(radius),
    ),
  );
}

/// Home "My funds" skeleton matching `_OrbitFundCard` layout.
class MandliListSkeleton extends StatelessWidget {
  const MandliListSkeleton({super.key, this.itemCount = 3});

  final int itemCount;

  @override
  Widget build(BuildContext context) {
    return _SkeletonPulse(
      builder: (context, boneColor) {
        return ListView.separated(
          padding: const EdgeInsets.all(16),
          physics: const NeverScrollableScrollPhysics(),
          itemCount: itemCount,
          separatorBuilder: (_, _) => const SizedBox(height: 12),
          itemBuilder: (_, _) => Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              color: MandliColors.surface,
              borderRadius: BorderRadius.circular(20),
              border: Border.all(color: MandliColors.divider),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Container(
                      width: 46,
                      height: 46,
                      decoration: BoxDecoration(
                        color: boneColor,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Row(
                            children: [
                              Expanded(child: _bone(boneColor, 130, 17)),
                              const SizedBox(width: 12),
                              _bone(boneColor, 62, 22, radius: 20),
                            ],
                          ),
                          const SizedBox(height: 7),
                          _bone(boneColor, 180, 13),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 14),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    _bone(boneColor, 110, 12),
                    _bone(boneColor, 72, 12),
                  ],
                ),
                const SizedBox(height: 7),
                _bone(boneColor, double.infinity, 7, radius: 6),
                const SizedBox(height: 12),
                const Divider(height: 1),
                const SizedBox(height: 10),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    _bone(boneColor, 120, 12),
                    _bone(boneColor, 76, 12),
                  ],
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

/// Active fund ledger skeleton matching `FundShellView` + `RingTabView` layout.
class FundLedgerSkeleton extends StatelessWidget {
  const FundLedgerSkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return _SkeletonPulse(
      builder: (context, boneColor) {
        return Column(
          children: [
            SizedBox(
              height: 46,
              child: Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 6,
                ),
                child: Row(
                  children: [
                    _bone(boneColor, 82, 34, radius: 16),
                    const SizedBox(width: 8),
                    _bone(boneColor, 82, 34, radius: 16),
                    const SizedBox(width: 8),
                    _bone(boneColor, 82, 34, radius: 16),
                  ],
                ),
              ),
            ),
            Expanded(
              child: SingleChildScrollView(
                physics: const NeverScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
                child: Column(
                  children: [
                    const SizedBox(height: 8),
                    Container(
                      width: 190,
                      height: 190,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: boneColor, width: 18),
                      ),
                      child: Center(
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            _bone(boneColor, 76, 26),
                            const SizedBox(height: 6),
                            _bone(boneColor, 68, 13),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 24),
                    _bone(boneColor, 175, 18),
                    const SizedBox(height: 6),
                    _bone(boneColor, 130, 14),
                    const SizedBox(height: 10),
                    _bone(boneColor, 110, 26, radius: 20),
                    const SizedBox(height: 20),
                    const Divider(),
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 10),
                      child: Row(
                        children: [
                          Container(
                            width: 24,
                            height: 24,
                            decoration: BoxDecoration(
                              color: boneColor,
                              shape: BoxShape.circle,
                            ),
                          ),
                          const SizedBox(width: 10),
                          Expanded(child: _bone(boneColor, 140, 15)),
                          _bone(boneColor, 58, 17),
                        ],
                      ),
                    ),
                    const Divider(),
                    const SizedBox(height: 16),
                    _bone(boneColor, double.infinity, 48, radius: 24),
                  ],
                ),
              ),
            ),
          ],
        );
      },
    );
  }
}

/// Draft fund lobby skeleton matching `FundLobbyView` layout.
class FundLobbySkeleton extends StatelessWidget {
  const FundLobbySkeleton({super.key});

  @override
  Widget build(BuildContext context) {
    return _SkeletonPulse(
      builder: (context, boneColor) {
        return ListView(
          physics: const NeverScrollableScrollPhysics(),
          padding: const EdgeInsets.symmetric(vertical: 8),
          children: [
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  _bone(boneColor, 86, 26, radius: 20),
                  const SizedBox(height: 8),
                  _bone(boneColor, 240, 15),
                  const SizedBox(height: 6),
                  _bone(boneColor, 180, 18),
                ],
              ),
            ),
            const SizedBox(height: 16),
            const Divider(),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              child: Row(
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _bone(boneColor, 90, 13),
                        const SizedBox(height: 6),
                        _bone(boneColor, 140, 22),
                      ],
                    ),
                  ),
                  _bone(boneColor, 68, 32, radius: 16),
                ],
              ),
            ),
            const Divider(),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 6),
              child: _bone(boneColor, 100, 16),
            ),
            for (var i = 0; i < 3; i++) ...[
              Padding(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 10,
                ),
                child: Row(
                  children: [
                    Container(
                      width: 36,
                      height: 36,
                      decoration: BoxDecoration(
                        color: boneColor,
                        shape: BoxShape.circle,
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          _bone(boneColor, 130, 15),
                          const SizedBox(height: 6),
                          _bone(boneColor, 175, 13),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              const Divider(),
            ],
          ],
        );
      },
    );
  }
}
