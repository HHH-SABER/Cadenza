import 'dart:math' as math;

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';

/// Shows the Cadenza date picker dialog.
///
/// Returns the selected date, or `null` when the dialog is dismissed.
Future<DateTime?> showCadenzaDatePicker({
  required BuildContext context,
  required DateTime initialDate,
  DateTime? firstDate,
  DateTime? lastDate,
  String? helpText,
}) {
  final normalizedInitial = _dateOnly(initialDate);
  final normalizedFirst = _dateOnly(firstDate ?? DateTime(2000));
  final normalizedLast = _dateOnly(lastDate ?? DateTime(2100, 12, 31));

  return showDialog<DateTime>(
    context: context,
    builder: (_) => CadenzaDatePickerDialog(
      initialDate: normalizedInitial,
      firstDate: normalizedFirst,
      lastDate: normalizedLast,
      helpText: helpText,
    ),
  );
}

enum _PickerView { day, month, year }

/// A Cadenza styled date picker.
///
/// Keeps the header, the independent year and month pills and the
/// year to month to day navigation used across Cadenza surfaces.
class CadenzaDatePickerDialog extends StatefulWidget {
  /// Creates a Cadenza date picker dialog.
  const CadenzaDatePickerDialog({
    required this.initialDate,
    this.firstDate,
    this.lastDate,
    this.helpText,
    super.key,
  });

  /// The date highlighted when the dialog opens.
  final DateTime initialDate;

  /// The earliest selectable date. Defaults to `2000-01-01`.
  final DateTime? firstDate;

  /// The latest selectable date. Defaults to `2100-12-31`.
  final DateTime? lastDate;

  /// Optional text shown above the selected date.
  final String? helpText;

  @override
  State<CadenzaDatePickerDialog> createState() =>
      _CadenzaDatePickerDialogState();
}

class _CadenzaDatePickerDialogState extends State<CadenzaDatePickerDialog> {
  static const double _bodyHeight = 276;
  static const double _dayCellExtent = 38;
  static const double _yearCellExtent = 44;
  static const double _yearRowSpacing = 8;
  static const int _dayCellCount = 42;
  static const int _monthColumns = 3;
  static const int _yearColumns = 3;

  final ScrollController _yearScrollController = ScrollController();

  late final DateTime _today;
  late final DateTime _effectiveFirstDate;
  late final DateTime _effectiveLastDate;
  late DateTime _selectedDate;
  late DateTime _displayedMonth;

  _PickerView _view = _PickerView.day;

  @override
  void initState() {
    super.initState();
    _today = _dateOnly(DateTime.now());
    final first = widget.firstDate ?? DateTime(2000);
    final last = widget.lastDate ?? DateTime(2100, 12, 31);
    final initial = _dateOnly(widget.initialDate);
    var effectiveFirst = _dateOnly(first);
    var effectiveLast = _dateOnly(last);
    if (initial.isBefore(effectiveFirst)) {
      effectiveFirst = DateTime(initial.year);
    }
    if (initial.isAfter(effectiveLast)) {
      effectiveLast = DateTime(initial.year, 12, 31);
    }
    if (effectiveFirst.isAfter(effectiveLast)) {
      effectiveLast = effectiveFirst;
    }
    _effectiveFirstDate = effectiveFirst;
    _effectiveLastDate = effectiveLast;
    _selectedDate = _clampDate(initial, effectiveFirst, effectiveLast);
    _displayedMonth = _monthStart(_selectedDate);
  }

