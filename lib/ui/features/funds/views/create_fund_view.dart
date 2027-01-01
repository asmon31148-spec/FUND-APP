import 'package:mandli/domain/models/fund.dart';
import 'package:mandli/ui/core/theme/mandli_colors.dart';
import 'package:mandli/ui/core/theme/mandli_theme.dart';
import 'package:mandli/ui/core/utils/currency_format.dart';
import 'package:mandli/ui/core/widgets/mandli_pill_button.dart';
import 'package:mandli/ui/features/funds/view_models/fund_list_view_model.dart';
import 'package:material_ui/material_ui.dart';

/// Page 7 "New fund" screen with live pot/cycle preview and rule review.
class CreateFundView extends StatefulWidget {
  const CreateFundView({super.key, required this.viewModel});

  final FundListViewModel viewModel;

  @override
  State<CreateFundView> createState() => _CreateFundViewState();
}

class _CreateFundViewState extends State<CreateFundView> {
  final _nameController = TextEditingController();
  final _instalmentController = TextEditingController(text: '500');
  final _sharesController = TextEditingController(text: '10');
  final _dueDayController = TextEditingController(text: '5');
  final _customDaysController = TextEditingController(text: '10');
  CycleFrequency _cycleFrequency = CycleFrequency.monthly;
  int _maxSharesPerMember = 2;
  int _hostShares = 1;
  String? _validationError;

  @override
  void dispose() {
    _nameController.dispose();
    _instalmentController.dispose();
    _sharesController.dispose();
    _dueDayController.dispose();
    _customDaysController.dispose();
    super.dispose();
  }

  int get _instalmentRupees =>
      int.tryParse(_instalmentController.text.trim()) ?? 0;
  int get _totalShares => int.tryParse(_sharesController.text.trim()) ?? 0;
  int get _dueDay => int.tryParse(_dueDayController.text.trim()) ?? 0;

  void _reviewAndCreate() {
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      setState(() => _validationError = 'Enter a fund name.');
      return;
    }
    if (_instalmentRupees <= 0) {
      setState(() => _validationError = 'Instalment must be more than ₹0.');
      return;
    }
    if (_totalShares < 2) {
      setState(() => _validationError = 'A fund needs at least 2 shares.');
      return;
    }
    if (_dueDay < 1 || _dueDay > 28) {
      setState(
        () => _validationError =
            'Monthly payment day must be between 1 and 28.',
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
                          dueDay: _dueDay,
                          hostShares: _hostShares,
                          maxSharesPerMember: _maxSharesPerMember,
                          cycleFrequency: _cycleFrequency,
                          cycleIntervalDays:
                              _cycleFrequency == CycleFrequency.custom
                                  ? (int.tryParse(
                                            _customDaysController.text.trim(),
                                          ) ??
                                          10)
                                      .clamp(1, 365)
                                  : null,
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
    final potPaise = _instalmentRupees * _totalShares * 100;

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
                    decoration: InputDecoration(
                      labelText:
                          '${_cycleFrequency.label} deposit amount (₹)',
                      hintText: '500',
                      prefixText: '₹',
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Payment schedule (how often)',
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
                      for (final freq in CycleFrequency.values)
                        ChoiceChip(
                          label: Text(freq.label),
                          selected: _cycleFrequency == freq,
                          onSelected: (_) {
                            setState(() => _cycleFrequency = freq);
                          },
                        ),
                    ],
                  ),
                  if (_cycleFrequency == CycleFrequency.custom) ...[
                    const SizedBox(height: 12),
                    TextField(
                      controller: _customDaysController,
                      keyboardType: TextInputType.number,
                      onChanged: (_) => setState(() {}),
                      decoration: const InputDecoration(
                        labelText: 'Days between each cycle',
                        hintText: '10',
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),
                  Text(
                    'Total shares / draws',
                    style: MandliTheme.bodyStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    children: [
                      for (final months in [4, 6, 10, 12])
                        ChoiceChip(
                          label: Text('$months'),
                          selected: _totalShares == months,
                          onSelected: (_) {
                            setState(() {
                              _sharesController.text = '$months';
                              if (_maxSharesPerMember > months) {
                                _maxSharesPerMember = months;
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
                      labelText: 'Number of shares / members',
                      hintText: '10',
                    ),
                  ),
                  if (_cycleFrequency == CycleFrequency.monthly) ...[
                    const SizedBox(height: 16),
                    TextField(
                      controller: _dueDayController,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'Monthly money deposit date (1 to 28)',
                        hintText: '5',
                        helperText:
                            'Day of every month members pay into the pot',
                      ),
                    ),
                  ],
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
                    potPaise > 0 && _totalShares >= 2
                        ? 'Pot ${formatRupeesFromPaise(potPaise)} · $_totalShares ${_cycleFrequency.label.toLowerCase()} cycles'
                        : 'Enter amount and shares to see pot',
                    style: MandliTheme.headingStyle(
                      fontSize: 17,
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
