import 'package:mandli/data/repositories/protection_repository.dart';
import 'package:mandli/domain/models/protection.dart';
import 'package:mandli/ui/core/theme/mandli_colors.dart';
import 'package:mandli/ui/core/theme/mandli_theme.dart';
import 'package:mandli/ui/core/widgets/mandli_state_view.dart';
import 'package:material_ui/material_ui.dart';

/// Section 03 Personal -> Alerts screen (backup for push notifications).
class AlertsView extends StatefulWidget {
  const AlertsView({super.key, required this.protectionRepository});

  final ProtectionRepository protectionRepository;

  @override
  State<AlertsView> createState() => _AlertsViewState();
}

class _AlertsViewState extends State<AlertsView> {
  List<InAppAlert> _alerts = const [];
  bool _isLoading = true;
  String? _errorMessage;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _isLoading = true;
      _errorMessage = null;
    });
    try {
      final list = await widget.protectionRepository.listAlerts();
      if (mounted) {
        setState(() {
          _alerts = list;
          _isLoading = false;
        });
      }
    } catch (_) {
      if (mounted) {
        setState(() {
          _isLoading = false;
          _errorMessage = 'Could not load alerts. Check your connection.';
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: Text('Alerts', style: MandliTheme.headingStyle(fontSize: 22)),
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: _isLoading
                ? const MandliListStateView.loading(
                    message: 'Loading alerts...',
                  )
                : _errorMessage != null
                    ? MandliListStateView.error(
                        message: _errorMessage!,
                        onRetry: _load,
                      )
                    : _alerts.isEmpty
                        ? const MandliListStateView.empty(
                            icon: Icons.notifications_none_rounded,
                            title: 'No alerts yet',
                            message:
                                'Payment reminders and draw updates will appear here.',
                          )
                    : RefreshIndicator(
                        onRefresh: _load,
                        child: ListView.separated(
                          itemCount: _alerts.length,
                          separatorBuilder: (_, _) => const Divider(),
                          itemBuilder: (context, index) {
                            final alert = _alerts[index];
                            return InkWell(
                              onTap: () async {
                                if (!alert.isRead) {
                                  await widget.protectionRepository
                                      .markAlertRead(alert.id);
                                  await _load();
                                }
                              },
                              child: Padding(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 16,
                                  vertical: 14,
                                ),
                                child: Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Icon(
                                      alert.isRead
                                          ? Icons.notifications_none_rounded
                                          : Icons.notifications_active_rounded,
                                      size: 22,
                                      color: alert.isRead
                                          ? MandliColors.mutedText
                                          : MandliColors.plum,
                                    ),
                                    const SizedBox(width: 12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment:
                                            CrossAxisAlignment.start,
                                        children: [
                                          Text(
                                            alert.title,
                                            style: MandliTheme.bodyStyle(
                                              fontSize: 16,
                                              fontWeight: alert.isRead
                                                  ? FontWeight.w400
                                                  : FontWeight.w600,
                                            ),
                                          ),
                                          const SizedBox(height: 2),
                                          Text(
                                            alert.body,
                                            style: MandliTheme.bodyStyle(
                                              fontSize: 14,
                                              color: MandliColors.mutedText,
                                            ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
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