  @override
  void dispose() {
    _yearScrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Dialog(
      clipBehavior: Clip.antiAlias,
      insetPadding: const EdgeInsets.symmetric(horizontal: 16, vertical: 24),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 360),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 18, 20, 10),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: <Widget>[
              _buildHeader(context),
              const SizedBox(height: 14),
              _buildNavigationBar(context),
              const SizedBox(height: 10),
              SizedBox(height: _bodyHeight, child: _buildBody(context)),
              const SizedBox(height: 4),
              _buildFooter(context),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildHeader(BuildContext context) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: <Widget>[
        Text(
          widget.helpText ?? 'common.select_date'.tr(),
          style: theme.textTheme.bodySmall?.copyWith(
            color: colorScheme.onSurfaceVariant,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          _formatSelectedDate(context),
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.headlineSmall?.copyWith(
            color: colorScheme.onSurface,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    );
  }

  Widget _buildNavigationBar(BuildContext context) {
    final isZh = context.locale.languageCode == 'zh';
    final yearLabel = isZh
        ? '${_displayedMonth.year}年'
        : '${_displayedMonth.year}';
    final monthLabel = isZh
        ? '${_displayedMonth.month}月'
        : _formatShortMonth(context, _displayedMonth);
    final localizations = MaterialLocalizations.of(context);

    final yearPill = _buildPill(
      context,
      key: const ValueKey<String>('cadenza_date_picker_year_pill'),
      label: yearLabel,
      active: _view == _PickerView.year,
      icon: _view == _PickerView.year
          ? Icons.arrow_drop_up
          : Icons.arrow_drop_down,
      onTap: _onYearPillTap,
    );
    final monthPill = _buildPill(
      context,
      key: const ValueKey<String>('cadenza_date_picker_month_pill'),
      label: monthLabel,
      active: _view == _PickerView.month,
      icon: _view == _PickerView.month
          ? Icons.arrow_drop_up
          : Icons.arrow_drop_down,
      onTap: _onMonthPillTap,
    );

    return ConstrainedBox(
      constraints: const BoxConstraints(minHeight: 48),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: <Widget>[
          Flexible(
            child: Wrap(
              spacing: 6,
              runSpacing: 4,
              crossAxisAlignment: WrapCrossAlignment.center,
              children: <Widget>[yearPill, monthPill],
            ),
          ),
          if (_view == _PickerView.day)
            Row(
              mainAxisSize: MainAxisSize.min,
              children: <Widget>[
                IconButton(
                  onPressed: _canNavigateMonth(-1)
                      ? () => _changeMonth(-1)
                      : null,
                  tooltip: localizations.previousMonthTooltip,
                  icon: const Icon(Icons.chevron_left),
                  padding: const EdgeInsets.all(4),
                  constraints: const BoxConstraints(
                    minWidth: 36,
                    minHeight: 36,
                  ),
                  visualDensity: VisualDensity.compact,
                ),
                IconButton(
                  onPressed: _canNavigateMonth(1)
                      ? () => _changeMonth(1)
                      : null,
                  tooltip: localizations.nextMonthTooltip,
                  icon: const Icon(Icons.chevron_right),
                  padding: const EdgeInsets.all(4),
                  constraints: const BoxConstraints(
                    minWidth: 36,
                    minHeight: 36,
                  ),
                  visualDensity: VisualDensity.compact,
                ),
              ],
            ),
        ],
      ),
    );
  }

  Widget _buildPill(
    BuildContext context, {
    required Key key,
    required String label,
    required bool active,
    required IconData icon,
    required VoidCallback onTap,
  }) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final background = active
        ? colorScheme.primaryContainer
        : colorScheme.surfaceContainerHighest.withValues(alpha: 0.55);
    final foreground = active
        ? colorScheme.onPrimaryContainer
        : colorScheme.onSurfaceVariant;
    final radius = BorderRadius.circular(12);

    return Material(
      color: background,
      borderRadius: radius,
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        key: key,
        onTap: onTap,
        borderRadius: radius,
        child: Padding(
          padding: const EdgeInsets.only(left: 10, right: 4, top: 6, bottom: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              Text(
                label,
                style: theme.textTheme.labelLarge?.copyWith(
                  color: foreground,
                  fontWeight: FontWeight.w600,
                ),
              ),
              Icon(icon, size: 20, color: foreground),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildBody(BuildContext context) {
    return switch (_view) {
      _PickerView.day => _buildDayView(context),
      _PickerView.month => _buildMonthView(context),
      _PickerView.year => _buildYearView(context),
    };
  }

  Widget _buildDayView(BuildContext context) {
    final localizations = MaterialLocalizations.of(context);
    final leadingEmptyDays = _leadingEmptyDays(localizations);
    final daysInMonth = _daysInMonth(_displayedMonth);

    return Column(
      children: <Widget>[
        _buildWeekdayHeader(context, localizations),
        const SizedBox(height: 4),
        Expanded(
          child: GridView.builder(
            padding: EdgeInsets.zero,
            physics: const NeverScrollableScrollPhysics(),
            gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
              crossAxisCount: 7,
              mainAxisExtent: _dayCellExtent,
            ),
            itemCount: _dayCellCount,
            itemBuilder: (context, index) {
              return _buildDayCell(
                context,
                index,
                leadingEmptyDays,
                daysInMonth,
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _buildWeekdayHeader(
    BuildContext context,
    MaterialLocalizations localizations,
  ) {
    final theme = Theme.of(context);
    final weekdays = localizations.narrowWeekdays;
    final firstDayIndex = localizations.firstDayOfWeekIndex;

    return Row(
      children: List<Widget>.generate(weekdays.length, (index) {
        final label = weekdays[(firstDayIndex + index) % weekdays.length];
        return Expanded(
          child: Center(
            child: Text(
              label,
              style: theme.textTheme.labelSmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
        );
      }),
    );
  }

  Widget _buildDayCell(
    BuildContext context,
    int index,
    int leadingEmptyDays,
    int daysInMonth,
  ) {
    final dayNumber = index - leadingEmptyDays + 1;
    if (dayNumber < 1 || dayNumber > daysInMonth) {
      return const SizedBox.shrink();
    }

    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final date = DateTime(
      _displayedMonth.year,
      _displayedMonth.month,
      dayNumber,
    );
    final isSelected = _isSameDay(date, _selectedDate);
    final isToday = _isSameDay(date, _today);
    final isEnabled = !date.isBefore(_effectiveFirstDate) &&
        !date.isAfter(_effectiveLastDate);

    Color? background;
    var textColor = colorScheme.onSurface;
    BoxBorder? border;
    if (isSelected) {
      background = colorScheme.primary;
      textColor = colorScheme.onPrimary;
    } else if (isToday) {
      border = Border.all(color: colorScheme.primary);
      textColor = colorScheme.primary;
    }
    if (!isEnabled) {
      background = null;
      border = null;
      textColor = colorScheme.onSurface.withValues(alpha: 0.38);
    }

    return Center(
      child: SizedBox(
        width: 34,
        height: 34,
        child: Material(
          color: background ?? Colors.transparent,
          shape: const CircleBorder(),
          clipBehavior: Clip.antiAlias,
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: isEnabled ? () => _selectDay(date) : null,
            child: Container(
              alignment: Alignment.center,
              decoration: BoxDecoration(shape: BoxShape.circle, border: border),
              child: Text(
                '$dayNumber',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: textColor,
                  fontWeight: isSelected || isToday
                      ? FontWeight.w600
                      : FontWeight.w500,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildMonthView(BuildContext context) {
    return GridView.builder(
      padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 6),
      physics: const NeverScrollableScrollPhysics(),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: _monthColumns,
        mainAxisExtent: 52,
        mainAxisSpacing: 8,
        crossAxisSpacing: 8,
      ),
      itemCount: 12,
      itemBuilder: (context, index) => _buildMonthCell(context, index + 1),
    );
  }

  Widget _buildMonthCell(BuildContext context, int month) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final monthDate = DateTime(_displayedMonth.year, month);
    final isEnabled = _isMonthEnabled(monthDate);
    final isSelected = _selectedDate.year == _displayedMonth.year &&
        _selectedDate.month == month;

    Color background;
    Color textColor;
    if (isSelected) {
      background = colorScheme.primary;
      textColor = colorScheme.onPrimary;
    } else if (isEnabled) {
      background = colorScheme.surfaceContainerHighest.withValues(alpha: 0.35);
      textColor = colorScheme.onSurface;
    } else {
      background = Colors.transparent;
      textColor = colorScheme.onSurface.withValues(alpha: 0.38);
    }

    return Material(
      color: background,
      borderRadius: BorderRadius.circular(12),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: isEnabled ? () => _selectMonth(month) : null,
        child: Center(
          child: Text(
            _formatMonthLabel(context, monthDate),
            style: theme.textTheme.bodyMedium?.copyWith(
              color: textColor,
              fontWeight: isSelected ? FontWeight.w600 : FontWeight.w500,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildYearView(BuildContext context) {
    final firstYear = _effectiveFirstDate.year;
    final lastYear = _effectiveLastDate.year;

    return GridView.builder(
      controller: _yearScrollController,
      padding: const EdgeInsets.symmetric(horizontal: 2, vertical: 6),
      gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
        crossAxisCount: _yearColumns,
        mainAxisExtent: _yearCellExtent,
        mainAxisSpacing: _yearRowSpacing,
        crossAxisSpacing: 8,
      ),
      itemCount: lastYear - firstYear + 1,
      itemBuilder: (context, index) => _buildYearCell(context, firstYear + index),
    );
  }

  Widget _buildYearCell(BuildContext context, int year) {
    final theme = Theme.of(context);
    final colorScheme = theme.colorScheme;
    final isSelected = _selectedDate.year == year;

    return Material(
      color: isSelected ? colorScheme.primary : Colors.transparent,
      borderRadius: BorderRadius.circular(12),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => _selectYear(year),
        child: Center(
          child: Text(
            '$year',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: isSelected ? colorScheme.onPrimary : colorScheme.onSurface,
              fontWeight: isSelected ? FontWeight.w600 : FontWeight.w400,
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildFooter(BuildContext context) {
    final isTodaySelectable = !_today.isBefore(_effectiveFirstDate) &&
        !_today.isAfter(_effectiveLastDate);

    final todayButton = TextButton(
      onPressed: isTodaySelectable ? _selectToday : null,
      child: Text('common.today'.tr()),
    );
    final cancelButton = TextButton(
      onPressed: _cancel,
      child: Text('dialogs.cancel'.tr()),
    );
    final confirmButton = FilledButton(
      onPressed: _confirm,
      child: Text('common.confirm'.tr()),
    );

    return SizedBox(
      width: double.infinity,
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 8,
        runSpacing: 4,
        children: <Widget>[
          todayButton,
          Row(
            mainAxisSize: MainAxisSize.min,
            children: <Widget>[
              cancelButton,
              const SizedBox(width: 8),
              confirmButton,
            ],
          ),
        ],
      ),
    );
  }

  void _cancel() {
    Navigator.of(context).pop();
  }

  void _confirm() {
    Navigator.of(context).pop(_selectedDate);
  }

  void _selectDay(DateTime date) {
    setState(() {
      _selectedDate = date;
      _displayedMonth = _monthStart(date);
    });
  }

  void _selectToday() {
    if (_today.isBefore(_effectiveFirstDate) ||
        _today.isAfter(_effectiveLastDate)) {
      return;
    }
    setState(() {
      _selectedDate = _today;
      _displayedMonth = _monthStart(_today);
      _view = _PickerView.day;
    });
  }

  void _selectMonth(int month) {
    final target = DateTime(_displayedMonth.year, month);
    final daysInTarget = _daysInMonth(target);
    final day = math.min(_selectedDate.day, daysInTarget);
    var nextSelected = DateTime(target.year, target.month, day);
    if (nextSelected.isBefore(_effectiveFirstDate)) {
      nextSelected = _effectiveFirstDate;
    } else if (nextSelected.isAfter(_effectiveLastDate)) {
      nextSelected = _effectiveLastDate;
    }
    setState(() {
      _selectedDate = nextSelected;
      _displayedMonth = _monthStart(nextSelected);
      _view = _PickerView.day;
    });
  }

  void _selectYear(int year) {
    final firstMonth = _monthStart(_effectiveFirstDate);
    final lastMonth = _monthStart(_effectiveLastDate);
    var targetMonth = DateTime(year, _displayedMonth.month);
    if (targetMonth.isBefore(firstMonth)) {
      targetMonth = firstMonth;
    } else if (targetMonth.isAfter(lastMonth)) {
      targetMonth = lastMonth;
    }
    final daysInTarget = _daysInMonth(targetMonth);
    final day = math.min(_selectedDate.day, daysInTarget);
    var nextSelected = DateTime(targetMonth.year, targetMonth.month, day);
    if (nextSelected.isBefore(_effectiveFirstDate)) {
      nextSelected = _effectiveFirstDate;
    } else if (nextSelected.isAfter(_effectiveLastDate)) {
      nextSelected = _effectiveLastDate;
    }
    setState(() {
      _selectedDate = nextSelected;
      _displayedMonth = _monthStart(nextSelected);
      _view = _PickerView.month;
    });
  }

  void _changeMonth(int delta) {
    if (!_canNavigateMonth(delta)) {
      return;
    }
    final target = DateTime(_displayedMonth.year, _displayedMonth.month + delta);
    setState(() {
      _displayedMonth = _monthStart(target);
    });
  }

  bool _canNavigateMonth(int delta) {
    final target = DateTime(_displayedMonth.year, _displayedMonth.month + delta);
    final firstMonth = _monthStart(_effectiveFirstDate);
    final lastMonth = _monthStart(_effectiveLastDate);
    return !target.isBefore(firstMonth) && !target.isAfter(lastMonth);
  }

  void _onYearPillTap() {
    if (_view == _PickerView.year) {
      setState(() {
        _view = _PickerView.day;
      });
      return;
    }
    setState(() {
      _view = _PickerView.year;
    });
    _scrollToYear(_displayedMonth.year);
  }

  void _onMonthPillTap() {
    setState(() {
      _view = _view == _PickerView.month
          ? _PickerView.day
          : _PickerView.month;
    });
  }

  void _scrollToYear(int year) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_yearScrollController.hasClients) {
        return;
      }
      final firstYear = _effectiveFirstDate.year;
      final rowIndex = (year - firstYear) ~/ _yearColumns;
      const rowExtent = _yearCellExtent + _yearRowSpacing;
      final maxOffset = _yearScrollController.position.maxScrollExtent;
      final targetOffset = (rowIndex * rowExtent).clamp(0, maxOffset);
      _yearScrollController.jumpTo(targetOffset.toDouble());
    });
  }

  bool _isMonthEnabled(DateTime month) {
    final monthStart = _monthStart(month);
    final monthEnd = DateTime(month.year, month.month + 1, 0);
    return !monthEnd.isBefore(_effectiveFirstDate) &&
        !monthStart.isAfter(_effectiveLastDate);
  }

  int _leadingEmptyDays(MaterialLocalizations localizations) {
    final weekdayIndex =
        _monthStart(_displayedMonth).weekday % DateTime.daysPerWeek;
    return (weekdayIndex - localizations.firstDayOfWeekIndex) %
        DateTime.daysPerWeek;
  }

  int _daysInMonth(DateTime month) {
    return DateTime(month.year, month.month + 1, 0).day;
  }

  String _formatSelectedDate(BuildContext context) {
    final date = _selectedDate;
    if (context.locale.languageCode == 'zh') {
      try {
        return DateFormat('yyyy年M月d日 E', 'zh').format(date);
      } on Exception {
        return '${date.year}年${date.month}月${date.day}日';
      }
    }
    final localeTag = context.locale.toLanguageTag();
    try {
      return DateFormat.yMMMEd(localeTag).format(date);
    } on Exception {
      return DateFormat.yMMMEd('en').format(date);
    }
  }

  String _formatShortMonth(BuildContext context, DateTime date) {
    final localeTag = context.locale.toLanguageTag();
    try {
      return DateFormat.MMM(localeTag).format(date);
    } on Exception {
      return DateFormat.MMM('en').format(date);
    }
  }

  String _formatMonthLabel(BuildContext context, DateTime date) {
    if (context.locale.languageCode == 'zh') {
      return '${date.month}月';
    }
    return _formatShortMonth(context, date);
  }
}

DateTime _dateOnly(DateTime date) {
  return DateTime(date.year, date.month, date.day);
}

DateTime _monthStart(DateTime date) {
  return DateTime(date.year, date.month);
}

DateTime _clampDate(DateTime date, DateTime min, DateTime max) {
  if (date.isBefore(min)) {
    return min;
  }
  if (date.isAfter(max)) {
    return max;
  }
  return date;
}

bool _isSameDay(DateTime a, DateTime b) {
  return a.year == b.year && a.month == b.month && a.day == b.day;
}
