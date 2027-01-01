import 'package:mandli/data/services/update_service.dart';
import 'package:mandli/ui/core/theme/mandli_colors.dart';
import 'package:mandli/ui/core/theme/mandli_theme.dart';
import 'package:material_ui/material_ui.dart';

/// Shows an in-app update dialog that downloads & installs the APK without Chrome.
Future<void> showOrbitUpdateDialog(
  BuildContext context,
  AppUpdateInfo update,
) async {
  var downloading = false;
  var progress = 0.0;
  String? error;

  await showDialog<void>(
    context: context,
    barrierDismissible: false,
    builder: (dialogContext) => StatefulBuilder(
      builder: (context, setDialogState) {
        return AlertDialog(
          title: Text(
            'Update available (v${update.latestVersion})',
            style: MandliTheme.headingStyle(fontSize: 19),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                update.notes.isEmpty
                    ? 'A newer version of Orbit is ready to install.'
                    : update.notes,
                style: MandliTheme.bodyStyle(fontSize: 14),
              ),
              if (downloading) ...[
                const SizedBox(height: 16),
                LinearProgressIndicator(
                  value: progress > 0 ? progress : null,
                  color: MandliColors.plum,
                ),
                const SizedBox(height: 6),
                Text(
                  progress > 0
                      ? 'Downloading ${(progress * 100).toInt()}%...'
                      : 'Starting download...',
                  style: MandliTheme.bodyStyle(
                    fontSize: 13,
                    color: MandliColors.mutedText,
                  ),
                ),
              ],
              if (error != null) ...[
                const SizedBox(height: 10),
                Text(
                  error!,
                  style: MandliTheme.bodyStyle(
                    fontSize: 13,
                    color: MandliColors.red,
                  ),
                ),
              ],
            ],
          ),
          actions: [
            if (!downloading)
              TextButton(
                onPressed: () => Navigator.of(dialogContext).pop(),
                child: const Text('Later'),
              ),
            FilledButton(
              onPressed: downloading
                  ? null
                  : () async {
                      setDialogState(() {
                        downloading = true;
                        error = null;
                      });
                      try {
                        await AppUpdateService.downloadAndInstall(
                          update.downloadUrl,
                          onProgress: (p) {
                            if (dialogContext.mounted) {
                              setDialogState(() => progress = p);
                            }
                          },
                        );
                        if (dialogContext.mounted) {
                          Navigator.of(dialogContext).pop();
                        }
                      } catch (e) {
                        if (dialogContext.mounted) {
                          setDialogState(() {
                            downloading = false;
                            error = 'Download failed. Try again.';
                          });
                        }
                      }
                    },
              child: const Text('Update now'),
            ),
          ],
        );
      },
    ),
  );
}
