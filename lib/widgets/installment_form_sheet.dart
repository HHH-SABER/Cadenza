import 'dart:math' as math;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/currency.dart';
import '../models/daily_transaction.dart';
import '../models/installment_plan.dart';
import '../providers/installments_controller.dart';
import '../providers/settings_controller.dart';
import '../utils/installment_notification_plan.dart';
import 'cadenza_date_picker.dart';
import 'currency_dropdown.dart';

const List<int> _periodPresets = <int>[3, 6, 9, 12, 18, 24];
const int _minPeriods = 1;
const int _maxPeriods = 120;

DateTime _dateOnly(DateTime value) => DateTime(value.year, value.month, value.day);

double? _parseNumber(String raw) {
  final normalized = raw.trim().replaceAll(',', '.');
  if (normalized.isEmpty) return null;
  final parsed = double.tryParse(normalized);
  if (parsed == null || !parsed.isFinite) return null;
  return parsed;
}

DateTime _nextDateForDay(DateTime from, int day) {
  final base = _dateOnly(from);
  final daysThisMonth = DateTime(base.year, base.month + 1, 0).day;
  final thisMonth = DateTime(base.year, base.month, day.clamp(1, daysThisMonth));
  if (thisMonth.isAfter(base)) return thisMonth;
  final nextMonth = DateTime(base.year, base.month + 1);
  final daysNextMonth = DateTime(nextMonth.year, nextMonth.month + 1, 0).day;
  return DateTime(nextMonth.year, nextMonth.month, day.clamp(1, daysNextMonth));
}

Future<InstallmentPlanWithSchedules?> showInstallmentFormSheet(
  BuildContext context, {
  InstallmentKind initialKind = InstallmentKind.bill,
}) {
  return showModalBottomSheet<InstallmentPlanWithSchedules>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (context) => InstallmentFormSheet(initialKind: initialKind),
  );
}

class InstallmentFormSheet extends ConsumerStatefulWidget {
  const InstallmentFormSheet({
    super.key,
    this.initialKind = InstallmentKind.bill,
  });

  final InstallmentKind initialKind;

  @override
  ConsumerState<InstallmentFormSheet> createState() =>
      _InstallmentFormSheetState();
}

class _InstallmentFormSheetState extends ConsumerState<InstallmentFormSheet> {
  final _formKey = GlobalKey<FormState>();
  final _titleCtrl = TextEditingController();
  final _amountCtrl = TextEditingController();
  final _customProviderCtrl = TextEditingController();
  final _downPaymentCtrl = TextEditingController();
  final _customPeriodsCtrl = TextEditingController();
  final _feeCtrl = TextEditingController();
  final Set<int> _reminderDays = <int>{0, 1};

