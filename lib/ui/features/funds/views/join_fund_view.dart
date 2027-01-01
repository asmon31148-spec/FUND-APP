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
  bool _claimGuestMode = false;
  List<({String membershipId, String guestName, int shareCount})> _guests =
      const [];
  String? _selectedGuestId;
  String? _localError;

  @override
  void dispose() {
    _codeController.dispose();
    super.dispose();
  }

  Future<void> _lookupGuests() async {
    final code = _codeController.text.trim();
    if (code.length < 6) {
      setState(() => _localError = 'Enter the 8-character invite code first.');
      return;
    }
    setState(() => _localError = null);
    final list = await widget.viewModel.listUnclaimedGuests(code);
    if (!mounted) return;
    setState(() {
      _guests = list;
      _selectedGuestId = list.isNotEmpty ? list.first.membershipId : null;
      if (list.isEmpty && widget.viewModel.errorMessage == null) {
        _localError = 'No unclaimed guest seats found for this code.';
      }
    });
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
    if (_claimGuestMode && _selectedGuestId == null) {
      setState(() => _localError = 'Find and select your guest name first.');
      return;
    }

    setState(() => _localError = null);
    final fundId = _claimGuestMode
        ? await widget.viewModel.claimGuestSeat(
            inviteCode: code,
            membershipId: _selectedGuestId!,
            acceptedRules: _acceptedRules,
          )
        : await widget.viewModel.joinWithCode(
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
                      const SizedBox(height: 16),
                      SegmentedButton<bool>(
                        segments: const [
                          ButtonSegment(value: false, label: Text('New seat')),
                          ButtonSegment(
                            value: true,
                            label: Text('Claim guest'),
                          ),
                        ],
                        selected: {_claimGuestMode},
                        onSelectionChanged: (values) {
                          setState(() {
                            _claimGuestMode = values.first;
                            _localError = null;
                          });
                        },
                      ),
                      const SizedBox(height: 16),
                      if (!_claimGuestMode) ...[
                        Text(
                          'How many shares?',
                          style: MandliTheme.bodyStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 8,
                          children: [
                            for (var s = 1; s <= 5; s++)
                              ChoiceChip(
                                label: Text(s == 1 ? '1 share' : '$s shares'),
                                selected: _shareCount == s,
                                onSelected: (_) {
                                  setState(() => _shareCount = s);
                                },
                              ),
                          ],
                        ),
                      ] else ...[
                        OutlinedButton.icon(
                          onPressed: widget.viewModel.isBusy
                              ? null
                              : _lookupGuests,
                          icon: const Icon(Icons.search_rounded),
                          label: const Text('Find my guest name'),
                        ),
                        if (_guests.isNotEmpty) ...[
                          const SizedBox(height: 8),
                          for (final g in _guests)
                            ListTile(
                              contentPadding: EdgeInsets.zero,
                              leading: Icon(
                                _selectedGuestId == g.membershipId
                                    ? Icons.radio_button_checked
                                    : Icons.radio_button_off,
                                color: MandliColors.plum,
                              ),
                              title: Text(
                                '${g.guestName} · ${g.shareCount} ${g.shareCount == 1 ? 'share' : 'shares'}',
                              ),
                              onTap: () => setState(
                                () => _selectedGuestId = g.membershipId,
                              ),
                            ),
                        ],
                      ],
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
                          'I agree to the Orbit fund rules',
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
                        label: _claimGuestMode
                            ? 'Agree & claim seat'
                            : 'Agree & request to join',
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
