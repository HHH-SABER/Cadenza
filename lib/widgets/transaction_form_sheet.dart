import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/currency.dart';
import '../models/daily_transaction.dart';
import '../providers/settings_controller.dart';
import '../providers/transactions_controller.dart';
import 'cadenza_date_picker.dart';
import 'currency_dropdown.dart';

Future<void> showTransactionFormSheet(
  BuildContext context, {
  DailyTransaction? existing,
}) {
  return showModalBottomSheet<void>(
    useRootNavigator: true,
    isScrollControlled: true,
    context: context,
    builder: (context) => TransactionFormSheet(existing: existing),
  );
}

class TransactionFormSheet extends ConsumerStatefulWidget {
  const TransactionFormSheet({super.key, this.existing});

  final DailyTransaction? existing;

  @override
  ConsumerState<TransactionFormSheet> createState() =>
      _TransactionFormSheetState();
}

class _TransactionFormSheetState extends ConsumerState<TransactionFormSheet> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _amountCtrl;
  late final TextEditingController _noteCtrl;
  late final TextEditingController _customCategoryCtrl;

  late TransactionType _type;
  late String _category;
  late DateTime _date;

  /// Null follows the main currency, like a subscription's billing currency.
  late Currency? _currency;
  bool _saving = false;

  bool get _isEditing => widget.existing != null;

  List<String> get _presets => _type == TransactionType.expense
      ? expenseCategoryKeys
      : incomeCategoryKeys;

  @override
  void initState() {
    super.initState();
    final e = widget.existing;
    _type = e?.type ?? TransactionType.expense;
    _category = e?.category ?? _presets.first;
    _date = e?.date ?? DateTime.now();
    _currency = e?.currency;
    _amountCtrl = TextEditingController(
      text: e == null ? '' : e.amount.toStringAsFixed(2),
    );
    _noteCtrl = TextEditingController(text: e?.note ?? '');
    final isPreset = _presets.contains(_category);
    _customCategoryCtrl = TextEditingController(
      text: isPreset ? '' : _category,
    );
  }

  @override
  void dispose() {
    _amountCtrl.dispose();
    _noteCtrl.dispose();
    _customCategoryCtrl.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final picked = await showCadenzaDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
      helpText: 'ledger.date'.tr(),
    );
    if (picked != null && mounted) {
      setState(() => _date = picked);
    }
  }

  Future<void> _save() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    final parsed = double.tryParse(
      _amountCtrl.text.trim().replaceAll(',', '.'),
    );
    if (parsed == null || parsed <= 0) return;

    final customCat = _customCategoryCtrl.text.trim();
    final effectiveCategory = customCat.isNotEmpty ? customCat : _category;

    setState(() => _saving = true);
    try {
      final notifier = ref.read(transactionsControllerProvider.notifier);
      final existing = widget.existing;
      if (existing != null) {
        // Built by hand: copyWith can't clear the currency back to "main".
        await notifier.updateTransaction(
          DailyTransaction(
            id: existing.id,
            amount: parsed,
            type: _type,
            category: effectiveCategory,
            date: _date,
            note: _noteCtrl.text.trim(),
            currency: _currency,
            fxRateAtCharge: existing.fxRateAtCharge,
            fxBaseCurrency: existing.fxBaseCurrency,
          ),
        );
      } else {
        await notifier.addTransaction(
          amount: parsed,
          type: _type,
          category: effectiveCategory,
          date: _date,
          note: _noteCtrl.text.trim(),
          currency: _currency,
        );
      }
      if (mounted) {
        Navigator.pop(context);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('$e')));
      }
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  Future<void> _delete() async {
    final existing = widget.existing;
    if (existing == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('ledger.delete_title'.tr()),
        content: Text(
          'ledger.delete_confirm'.tr(
            args: [transactionCategoryLabel(existing.category)],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: Text('home.cancel'.tr()),
          ),
          TextButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: Text(
              'home.delete'.tr(),
              style: TextStyle(color: Theme.of(ctx).colorScheme.error),
            ),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;

    setState(() => _saving = true);
    try {
      await ref
          .read(transactionsControllerProvider.notifier)
          .deleteTransaction(existing.id);
      if (mounted) {
        Navigator.pop(context);
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('$e')));
      }
    } finally {
      if (mounted) {
        setState(() => _saving = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final mainCurrency = ref.watch(
      settingsControllerProvider.select((s) => s.value?.currency),
    );
    final currency = _currency ?? mainCurrency;
    final symbol = currency?.displaySymbol ?? '';
    final bottomInset = MediaQuery.viewInsetsOf(context).bottom;
    final dateText = DateFormat.yMMMd(context.locale.toString()).format(_date);

    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 20, 20, 20 + bottomInset),
        child: SingleChildScrollView(
          child: Form(
            key: _formKey,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        _isEditing
                            ? 'ledger.edit_title'.tr()
                            : 'ledger.add_title'.tr(),
                        style: theme.textTheme.titleLarge?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    if (_isEditing)
                      IconButton(
                        tooltip: 'home.delete'.tr(),
                        onPressed: _saving ? null : _delete,
                        icon: Icon(Icons.delete_outline, color: cs.error),
                      ),
                    IconButton(
                      tooltip: 'dialogs.close_btn'.tr(),
                      onPressed: _saving ? null : () => Navigator.pop(context),
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                SegmentedButton<TransactionType>(
                  segments: [
                    ButtonSegment(
                      value: TransactionType.expense,
                      label: Text('ledger.expense'.tr()),
                      icon: const Icon(Icons.arrow_upward, size: 16),
                    ),
                    ButtonSegment(
                      value: TransactionType.income,
                      label: Text('ledger.income'.tr()),
                      icon: const Icon(Icons.arrow_downward, size: 16),
                    ),
                  ],
                  selected: {_type},
                  onSelectionChanged: _saving
                      ? null
                      : (selected) {
                          setState(() {
                            _type = selected.first;
                            if (!_presets.contains(_category)) {
                              _category = _presets.first;
                            }
                          });
                        },
                ),
                const SizedBox(height: 16),
                TextFormField(
                  controller: _amountCtrl,
                  enabled: !_saving,
                  autofocus: !_isEditing,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: InputDecoration(
                    labelText: 'dialogs.amount_label'.tr(),
                    prefixText: symbol.isEmpty ? null : '$symbol ',
                    suffixIcon: currency == null
                        ? null
                        : Padding(
                            padding: const EdgeInsets.only(right: 4),
                            child: CurrencyDropdown(
                              value: currency,
                              onChanged: (c) {
                                if (_saving) return;
                                setState(
                                  () => _currency = c == mainCurrency ? null : c,
                                );
                              },
                            ),
                          ),
                    suffixIconConstraints: const BoxConstraints(),
                    border: const OutlineInputBorder(),
                  ),
                  validator: (value) {
                    final numVal = double.tryParse(
                      (value ?? '').trim().replaceAll(',', '.'),
                    );
                    if (numVal == null || !numVal.isFinite || numVal <= 0) {
                      return 'dialogs.invalid_number'.tr();
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 14),
                Text(
                  'detail.category'.tr(),
                  style: theme.textTheme.labelLarge?.copyWith(
                    color: cs.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    for (final key in _presets)
                      ChoiceChip(
                        label: Text('ledger.categories.$key'.tr()),
                        selected:
                            _customCategoryCtrl.text.trim().isEmpty &&
                            _category == key,
                        onSelected: _saving
                            ? null
                            : (_) {
                                setState(() {
                                  _category = key;
                                  _customCategoryCtrl.clear();
                                });
                              },
                      ),
                  ],
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: _customCategoryCtrl,
                  enabled: !_saving,
                  decoration: InputDecoration(
                    labelText: 'ledger.custom_category'.tr(),
                    hintText: 'ledger.custom_category_hint'.tr(),
                    border: const OutlineInputBorder(),
                    isDense: true,
                  ),
                  onChanged: (_) => setState(() {}),
                ),
                const SizedBox(height: 12),
                ListTile(
                  contentPadding: const EdgeInsets.symmetric(horizontal: 12),
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(10),
                    side: BorderSide(color: cs.outline.withValues(alpha: 0.5)),
                  ),
                  leading: const Icon(Icons.calendar_today_outlined, size: 20),
                  title: Text('ledger.date'.tr()),
                  trailing: Text(
                    dateText,
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  onTap: _saving ? null : _pickDate,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _noteCtrl,
                  enabled: !_saving,
                  decoration: InputDecoration(
                    labelText: 'dialogs.note_label'.tr(),
                    hintText: 'detail.note_hint'.tr(),
                    border: const OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 18),
                FilledButton(
                  onPressed: _saving ? null : _save,
                  child: Text('common.save'.tr()),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