  late InstallmentKind _kind;
  InstallmentProviderType _providerType = InstallmentProviderType.huabei;
  int _repaymentDay = InstallmentProviderType.huabei.defaultRepaymentDay;
  bool _repaymentDayTouched = false;
  String _category = 'shopping';
  int _presetPeriods = 12;
  int _paidPeriods = 0;
  InstallmentFeeMode _feeMode = InstallmentFeeMode.interestFree;
  DateTime _purchaseDate = _dateOnly(DateTime.now());
  late DateTime _firstDueDate;
  InstallmentAccountingMode _accountingMode =
      InstallmentAccountingMode.perPeriodFull;
  bool _recordDownPayment = true;
  bool _recordUpfront = true;
  Currency? _currency;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    _kind = widget.initialKind;
    _firstDueDate = _nextDateForDay(_purchaseDate, _repaymentDay);
  }

  @override
  void dispose() {
    _titleCtrl.dispose();
    _amountCtrl.dispose();
    _customProviderCtrl.dispose();
    _downPaymentCtrl.dispose();
    _customPeriodsCtrl.dispose();
    _feeCtrl.dispose();
    super.dispose();
  }

  int? get _effectivePeriods {
    final raw = _customPeriodsCtrl.text.trim();
    if (raw.isEmpty) return _presetPeriods;
    final parsed = int.tryParse(raw);
    if (parsed == null || parsed < _minPeriods || parsed > _maxPeriods) {
      return null;
    }
    return parsed;
  }

  int get _maxPaidPeriods {
    final periods = _effectivePeriods;
    if (periods == null) return _paidPeriods;
    return math.max(0, periods - 1);
  }

  List<int> get _sortedReminderDays => _reminderDays.toList()..sort();

  double get _parsedDownPayment {
    if (_kind != InstallmentKind.purchase) return 0;
    final parsed = _parseNumber(_downPaymentCtrl.text) ?? 0;
    return math.max<double>(0, parsed);
  }

  String get _resolvedProviderName {
    if (_providerType != InstallmentProviderType.custom) {
      return 'installments.${_providerType.key}'.tr();
    }
    final custom = _customProviderCtrl.text.trim();
    return custom.isEmpty ? 'installments.custom'.tr() : custom;
  }

  List<InstallmentAccountingMode> get _accountingModes =>
      _kind == InstallmentKind.bill
      ? const <InstallmentAccountingMode>[
          InstallmentAccountingMode.perPeriodFull,
          InstallmentAccountingMode.feeOnly,
        ]
      : const <InstallmentAccountingMode>[
          InstallmentAccountingMode.perPeriodFull,
          InstallmentAccountingMode.purchaseUpfront,
        ];

  String _feeModeLabel(InstallmentFeeMode mode) => switch (mode) {
    InstallmentFeeMode.interestFree => 'installments.fee_interest_free'.tr(),
    InstallmentFeeMode.perPeriodFee => 'installments.fee_per_period'.tr(),
    InstallmentFeeMode.totalFee => 'installments.fee_total'.tr(),
    InstallmentFeeMode.monthlyRate => 'installments.fee_monthly_rate'.tr(),
  };

  String _accountingModeLabel(InstallmentAccountingMode mode) => switch (mode) {
    InstallmentAccountingMode.perPeriodFull =>
      'installments.mode_per_period_full'.tr(),
    InstallmentAccountingMode.feeOnly => 'installments.mode_fee_only'.tr(),
    InstallmentAccountingMode.purchaseUpfront =>
      'installments.mode_purchase_upfront'.tr(),
  };

  
  InstallmentPlan _composePlan({
    required String id,
    required double principal,
    required double downPayment,
    required int periods,
    required double feeInput,
  }) {
    return InstallmentPlan(
      id: id,
      kind: _kind,
      providerType: _providerType,
      providerName: _resolvedProviderName,
      title: _titleCtrl.text.trim(),
      category: _kind == InstallmentKind.purchase ? _category : '',
      currency: _currency?.name,
      totalPrincipal: principal,
      downPayment: _kind == InstallmentKind.purchase ? downPayment : 0,
      totalFee: computeTotalFee(
        principal: principal,
        periods: periods,
        feeMode: _feeMode,
        inputFee: feeInput,
        monthlyRatePercent: feeInput,
      ),
      feeMode: _feeMode,
      monthlyRate: _feeMode == InstallmentFeeMode.monthlyRate ? feeInput : null,
      totalPeriods: periods,
      purchaseDate: _purchaseDate,
      firstDueDate: _firstDueDate,
      repaymentDay: _repaymentDay,
      accountingMode: _accountingMode,
      reminderLeadDays: _sortedReminderDays,
      createdAt: DateTime.now(),
    );
  }

  void _onKindChanged(InstallmentKind kind) {
    if (kind == _kind) return;
    setState(() {
      _kind = kind;
      if (kind == InstallmentKind.bill &&
          _accountingMode == InstallmentAccountingMode.purchaseUpfront) {
        _accountingMode = InstallmentAccountingMode.perPeriodFull;
      } else if (kind == InstallmentKind.purchase &&
          _accountingMode == InstallmentAccountingMode.feeOnly) {
        _accountingMode = InstallmentAccountingMode.perPeriodFull;
      }
    });
  }

  void _onProviderChanged(InstallmentProviderType type) {
    if (type == _providerType) return;
    setState(() {
      _providerType = type;
      if (!_repaymentDayTouched) {
        _repaymentDay = type.defaultRepaymentDay;
        _firstDueDate = _nextDateForDay(_purchaseDate, _repaymentDay);
      }
    });
  }

  void _onRepaymentDayChanged(int day) {
    setState(() {
      _repaymentDay = day;
      _repaymentDayTouched = true;
    });
  }

  void _selectPresetPeriods(int preset) {
    setState(() {
      _presetPeriods = preset;
      _customPeriodsCtrl.clear();
      final maxPaid = math.max(0, preset - 1);
      if (_paidPeriods > maxPaid) {
        _paidPeriods = maxPaid;
      }
    });
  }

  void _onCustomPeriodsChanged() {
    setState(() {
      final periods = _effectivePeriods;
      if (periods != null) {
        final maxPaid = math.max(0, periods - 1);
        if (_paidPeriods > maxPaid) {
          _paidPeriods = maxPaid;
        }
      }
    });
  }

  Future<void> _pickPurchaseDate() async {
    final picked = await showCadenzaDatePicker(
      context: context,
      initialDate: _purchaseDate,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
      helpText: _kind == InstallmentKind.bill
          ? 'installments.bill_date'.tr()
          : 'installments.purchase_date'.tr(),
    );
    if (picked != null && mounted) {
      setState(() {
        _purchaseDate = _dateOnly(picked);
        if (!_firstDueDate.isAfter(_purchaseDate)) {
          _firstDueDate = _nextDateForDay(_purchaseDate, _repaymentDay);
        }
      });
    }
  }

  Future<void> _pickFirstDueDate() async {
    final picked = await showCadenzaDatePicker(
      context: context,
      initialDate: _firstDueDate,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
      helpText: 'installments.first_due_date'.tr(),
    );
    if (picked != null && mounted) {
      setState(() => _firstDueDate = _dateOnly(picked));
    }
  }

  Future<void> _save() async {
    if (_saving) return;
    if (!(_formKey.currentState?.validate() ?? false)) return;

    final amount = _parseNumber(_amountCtrl.text);
    if (amount == null || amount <= 0) return;

    final periods = _effectivePeriods;
    if (periods == null || periods < _minPeriods || periods > _maxPeriods) {
      return;
    }

    final downPayment = _kind == InstallmentKind.purchase
        ? (_parseNumber(_downPaymentCtrl.text) ?? 0)
        : 0.0;
    if (downPayment < 0) return;
    if (_kind == InstallmentKind.purchase && downPayment >= amount) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text('installments.validation_down_payment_ge_price'.tr()),
        ),
      );
      return;
    }

    final principal = _kind == InstallmentKind.purchase
        ? amount - downPayment
        : amount;
    if (principal <= 0) return;

    final feeInput = _feeMode == InstallmentFeeMode.interestFree
        ? 0.0
        : (_parseNumber(_feeCtrl.text) ?? 0.0);
    if (feeInput < 0) return;

    final plan = _composePlan(
      id: InstallmentPlan.newId(),
      principal: principal,
      downPayment: downPayment,
      periods: periods,
      feeInput: feeInput,
    );
    final recordDownPaymentTx =
        _kind == InstallmentKind.purchase &&
        _recordDownPayment &&
        downPayment > 0;
    final recordUpfrontPurchaseTx =
        _kind == InstallmentKind.purchase &&
        _accountingMode == InstallmentAccountingMode.purchaseUpfront &&
        _recordUpfront;

    setState(() => _saving = true);
    try {
      final created = await ref
          .read(installmentsControllerProvider.notifier)
          .createPlan(
            plan: plan,
            initialPaidCount: _paidPeriods,
            recordDownPaymentTx: recordDownPaymentTx,
            recordUpfrontPurchaseTx: recordUpfrontPurchaseTx,
          );
      if (mounted) {
        Navigator.of(context).pop(created);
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
    final localeStr = context.locale.toString();
    final dateFormat = DateFormat.yMMMd(localeStr);
    final monthFormat = DateFormat.yMMM(localeStr);

    final amount = _parseNumber(_amountCtrl.text) ?? 0;
    final downPayment = _parsedDownPayment;
    final principal = _kind == InstallmentKind.purchase
        ? math.max<double>(0, amount - downPayment)
        : math.max<double>(0, amount);
    final feeInput = _feeMode == InstallmentFeeMode.interestFree
        ? 0.0
        : math.max<double>(0, _parseNumber(_feeCtrl.text) ?? 0.0);
    final periods = _effectivePeriods ?? 0;
    final draftPlan = _composePlan(
      id: 'preview',
      principal: principal,
      downPayment: downPayment,
      periods: periods,
      feeInput: feeInput,
    );
    final previewSchedules = generateInstallmentSchedules(plan: draftPlan);
    final periodAmount = previewSchedules.isEmpty
        ? 0.0
        : previewSchedules.last.totalAmount;
    final firstPeriodAmount = previewSchedules.isEmpty
        ? 0.0
        : previewSchedules.first.totalAmount;
    final showFirstPeriod =
        previewSchedules.length > 1 &&
        (firstPeriodAmount - periodAmount).abs() > 0.001;
    final interestFree =
        draftPlan.feeMode == InstallmentFeeMode.interestFree ||
        draftPlan.totalFee <= 0;
    final apr = estimateEffectiveApr(
      principal: principal,
      totalFee: draftPlan.totalFee,
      periods: periods,
    );
    final payoffText = previewSchedules.isEmpty
        ? null
        : monthFormat.format(previewSchedules.last.dueDate);

    final canRecordDownPayment = _parsedDownPayment > 0;

    return Padding(
      padding: EdgeInsets.only(bottom: bottomInset),
      child: Center(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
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
                          'installments.add_installment'.tr(),
                          style: theme.textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.bold,
                          ),
                        ),
                      ),
                      IconButton(
                        tooltip: MaterialLocalizations.of(
                          context,
                        ).closeButtonTooltip,
                        onPressed: _saving
                            ? null
                            : () => Navigator.of(context).pop(),
                        icon: const Icon(Icons.close),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: SegmentedButton<InstallmentKind>(
                      showSelectedIcon: false,
                      segments: [
                        ButtonSegment(
                          value: InstallmentKind.bill,
                          label: Text('installments.bill_title'.tr()),
                        ),
                        ButtonSegment(
                          value: InstallmentKind.purchase,
                          label: Text('installments.purchase_title'.tr()),
                        ),
                      ],
                      selected: <InstallmentKind>{_kind},
                      onSelectionChanged: _saving
                          ? null
                          : (selection) => _onKindChanged(selection.first),
                    ),
                  ),
                  const SizedBox(height: 16),
                  _SectionLabel('installments.provider_label'.tr()),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final type in InstallmentProviderType.values)
                        _buildProviderChip(theme, cs, type),
                    ],
                  ),
                  if (_providerType == InstallmentProviderType.custom) ...[
                    const SizedBox(height: 10),
                    TextFormField(
                      controller: _customProviderCtrl,
                      enabled: !_saving,
                      decoration: InputDecoration(
                        labelText: 'installments.custom'.tr(),
                        hintText: 'installments.custom_provider_hint'.tr(),
                        border: const OutlineInputBorder(),
                        isDense: true,
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),
                  TextFormField(
                    controller: _titleCtrl,
                    enabled: !_saving,
                    decoration: InputDecoration(
                      labelText: _kind == InstallmentKind.bill
                          ? 'installments.bill_name'.tr()
                          : 'installments.item_name'.tr(),
                      hintText: _kind == InstallmentKind.bill
                          ? 'installments.bill_name_hint'.tr()
                          : 'installments.item_name_hint'.tr(),
                      border: const OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 14),
                  TextFormField(
                    controller: _amountCtrl,
                    enabled: !_saving,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: InputDecoration(
                      labelText: _kind == InstallmentKind.bill
                          ? 'installments.principal_amount'.tr()
                          : 'installments.item_total_price'.tr(),
                      prefixText: symbol.isEmpty ? null : '$symbol ',
                      suffixIcon: currency == null
                          ? null
                          : Padding(
                              padding: const EdgeInsets.only(right: 4),
                              child: CurrencyDropdown(
                                value: currency,
                                onChanged: (c) {
                                  if (_saving) return;
                                  setState(() {
                                    _currency = c == mainCurrency ? null : c;
                                  });
                                },
                              ),
                            ),
                      suffixIconConstraints: const BoxConstraints(),
                      border: const OutlineInputBorder(),
                    ),
                    onChanged: (_) => setState(() {}),
                    validator: (value) {
                      final parsed = _parseNumber(value ?? '');
                      if (parsed == null || parsed <= 0) {
                        return 'installments.validation_invalid_amount'.tr();
                      }
                      return null;
                    },
                  ),
                  if (_kind == InstallmentKind.purchase) ...[
                    const SizedBox(height: 14),
                    TextFormField(
                      controller: _downPaymentCtrl,
                      enabled: !_saving,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: InputDecoration(
                        labelText: 'installments.down_payment'.tr(),
                        prefixText: symbol.isEmpty ? null : '$symbol ',
                        border: const OutlineInputBorder(),
                      ),
                      onChanged: (_) => setState(() {}),
                      validator: (value) {
                        final raw = (value ?? '').trim();
                        if (raw.isEmpty) return null;
                        final parsed = _parseNumber(raw);
                        if (parsed == null || parsed < 0) {
                          return 'dialogs.invalid_number'.tr();
                        }
                        final total = _parseNumber(_amountCtrl.text);
                        if (total != null && total > 0 && parsed >= total) {
                          return 'installments.validation_down_payment_ge_price'
                              .tr();
                        }
                        return null;
                      },
                    ),
                    SwitchListTile.adaptive(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      title: Text('installments.record_down_payment'.tr()),
                      value: canRecordDownPayment && _recordDownPayment,
                      onChanged: (!_saving && canRecordDownPayment)
                          ? (value) =>
                                setState(() => _recordDownPayment = value)
                          : null,
                    ),
                    const SizedBox(height: 6),
                    _SectionLabel('detail.category'.tr()),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final key in expenseCategoryKeys)
                          ChoiceChip(
                            label: Text(transactionCategoryLabel(key)),
                            selected: _category == key,
                            onSelected: _saving
                                ? null
                                : (_) => setState(() => _category = key),
                          ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 16),
                  _SectionLabel('installments.total_periods'.tr()),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final preset in _periodPresets)
                        ChoiceChip(
                          label: Text('$preset'),
                          selected:
                              _customPeriodsCtrl.text.trim().isEmpty &&
                              _presetPeriods == preset,
                          onSelected: _saving
                              ? null
                              : (_) => _selectPresetPeriods(preset),
                        ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  TextFormField(
                    controller: _customPeriodsCtrl,
                    enabled: !_saving,
                    keyboardType: TextInputType.number,
                    decoration: InputDecoration(
                      labelText: 'installments.custom_periods'.tr(),
                      hintText: '$_minPeriods – $_maxPeriods',
                      border: const OutlineInputBorder(),
                      isDense: true,
                    ),
                    onChanged: (_) => _onCustomPeriodsChanged(),
                    validator: (value) {
                      final raw = (value ?? '').trim();
                      if (raw.isEmpty) return null;
                      final parsed = int.tryParse(raw);
                      if (parsed == null ||
                          parsed < _minPeriods ||
                          parsed > _maxPeriods) {
                        return 'installments.validation_invalid_periods'.tr();
                      }
                      return null;
                    },
                  ),
                  const SizedBox(height: 14),
                  _SectionLabel('installments.paid_periods'.tr()),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      IconButton.outlined(
                        tooltip: '-',
                        onPressed: (!_saving && _paidPeriods > 0)
                            ? () => setState(() => _paidPeriods--)
                            : null,
                        icon: const Icon(Icons.remove),
                      ),
                      Expanded(
                        child: Center(
                          child: Text(
                            '$_paidPeriods',
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.bold,
                            ),
                          ),
                        ),
                      ),
                      IconButton.outlined(
                        tooltip: '+',
                        onPressed: (!_saving && _paidPeriods < _maxPaidPeriods)
                            ? () => setState(() => _paidPeriods++)
                            : null,
                        icon: const Icon(Icons.add),
                      ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'installments.paid_periods_hint'.tr(),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 16),
                  _SectionLabel('installments.fee_mode'.tr()),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      for (final mode in InstallmentFeeMode.values)
                        ChoiceChip(
                          label: Text(_feeModeLabel(mode)),
                          selected: _feeMode == mode,
                          onSelected: _saving
                              ? null
                              : (_) => setState(() => _feeMode = mode),
                        ),
                    ],
                  ),
                  if (_feeMode != InstallmentFeeMode.interestFree) ...[
                    const SizedBox(height: 10),
                    TextFormField(
                      controller: _feeCtrl,
                      enabled: !_saving,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: InputDecoration(
                        labelText: _feeMode == InstallmentFeeMode.monthlyRate
                            ? 'installments.fee_monthly_rate'.tr()
                            : _feeMode == InstallmentFeeMode.totalFee
                            ? 'installments.total_fee_label'.tr()
                            : 'installments.fee_per_period'.tr(),
                        hintText: _feeMode == InstallmentFeeMode.monthlyRate
                            ? 'installments.rate_percent_hint'.tr()
                            : 'installments.fee_amount_hint'.tr(),
                        prefixText:
                            _feeMode == InstallmentFeeMode.monthlyRate ||
                                symbol.isEmpty
                            ? null
                            : '$symbol ',
                        suffixText: _feeMode == InstallmentFeeMode.monthlyRate
                            ? '%'
                            : null,
                        border: const OutlineInputBorder(),
                      ),
                      onChanged: (_) => setState(() {}),
                      validator: (value) {
                        final raw = (value ?? '').trim();
                        if (raw.isEmpty) return null;
                        final parsed = _parseNumber(raw);
                        if (parsed == null || parsed < 0) {
                          return 'dialogs.invalid_number'.tr();
                        }
                        return null;
                      },
                    ),
                  ],
                  const SizedBox(height: 16),
                  _DateTile(
                    icon: Icons.calendar_today_outlined,
                    label: _kind == InstallmentKind.bill
                        ? 'installments.bill_date'.tr()
                        : 'installments.purchase_date'.tr(),
                    value: dateFormat.format(_purchaseDate),
                    onTap: _saving ? null : _pickPurchaseDate,
                  ),
                  const SizedBox(height: 10),
                  _DateTile(
                    icon: Icons.event_available_outlined,
                    label: 'installments.first_due_date'.tr(),
                    value: dateFormat.format(_firstDueDate),
                    onTap: _saving ? null : _pickFirstDueDate,
                  ),
                  const SizedBox(height: 10),
                  DropdownButtonFormField<int>(
                    initialValue: _repaymentDay,
                    isExpanded: true,
                    decoration: InputDecoration(
                      labelText: 'installments.repayment_day'.tr(),
                      border: const OutlineInputBorder(),
                    ),
                    items: [
                      for (var day = 1; day <= 31; day++)
                        DropdownMenuItem<int>(
                          value: day,
                          child: Text(
                            'installments.repayment_day_value'.tr(
                              args: ['$day'],
                            ),
                          ),
                        ),
                    ],
                    onChanged: _saving
                        ? null
                        : (value) {
                            if (value != null) {
                              _onRepaymentDayChanged(value);
                            }
                          },
                  ),
                  const SizedBox(height: 16),
                  _SectionLabel('installments.reminder_label'.tr()),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      FilterChip(
                        label: Text('installments.reminder_none'.tr()),
                        selected: _reminderDays.isEmpty,
                        onSelected: _saving
                            ? null
                            : (_) => setState(_reminderDays.clear),
                      ),
                      for (final day in kInstallmentSupportedLeadDays)
                        FilterChip(
                          label: Text(
                            day == 0
                                ? 'installments.reminder_same_day'.tr()
                                : 'installments.reminder_days_before'.tr(
                                    args: ['$day'],
                                  ),
                          ),
                          selected: _reminderDays.contains(day),
                          onSelected: _saving
                              ? null
                              : (selected) {
                                  setState(() {
                                    if (selected) {
                                      _reminderDays.add(day);
                                    } else {
                                      _reminderDays.remove(day);
                                    }
                                  });
                                },
                        ),
                    ],
                  ),
                  const SizedBox(height: 4),
                  Text(
                    'installments.reminder_hint'.tr(),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: cs.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 16),
                  _SectionLabel('installments.accounting_mode'.tr()),
                  const SizedBox(height: 8),
                  Column(
                    children: [
                      for (final mode in _accountingModes) ...[
                        _AccountingModeOption(
                          selected: _accountingMode == mode,
                          label: _accountingModeLabel(mode),
                          onTap: _saving
                              ? null
                              : () => setState(() => _accountingMode = mode),
                        ),
                        if (mode != _accountingModes.last)
                          const SizedBox(height: 8),
                      ],
                    ],
                  ),
                  if (_kind == InstallmentKind.purchase &&
                      _accountingMode ==
                          InstallmentAccountingMode.purchaseUpfront)
                    SwitchListTile.adaptive(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      title: Text('installments.record_upfront_tx'.tr()),
                      value: _recordUpfront,
                      onChanged: _saving
                          ? null
                          : (value) => setState(() => _recordUpfront = value),
                    ),
                  const SizedBox(height: 16),
                  _PreviewCard(
                    symbol: symbol,
                    principal: principal,
                    totalFee: draftPlan.totalFee,
                    periodAmount: periodAmount,
                    firstPeriodAmount: firstPeriodAmount,
                    showFirstPeriod: showFirstPeriod,
                    apr: apr,
                    interestFree: interestFree,
                    payoffText: payoffText,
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
      ),
    );
  }

  Widget _buildProviderChip(
    ThemeData theme,
    ColorScheme cs,
    InstallmentProviderType type,
  ) {
    final color = Color(type.colorValue);
    final selected = _providerType == type;
    return ChoiceChip(
      showCheckmark: false,
      avatar: Icon(Icons.circle, size: 12, color: color),
      label: Text('installments.${type.key}'.tr()),
      labelStyle: theme.textTheme.labelLarge?.copyWith(
        color: selected ? color : cs.onSurfaceVariant,
        fontWeight: selected ? FontWeight.w600 : FontWeight.w500,
      ),
      selected: selected,
      selectedColor: color.withValues(alpha: 0.16),
      side: BorderSide(
        color: selected ? color : cs.outline.withValues(alpha: 0.4),
      ),
      onSelected: _saving ? null : (_) => _onProviderChanged(type),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  const _SectionLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Text(
      text,
      style: theme.textTheme.labelLarge?.copyWith(
        color: theme.colorScheme.onSurfaceVariant,
      ),
    );
  }
}

