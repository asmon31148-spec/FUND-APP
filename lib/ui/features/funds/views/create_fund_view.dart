import 'package:mandli/domain/models/fund.dart';
import 'package:mandli/ui/core/theme/mandli_colors.dart';
import 'package:mandli/ui/core/theme/mandli_theme.dart';
import 'package:mandli/ui/core/utils/currency_format.dart';
import 'package:mandli/ui/core/widgets/mandli_pill_button.dart';
import 'package:mandli/ui/features/funds/view_models/fund_list_view_model.dart';
import 'package:material_ui/material_ui.dart';

/// New fund screen: Amount, Total Duration (divided by members), Member/Share count, and Limits.
class CreateFundView extends StatefulWidget {
  const CreateFundView({super.key, required this.viewModel});

  final FundListViewModel viewModel;

  @override
  State<CreateFundView> createState() => _CreateFundViewState();
}

class _CreateFundViewState extends State<CreateFundView> {
  final _nameController = TextEditingController();
  final _instalmentController = TextEditingController(text: '500');
  final _sharesController = TextEditingController(text: '5');
  final _durationDaysController = TextEditingController(text: '180');
  int _maxSharesPerMember = 2;
  int _hostShares = 1;
  String? _validationError;

  @override
  void dispose() {
    _nameController.dispose();
    _instalmentController.dispose();
    _sharesController.dispose();
    _durationDaysController.dispose();
    super.dispose();
  }

  int get _instalmentRupees =>
      int.tryParse(_instalmentController.text.trim()) ?? 0;
  int get _totalShares => int.tryParse(_sharesController.text.trim()) ?? 0;
  int get _totalDurationDays =>
      int.tryParse(_durationDaysController.text.trim()) ?? 0;

  void _reviewAndCreate() {
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      setState(() => _validationError = 'Enter a fund name.');
      return;
    }
    if (_instalmentRupees <= 0) {
      setState(() => _validationError = 'Amount must be more than ₹0.');
      return;
    }
    if (_totalShares < 2) {
      setState(() => _validationError = 'A fund needs at least 2 shares.');
      return;
    }
    if (_totalDurationDays < _totalShares) {
      setState(
        () => _validationError =
            'Total duration must be at least $_totalShares days.',
      );
      return;
    }
    if (_hostShares > _maxSharesPerMember || _hostShares > _totalShares) {
      setState(
        () => _validationError =
            'Your shares cannot exceed max shares per person or total shares.',
      );
      return;
    }

