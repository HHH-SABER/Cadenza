import 'package:easy_localization/easy_localization.dart';
import 'package:file_selector/file_selector.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:path/path.dart' as p;

import '../models/installment_plan.dart';
import '../providers/installments_controller.dart';
import '../providers/settings_controller.dart';
import '../services/ocr_service.dart';
import '../utils/screenshot_bill_parser.dart';
import 'cadenza_date_picker.dart';

/// Opens the "import from screenshot" flow: pick one or more bill
/// screenshots, read them with the platform OCR engine and review the
/// recognized periods before they become an installment plan.
Future<void> showScreenshotImportSheet(BuildContext context) {
  return showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    useSafeArea: true,
    isDismissible: false,
    enableDrag: false,
    builder: (_) => const ScreenshotImportSheet(),
  );
}

/// Lets tests hand in the screenshots instead of opening a file dialog.
typedef ScreenshotFilePicker = Future<List<XFile>> Function();

class _PeriodRow {
  _PeriodRow({required this.dueDate, required double amount})
    : amount = amount,
      controller = TextEditingController(text: _formatAmount(amount));

  static String _formatAmount(double value) {
    final text = value.toStringAsFixed(2);
    return text.endsWith('.00') ? text.substring(0, text.length - 3) : text;
  }

  DateTime dueDate;
  double? amount;
  final TextEditingController controller;

  void dispose() => controller.dispose();
}

class ScreenshotImportSheet extends ConsumerStatefulWidget {
  const ScreenshotImportSheet({
    super.key,
    this.ocr = const PlatformOcrService(),
    this.pickFiles,
  });

  final OcrService ocr;
  final ScreenshotFilePicker? pickFiles;

  @override
  ConsumerState<ScreenshotImportSheet> createState() =>
      _ScreenshotImportSheetState();
}

class _ScreenshotImportSheetState extends ConsumerState<ScreenshotImportSheet> {
  final _providerNameController = TextEditingController();
  final _titleController = TextEditingController();
  final _rows = <_PeriodRow>[];

  bool _busy = false;
  String? _error;
  double? _detectedTotal;
  List<String> _unparsed = const <String>[];
  InstallmentProviderType _providerType = InstallmentProviderType.custom;
  bool _recognized = false;

  @override
  void dispose() {
    _providerNameController.dispose();
    _titleController.dispose();
    for (final row in _rows) {
      row.dispose();
    }
    super.dispose();
  }

  String _defaultTitle() {
    final provider = _providerNameController.text.trim();
    if (provider.isEmpty) return 'installments.bill_title'.tr();
    return 'screenshot_import.default_title'.tr(args: [provider]);
  }

  Future<void> _pickAndRecognize() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final files = await (widget.pickFiles?.call() ??
          openFiles(
            acceptedTypeGroups: [
              const XTypeGroup(
                label: 'images',
                extensions: <String>['jpg', 'jpeg', 'png', 'webp'],
              ),
            ],
          ));
      if (!mounted) return;
      if (files.isEmpty) return;

