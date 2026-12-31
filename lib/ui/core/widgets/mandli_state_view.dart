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
  })  : isLoading = false,
        isError = false,
        onRetry = null;

  const MandliListStateView.error({
    super.key,
    required this.message,
    required this.onRetry,
    this.title = 'Could not load',
  })  : icon = Icons.cloud_off_rounded,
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

/// Offline / connection warning banner shown when a network request fails.
class MandliOfflineBanner extends StatelessWidget {
  const MandliOfflineBanner({
    super.key,
    required this.message,
    this.onRetry,
  });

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
            TextButton(
              onPressed: onRetry,
              child: const Text('Retry'),
            ),
        ],
      ),
    );
  }
}