    setState(() => _validationError = null);

    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: MandliColors.cream,
      builder: (sheetContext) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 20, 16, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Review rules before creating',
                  style: MandliTheme.headingStyle(fontSize: 20),
                ),
                const SizedBox(height: 12),
                for (final item in MandliCoreRules.items) ...[
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 4),
                    child: Text(
                      '${item.title}: ${item.detail}',
                      style: MandliTheme.bodyStyle(fontSize: 14),
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: MandliColors.marigold.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    MandliCoreRules.legalNotice,
                    style: MandliTheme.bodyStyle(fontSize: 13),
                  ),
                ),
                const SizedBox(height: 20),
                ListenableBuilder(
                  listenable: widget.viewModel,
                  builder: (context, _) {
                    return MandliPillButton(
                      label: 'Create fund',
                      backgroundColor: MandliColors.plum,
                      isLoading: widget.viewModel.isBusy,
                      onPressed: () async {
                        final result = await widget.viewModel.createFund(
                          name: name,
                          instalmentPaise: _instalmentRupees * 100,
                          totalShares: _totalShares,
                          dueDay: 5,
                          hostShares: _hostShares,
                          maxSharesPerMember: _maxSharesPerMember,
                          cycleFrequency: CycleFrequency.custom,
                          totalDurationDays: _totalDurationDays,
                        );
                        if (!mounted || !sheetContext.mounted) return;
                        if (result != null) {
                          Navigator.of(sheetContext).pop();
                          Navigator.of(context).pop(result);
                        }
                      },
                    );
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final durationMonths = _totalDurationDays >= 30
        ? (_totalDurationDays / 30).round()
        : 1;
    final potPaise = _instalmentRupees * durationMonths * 100;
    final totalPoolPaise =
        _instalmentRupees * _totalShares * durationMonths * 100;
    final daysPerDraw = _totalShares >= 2 && _totalDurationDays >= _totalShares
        ? (_totalDurationDays / _totalShares).round()
        : 0;

    return Scaffold(
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        elevation: 0,
        title: Text('New fund', style: MandliTheme.headingStyle(fontSize: 22)),
      ),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  TextField(
                    controller: _nameController,
                    textCapitalization: TextCapitalization.words,
                    decoration: const InputDecoration(
                      labelText: 'Fund name',
                      hintText: 'College Gang',
                    ),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    controller: _instalmentController,
                    keyboardType: TextInputType.number,
                    onChanged: (_) => setState(() {}),
                    decoration: const InputDecoration(
                      labelText: 'Monthly deposit per share (₹)',
                      hintText: '100',
                      prefixText: '₹',
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Total fund duration (divided by members)',
                    style: MandliTheme.bodyStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final preset in [
                        (label: '3 mo', days: 90),
                        (label: '6 mo', days: 180),
                        (label: '10 mo', days: 300),
                        (label: '12 mo', days: 360),
                      ])
                        ChoiceChip(
                          label: Text(preset.label),
                          selected: _totalDurationDays == preset.days,
                          onSelected: (_) {
                            setState(() {
                              _durationDaysController.text = '${preset.days}';
                            });
                          },
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _durationDaysController,
                    keyboardType: TextInputType.number,
                    onChanged: (_) => setState(() {}),
                    decoration: const InputDecoration(
                      labelText: 'Total duration in days',
                      hintText: '180',
                      helperText: 'Example: 180 days (6 months) ÷ 5 members = every 36 days',
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Number of members / shares',
                    style: MandliTheme.bodyStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    children: [
                      for (final count in [4, 5, 6, 10, 12])
                        ChoiceChip(
                          label: Text('$count'),
                          selected: _totalShares == count,
                          onSelected: (_) {
                            setState(() {
                              _sharesController.text = '$count';
                              if (_maxSharesPerMember > count) {
                                _maxSharesPerMember = count;
                              }
                              if (_hostShares > _maxSharesPerMember) {
                                _hostShares = _maxSharesPerMember;
                              }
                            });
                          },
                        ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _sharesController,
                    keyboardType: TextInputType.number,
                    onChanged: (_) => setState(() {}),
                    decoration: const InputDecoration(
                      labelText: 'Custom number of shares / draws',
                      hintText: '5',
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Max shares one person can hold',
                    style: MandliTheme.bodyStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    children: [
                      for (final limit in [1, 2, 3, 4, 5])
                        ChoiceChip(
                          label: Text('$limit'),
                          selected: _maxSharesPerMember == limit,
                          onSelected: (_) {
                            setState(() {
                              _maxSharesPerMember = limit;
                              if (_hostShares > limit) {
                                _hostShares = limit;
                              }
                            });
                          },
                        ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Your shares',
                    style: MandliTheme.bodyStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    children: [
                      for (var s = 1; s <= _maxSharesPerMember; s++)
                        ChoiceChip(
                          label: Text(s == 1 ? '1 share' : '$s shares'),
                          selected: _hostShares == s,
                          onSelected: (_) {
                            setState(() => _hostShares = s);
                          },
                        ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  Text(
                    potPaise > 0 && daysPerDraw > 0
                        ? 'Total pool ${formatRupeesFromPaise(totalPoolPaise)} · '
                              '${formatRupeesFromPaise(potPaise)} / winner\n'
                              'Monthly deposits · $_totalShares draws (every $daysPerDraw days)'
                        : 'Enter monthly deposit, duration, and shares to see pot',
                    style: MandliTheme.headingStyle(
                      fontSize: 15,
                      color: MandliColors.jade,
                      tabularFigures: true,
                    ),
                  ),
                  if (_validationError != null) ...[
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
                            _validationError!,
                            style: MandliTheme.bodyStyle(
                              fontSize: 14,
                              color: MandliColors.red,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 28),
                  MandliPillButton(
                    label: 'Review rules',
                    backgroundColor: MandliColors.plum,
                    onPressed: _reviewAndCreate,
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