      final drafts = <ScreenshotBillDraft>[];
      for (final file in files) {
        final lines = await widget.ocr.recognizeLines(file.path);
        if (!mounted) return;
        drafts.add(
          parseScreenshotBill(lines, fileName: p.basename(file.path)),
        );
      }
      final merged = mergeScreenshotBillDrafts(drafts);
      if (!mounted) return;
      if (merged.periods.isEmpty) {
        setState(() => _error = 'screenshot_import.empty'.tr());
        return;
      }
      setState(() => _applyDraft(merged));
    } catch (e) {
      if (!mounted) return;
      setState(
        () => _error = 'screenshot_import.recognize_failed'.tr(args: ['$e']),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _applyDraft(ScreenshotBillDraft draft) {
    for (final row in _rows) {
      row.dispose();
    }
    _rows
      ..clear()
      ..addAll([
        for (final period in draft.periods)
          _PeriodRow(dueDate: period.dueDate, amount: period.amount),
      ]);
    _providerType = draft.providerType;
    _providerNameController.text = draft.providerName;
    _titleController.text = _defaultTitle();
    _detectedTotal = draft.detectedTotal;
    _unparsed = draft.unparsedLines;
    _recognized = true;
  }

  double get _total =>
      _rows.fold<double>(0, (sum, row) => sum + (row.amount ?? 0));

  bool get _hasInvalidAmount =>
      _rows.any((row) => row.amount == null || !row.amount!.isFinite || row.amount! <= 0);

  void _addRow() {
    final last = _rows.isEmpty ? DateTime.now() : _rows.last.dueDate;
    final nextMonth = DateTime(last.year, last.month + 1);
    final maxDay = DateTime(nextMonth.year, nextMonth.month + 1, 0).day;
    final nextDue = DateTime(
      nextMonth.year,
      nextMonth.month,
      last.day.clamp(1, maxDay),
    );
    setState(() {
      _rows.add(
        _PeriodRow(
          dueDate: nextDue,
          amount: _rows.isEmpty ? 0 : (_rows.last.amount ?? 0),
        ),
      );
    });
  }

  void _removeRow(int index) {
    setState(() {
      _rows[index].dispose();
      _rows.removeAt(index);
    });
  }

  Future<void> _pickDate(int index) async {
    final picked = await showCadenzaDatePicker(
      context: context,
      initialDate: _rows[index].dueDate,
      helpText: 'screenshot_import.due_date'.tr(),
    );
    if (picked == null || !mounted) return;
    setState(() => _rows[index].dueDate = picked);
  }

  Future<void> _create() async {
    if (_rows.isEmpty || _hasInvalidAmount) {
      setState(() => _error = 'screenshot_import.empty'.tr());
      return;
    }
    final periods = [
      for (final row in _rows) (dueDate: row.dueDate, amount: row.amount!),
    ]..sort((a, b) => a.dueDate.compareTo(b.dueDate));

    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final currency = ref.read(settingsControllerProvider).value?.currency;
      final title = _titleController.text.trim();
      final plan = InstallmentPlan(
        id: InstallmentPlan.newId(),
        providerType: _providerType,
        providerName: _providerNameController.text.trim(),
        title: title.isEmpty ? _defaultTitle() : title,
        category: 'other',
        currency: currency?.name,
        totalPrincipal: _total,
        downPayment: 0,
        totalFee: 0,
        totalPeriods: periods.length,
        purchaseDate: DateTime.now(),
        firstDueDate: periods.first.dueDate,
        repaymentDay: periods.first.dueDate.day,
        reminderLeadDays: const <int>[0, 1, 3],
        createdAt: DateTime.now(),
      );
      await ref
          .read(installmentsControllerProvider.notifier)
          .createPlan(
            plan: plan,
            customPeriodAmounts: [for (final item in periods) item.amount],
            customDueDates: [for (final item in periods) item.dueDate],
          );
      if (mounted) Navigator.of(context).pop();
    } catch (e) {
      if (mounted) {
        setState(() => _error = 'screenshot_import.create_failed'.tr(args: ['$e']));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final maxHeight = MediaQuery.sizeOf(context).height * 0.92;

    return PopScope(
      canPop: !_busy,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: maxHeight),
        child: Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.viewInsetsOf(context).bottom,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        'screenshot_import.title'.tr(),
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                      ),
                    ),
                    IconButton(
                      tooltip:
                          MaterialLocalizations.of(context).closeButtonTooltip,
                      onPressed: _busy ? null : () => Navigator.of(context).pop(),
                      icon: const Icon(Icons.close),
                    ),
                  ],
                ),
              ),
              Flexible(
                child: _recognized ? _buildReview(context) : _buildIdle(context),
              ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                  child: Text(
                    _error!,
                    style: theme.textTheme.bodySmall?.copyWith(color: cs.error),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 16),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    TextButton(
                      onPressed: _busy ? null : () => Navigator.of(context).pop(),
                      child: Text('dialogs.cancel'.tr()),
                    ),
                    const SizedBox(width: 8),
                    if (_recognized)
                      FilledButton.icon(
                        onPressed: _busy ? null : _create,
                        icon: _busy
                            ? const SizedBox(
                                width: 16,
                                height: 16,
                                child: CircularProgressIndicator(strokeWidth: 2),
                              )
                            : const Icon(Icons.check),
                        label: Text('screenshot_import.create'.tr()),
                      ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildIdle(BuildContext context) {
    final theme = Theme.of(context);
    if (!widget.ocr.isSupported) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
        child: Text(
          'screenshot_import.unsupported'.tr(),
          style: theme.textTheme.bodyMedium,
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'screenshot_import.hint'.tr(),
            style: theme.textTheme.bodyMedium?.copyWith(
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 16),
          FilledButton.tonalIcon(
            onPressed: _busy ? null : _pickAndRecognize,
            icon: _busy
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.image_outlined),
            label: Text(
              _busy
                  ? 'screenshot_import.recognizing'.tr()
                  : 'screenshot_import.pick'.tr(),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildReview(BuildContext context) {
    final theme = Theme.of(context);
    final cs = theme.colorScheme;
    final symbol =
        ref
            .watch(settingsControllerProvider.select((s) => s.value?.currency))
            ?.displaySymbol ??
        '';
    final dateFormat = DateFormat.yMMMd(context.locale.toString());
    final detected = _detectedTotal;
    final matches = detected == null || (detected - _total).abs() < 0.01;

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          DropdownButtonFormField<InstallmentProviderType>(
            initialValue: _providerType,
            isExpanded: true,
            decoration: InputDecoration(
              labelText: 'screenshot_import.provider'.tr(),
              border: const OutlineInputBorder(),
            ),
            items: [
              for (final type in InstallmentProviderType.values)
                DropdownMenuItem(
                  value: type,
                  child: Text('installments.${type.key}'.tr()),
                ),
            ],
            onChanged: (value) {
              if (value == null) return;
              setState(() {
                _providerType = value;
                if (_providerNameController.text.trim().isEmpty) {
                  _providerNameController.text = 'installments.${value.key}'
                      .tr();
                  _titleController.text = _defaultTitle();
                }
              });
            },
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _providerNameController,
            decoration: InputDecoration(
              labelText: 'screenshot_import.provider_name'.tr(),
              border: const OutlineInputBorder(),
            ),
            onChanged: (_) => setState(() {}),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _titleController,
            decoration: InputDecoration(
              labelText: 'screenshot_import.plan_title'.tr(),
              border: const OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: cs.surfaceContainer,
              borderRadius: BorderRadius.circular(12),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${'screenshot_import.total'.tr()}: '
                  '$symbol${_total.toStringAsFixed(2)}',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
                if (detected != null) ...[
                  const SizedBox(height: 4),
                  Text(
                    '${'screenshot_import.detected_total'.tr()}: '
                    '$symbol${detected.toStringAsFixed(2)}',
                    style: theme.textTheme.bodySmall,
                  ),
                  const SizedBox(height: 4),
                  Text(
                    (matches
                            ? 'screenshot_import.total_match'
                            : 'screenshot_import.total_mismatch')
                        .tr(),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: matches ? cs.primary : cs.error,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (_unparsed.isNotEmpty) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: cs.errorContainer.withValues(alpha: 0.35),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'screenshot_import.unparsed'.tr(
                      args: ['${_unparsed.length}'],
                    ),
                    style: theme.textTheme.bodySmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 4),
                  for (final line in _unparsed.take(4))
                    Text(
                      line,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: cs.onSurfaceVariant,
                      ),
                    ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 12),
          for (var index = 0; index < _rows.length; index++)
            Padding(
              key: ValueKey(_rows[index]),
              padding: const EdgeInsets.only(bottom: 8),
              child: Row(
                children: [
                  OutlinedButton(
                    onPressed: _busy ? null : () => _pickDate(index),
                    child: Text(dateFormat.format(_rows[index].dueDate)),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _rows[index].controller,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      inputFormatters: [
                        FilteringTextInputFormatter.allow(
                          RegExp('[0-9.,]'),
                        ),
                      ],
                      decoration: InputDecoration(
                        prefixText: symbol,
                        border: const OutlineInputBorder(),
                        isDense: true,
                        errorText:
                            _rows[index].amount == null ||
                                _rows[index].amount! <= 0
                            ? ''
                            : null,
                        errorStyle: const TextStyle(height: 0, fontSize: 0),
                      ),
                      onChanged: (value) {
                        final cleaned = value.trim().replaceAll(',', '');
                        final parsed = cleaned.isEmpty
                            ? null
                            : double.tryParse(cleaned);
                        final valid = parsed != null &&
                                parsed.isFinite &&
                                parsed > 0
                            ? parsed
                            : null;
                        setState(() => _rows[index].amount = valid);
                      },
                    ),
                  ),
                  IconButton(
                    tooltip: 'screenshot_import.delete'.tr(),
                    onPressed: _busy ? null : () => _removeRow(index),
                    icon: const Icon(Icons.delete_outline),
                  ),
                ],
              ),
            ),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton.icon(
              onPressed: _busy ? null : _addRow,
              icon: const Icon(Icons.add),
              label: Text('screenshot_import.add_period'.tr()),
            ),
          ),
        ],
      ),
    );
  }
}
