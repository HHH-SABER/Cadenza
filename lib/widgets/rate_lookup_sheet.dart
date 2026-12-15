import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/currency.dart';
import '../models/money.dart';
import '../providers/exchange_rate_provider.dart';
import '../providers/settings_controller.dart';
import '../utils/currency_labels.dart';
import 'exchange_rate_dialog.dart';

/// Live rate lookup between any two currencies, without touching the rates
/// stored in settings.
Future<void> showRateLookupSheet(BuildContext context) =>
    showModalBottomSheet<void>(
      useRootNavigator: true,
      context: context,
      isScrollControlled: true,
      builder: (_) => const RateLookupSheet(),
    );

class RateLookupSheet extends ConsumerStatefulWidget {
  const RateLookupSheet({super.key});

  @override
  ConsumerState<RateLookupSheet> createState() => _RateLookupSheetState();
}

class _RateLookupSheetState extends ConsumerState<RateLookupSheet> {
  final _amount = TextEditingController(text: '1');
  late Currency _from;
  late Currency _to;
  bool _loading = false;
  bool _failed = false;
  bool _noQuote = false;
  double? _rate;
  String? _source;
  DateTime? _fetchedAt;

  /// Bumped on every lookup, so an answer that arrives after a newer request
  /// was sent can be dropped instead of overwriting the newer result.
  int _lookupSeq = 0;

  @override
  void initState() {
    super.initState();
    final settings = ref.read(settingsControllerProvider).value;
    _from = settings?.currency ?? Currency.usd;
    final display = settings?.effectiveDisplayCurrency;
    _to = display != null && display != _from
        ? display
        : (_from == Currency.usd ? Currency.cny : Currency.usd);
    WidgetsBinding.instance.addPostFrameCallback((_) => _lookup());
  }

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  Future<void> _lookup() async {
    final seq = ++_lookupSeq;
    if (_from == _to) {
      setState(() {
        _loading = false;
        _failed = false;
        _noQuote = false;
        _rate = 1;
        _source = null;
        _fetchedAt = null;
      });
      return;
    }
    setState(() {
      _loading = true;
      _failed = false;
      _noQuote = false;
    });
    try {
      final result = await ref
          .read(exchangeRateServiceProvider)
          .fetchLatestRates(_from);
      final rate = result.rateTo(_to);
      if (!mounted || seq != _lookupSeq) return;
      setState(() {
        _loading = false;
        _rate = rate;
        _noQuote = rate == null;
        _source = result.source;
        _fetchedAt = result.fetchedAt;
      });
    } catch (_) {
      if (!mounted || seq != _lookupSeq) return;
      setState(() {
        _loading = false;
        _failed = true;
        _rate = null;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final rate = _rate;
    final amount = double.tryParse(_amount.text.trim().replaceAll(',', '.'));
    final converted = rate != null && amount != null && amount.isFinite
        ? amount * rate
        : null;

    return SafeArea(
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          20,
          20,
          20,
          20 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              'rates.lookup_title'.tr(),
              style: theme.textTheme.titleMedium?.copyWith(
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 4),
            Text(
              'rates.lookup_desc'.tr(),
              style: theme.textTheme.bodySmall?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 16),
            _LookupField(
              label: 'rates.lookup_from'.tr(),
              child: _CurrencyPicker(
                value: _from,
                onChanged: (c) {
                  setState(() => _from = c);
                  _lookup();
                },
              ),
            ),
            const SizedBox(height: 12),
            _LookupField(
              label: 'rates.lookup_to'.tr(),
              child: _CurrencyPicker(
                value: _to,
                onChanged: (c) {
                  setState(() => _to = c);
                  _lookup();
                },
              ),
            ),
            const SizedBox(height: 12),
            _LookupField(
              label: 'rates.lookup_amount'.tr(),
              child: TextField(
                controller: _amount,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(
                  isDense: true,
                  prefixText: '${_from.displaySymbol} ',
                ),
                onChanged: (_) => setState(() {}),
                onSubmitted: (_) => _lookup(),
              ),
            ),
            const SizedBox(height: 16),
            FilledButton.icon(
              onPressed: _loading ? null : _lookup,
              icon: _loading
                  ? const SizedBox(
                      width: 14,
                      height: 14,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.search_rounded, size: 18),
              label: Text(
                _loading
                    ? 'rates.fetching'.tr()
                    : 'rates.lookup_action'.tr(),
              ),
            ),
            const SizedBox(height: 16),
            if (_failed)
              Text(
                'rates.fetch_failed'.tr(),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.error,
                ),
              )
            else if (_noQuote)
              Text(
                'rates.live_missing_preview'.tr(args: [_from.code, _to.code]),
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.error,
                ),
              )
            else if (rate != null)
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    '1 ${_from.code} = ${formatRate(rate)} ${_to.code}',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  if (converted != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      '${_amount.text.trim()} ${_from.code} = '
                      '${converted.toStringAsFixed(2)} ${_to.code}',
                      style: theme.textTheme.bodyMedium,
                    ),
                  ],
                  if (_source != null && _fetchedAt != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      'rates.updated_with_source'.tr(
                        args: [
                          DateFormat.yMd().add_Hm().format(_fetchedAt!.toLocal()),
                          _source!,
                        ],
                      ),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ],
              ),
          ],
        ),
      ),
    );
  }
}

class _LookupField extends StatelessWidget {
  const _LookupField({required this.label, required this.child});

  final String label;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        ConstrainedBox(
          constraints: const BoxConstraints(minWidth: 72),
          child: Text(label),
        ),
        const SizedBox(width: 8),
        Expanded(child: child),
      ],
    );
  }
}

class _CurrencyPicker extends StatelessWidget {
  const _CurrencyPicker({required this.value, required this.onChanged});

  final Currency value;
  final ValueChanged<Currency> onChanged;

  @override
  Widget build(BuildContext context) {
    return DropdownButtonHideUnderline(
      child: DropdownButton<Currency>(
        value: value,
        isExpanded: true,
        isDense: true,
        menuMaxHeight: 340,
        borderRadius: BorderRadius.circular(12),
        dropdownColor: Theme.of(context).colorScheme.surfaceContainerHigh,
        items: [
          for (final c in Currency.values)
            DropdownMenuItem(
              value: c,
              child: Text(
                currencyTitle(c, context.locale),
                maxLines: 1,
                softWrap: false,
                overflow: TextOverflow.ellipsis,
              ),
            ),
        ],
        onChanged: (c) {
          if (c != null) onChanged(c);
        },
      ),
    );
  }
}