class _DateTile extends StatelessWidget {
  const _DateTile({
    required this.icon,
    required this.label,
    required this.value,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final String value;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Material(
      color: Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(color: cs.outline.withValues(alpha: 0.5)),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 12),
          child: Row(
            children: [
              Icon(icon, size: 20),
              const SizedBox(width: 10),
              Expanded(
                child: Text(label, style: theme.textTheme.bodyMedium),
              ),
              const SizedBox(width: 8),
              Text(
                value,
                maxLines: 1,
                style: theme.textTheme.bodyMedium?.copyWith(
                  fontWeight: FontWeight.w600,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _AccountingModeOption extends StatelessWidget {
  const _AccountingModeOption({
    required this.selected,
    required this.label,
    required this.onTap,
  });

  final bool selected;
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    return Material(
      color: selected
          ? cs.primaryContainer.withValues(alpha: 0.55)
          : Colors.transparent,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(10),
        side: BorderSide(
          color: selected ? cs.primary : cs.outline.withValues(alpha: 0.5),
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
          child: Row(
            children: [
              Icon(
                selected ? Icons.radio_button_checked : Icons.radio_button_off,
                size: 20,
                color: selected ? cs.primary : cs.onSurfaceVariant,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  label,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: selected ? FontWeight.w600 : null,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PreviewRow extends StatelessWidget {
  const _PreviewRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        const SizedBox(width: 8),
        Text(
          value,
          style: theme.textTheme.bodyMedium?.copyWith(
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }
}

class _PreviewCard extends StatelessWidget {
  const _PreviewCard({
    required this.symbol,
    required this.principal,
    required this.totalFee,
    required this.periodAmount,
    required this.firstPeriodAmount,
    required this.showFirstPeriod,
    required this.apr,
    required this.interestFree,
    required this.payoffText,
  });

  final String symbol;
  final double principal;
  final double totalFee;
  final double periodAmount;
  final double firstPeriodAmount;
  final bool showFirstPeriod;
  final double apr;
  final bool interestFree;
  final String? payoffText;

  String _money(double value) => '$symbol${value.toStringAsFixed(2)}';

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final badgeText = interestFree
        ? 'installments.interest_free_badge'.tr()
        : 'installments.estimated_apr'.tr(args: [apr.toStringAsFixed(2)]);
    final payoff = payoffText;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: cs.surfaceContainerHighest.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: cs.outline.withValues(alpha: 0.2)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.calendar_month_outlined, size: 18, color: cs.primary),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'installments.preview_title'.tr(),
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          _PreviewRow(
            label: 'installments.principal_amount'.tr(),
            value: _money(principal),
          ),
          const SizedBox(height: 6),
          _PreviewRow(
            label: 'installments.total_fee_label'.tr(),
            value: _money(totalFee),
          ),
          const SizedBox(height: 6),
          _PreviewRow(
            label: 'installments.per_period_amount'.tr(),
            value: _money(periodAmount),
          ),
          if (showFirstPeriod) ...[
            const SizedBox(height: 6),
            Text(
              'installments.first_period_amount'.tr(
                args: [_money(firstPeriodAmount)],
              ),
              style: theme.textTheme.bodySmall?.copyWith(
                color: cs.onSurfaceVariant,
              ),
            ),
          ],
          if (payoff != null) ...[
            const SizedBox(height: 6),
            Text(
              'installments.estimated_end_month'.tr(args: [payoff]),
              style: theme.textTheme.bodySmall?.copyWith(
                color: cs.onSurfaceVariant,
              ),
            ),
          ],
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
            decoration: BoxDecoration(
              color: interestFree
                  ? cs.tertiaryContainer.withValues(alpha: 0.7)
                  : cs.primaryContainer.withValues(alpha: 0.6),
              borderRadius: BorderRadius.circular(999),
            ),
            child: Text(
              badgeText,
              style: theme.textTheme.labelMedium?.copyWith(
                fontWeight: FontWeight.w600,
                color: interestFree
                    ? cs.onTertiaryContainer
                    : cs.onPrimaryContainer,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
