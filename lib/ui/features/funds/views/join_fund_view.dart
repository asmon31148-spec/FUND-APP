import 'package:mandli/domain/models/fund.dart';
import 'package:mandli/ui/core/theme/mandli_colors.dart';
import 'package:mandli/ui/core/theme/mandli_theme.dart';
import 'package:mandli/ui/core/widgets/mandli_pill_button.dart';
import 'package:mandli/ui/features/funds/view_models/fund_list_view_model.dart';
import 'package:material_ui/material_ui.dart';

/// Join a fund using an 8-character invite code, choose 1 or 2 shares, and accept rules.
class JoinFundView extends StatefulWidget {
  const JoinFundView({super.key, required this.viewModel});

  final FundListViewModel viewModel;

  @override
  State<JoinFundView> createState() => _JoinFundViewState();
}

class _JoinFundViewState extends State<JoinFundView> {
  final _codeController = TextEditingController();
  int _shareCount = 1;
  bool _acceptedRules = false;
  String? _localError;

  @override
  void dispose() {
    _codeController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    final code = _codeController.text.trim();
    if (code.length < 6) {
      setState(() => _localError = 'Enter the 8-character invite code.');
      return;
    }
    if (!_acceptedRules) {
      setState(() => _localError = 'Accept the fund rules before joining.');
      return;
    }

    setState(() => _localError = null);
    final fundId = await widget.viewModel.joinWithCode(
      inviteCode: code,
      shareCount: _shareCount,
      acceptedRules: _acceptedRules,
    );

    if (!mounted) return;
    if (fundId != null) {
      Navigator.of(context).pop(fundId);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: Text(
          'Join with code',
          style: MandliTheme.headingStyle(fontSize: 22),
        ),
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: ListenableBuilder(
                listenable: widget.viewModel,
                builder: (context, _) {
                  final error = _localError ?? widget.viewModel.errorMessage;
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      TextField(
                        controller: _codeController,
                        textCapitalization: TextCapitalization.characters,
                        maxLength: 8,
                        decoration: const InputDecoration(
                          labelText: '8-character invite code',
                          hintText: 'A3K9M2P7',
                          counterText: '',
                        ),
                      ),
                      const SizedBox(height: 20),
                      Text(
                        'How many shares?',
                        style: MandliTheme.bodyStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 8),
                      SegmentedButton<int>(
                        segments: const [
                          ButtonSegment(value: 1, label: Text('1 share')),
                          ButtonSegment(value: 2, label: Text('2 shares')),
                        ],
                        selected: {_shareCount},
                        onSelectionChanged: (values) {
                          setState(() => _shareCount = values.first);
                        },
                      ),
                      const SizedBox(height: 20),
                      Text(
                        'Core rules (locked on start)',
                        style: MandliTheme.headingStyle(fontSize: 17),
                      ),
                      const SizedBox(height: 8),
                      for (final rule in MandliCoreRules.items)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 4),
                          child: Text(
                            '• ${rule.title}: ${rule.detail}',
                            style: MandliTheme.bodyStyle(fontSize: 14),
                          ),
                        ),
                      const SizedBox(height: 12),
                      CheckboxListTile(
                        value: _acceptedRules,
                        contentPadding: EdgeInsets.zero,
                        controlAffinity: ListTileControlAffinity.leading,
                        title: Text(
                          'I agree to the Mandli fund rules',
                          style: MandliTheme.bodyStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        onChanged: (value) {
                          setState(() => _acceptedRules = value ?? false);
                        },
                      ),
                      if (error != null) ...[
                        const SizedBox(height: 8),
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
                                error,
                                style: MandliTheme.bodyStyle(
                                  fontSize: 14,
                                  color: MandliColors.red,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ],
                      const SizedBox(height: 20),
                      MandliPillButton(
                        label: 'Agree & request to join',
                        backgroundColor: MandliColors.ink,
                        isLoading: widget.viewModel.isBusy,
                        onPressed: _submit,
                      ),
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
