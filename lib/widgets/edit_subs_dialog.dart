import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/material.dart';
import 'package:flutter_colorpicker/flutter_colorpicker.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import '../models/brand.dart';
import '../models/categories.dart';
import '../models/money.dart';
import '../models/settings_view_model.dart';
import '../models/sub_slice.dart';
import '../providers/brands_provider.dart';
import '../providers/exchange_rate_provider.dart';
import '../providers/settings_controller.dart';
import '../providers/subs_controller.dart';
import '../utils/brand_utils.dart';
import '../utils/color_palette.dart';
import 'brand_logo.dart';
import 'cadenza_date_picker.dart';
import 'currency_dropdown.dart';
import 'exchange_rate_dialog.dart';
import 'live_conversion_banner.dart';

class EditSubsDialog extends HookConsumerWidget {
  const EditSubsDialog({required this.slice, super.key});

  final SubSlice slice;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final formKey = useMemoized(GlobalKey<FormState>.new);
    final nameCtrl = useTextEditingController(text: slice.name);
    final amountCtrl = useTextEditingController(text: slice.amount.toString());
    final brandFocusNode = useFocusNode();

    final draftSlice = useState<SubSlice>(slice);
    final theme = Theme.of(context);
    final settings = ref.watch(
      settingsControllerProvider.select((s) => s.asData?.value),
    );
    final isRefreshingRates = ref.watch(
      exchangeRateSyncProvider.select((s) => s.isRefreshing),
    );
    final previewCurrencyState = useState<Currency?>(null);
    final billingCurrency = settings == null
        ? Currency.usd
        : settings.currencyOf(draftSlice.value);
    final previewCurrency =
        previewCurrencyState.value ??
        (settings == null
            ? Currency.cny
            : (billingCurrency == Currency.cny
                  ? settings.effectiveDisplayCurrency
                  : (settings.displayCurrency ??
                        (settings.currency == billingCurrency
                            ? Currency.cny
                            : settings.currency))));

    Future<void> openCustomColorPicker() async {
      var tempColor = Color(draftSlice.value.color);
      final result = await showDialog<Color>(
        context: context,
        builder: (dialogContext) {
          return StatefulBuilder(
            builder: (context, setStateDialog) {
              return AlertDialog.adaptive(
                title: Text('dialogs.custom_color'.tr()),
                content: SingleChildScrollView(
                  child: ColorPicker(
                    pickerColor: tempColor,
                    onColorChanged: (color) => setStateDialog(() {
                      tempColor = color;
                    }),
                    enableAlpha: false,
                    labelTypes: const [],
                    pickerAreaBorderRadius: const BorderRadius.all(
                      Radius.circular(12),
                    ),
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(dialogContext),
                    child: Text('dialogs.cancel'.tr()),
                  ),
                  FilledButton(
                    onPressed: () => Navigator.pop(dialogContext, tempColor),
                    child: Text('dialogs.use_color'.tr()),
                  ),
                ],
              );
            },
          );
        },
      );

      if (result != null) {
        draftSlice.value = draftSlice.value.copyWith(color: result.toARGB32());
      }
    }

    void onSave() {
      if (formKey.currentState?.validate() ?? false) {
        final amount = double.parse(amountCtrl.text.replaceAll(',', '.'));
        ref
            .read(subsControllerProvider.notifier)
            .updateSlice(
              draftSlice.value.copyWith(
                name: nameCtrl.text.trim(),
                amount: amount,
              ),
            );
        Navigator.pop(context);
      }
    }

    final brandsAsync = ref.watch(brandsProvider);

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        // Drag handle
        Center(
          child: Container(
            width: 40,
            height: 4,
            margin: const EdgeInsets.only(top: 12, bottom: 8),
            decoration: BoxDecoration(
              color: theme.colorScheme.onSurfaceVariant.withValues(alpha: 0.3),
              borderRadius: BorderRadius.circular(2),
            ),
          ),
        ),
        // Title bar
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: Text('dialogs.cancel'.tr()),
              ),
              Expanded(
                child: Text(
                  'dialogs.edit_title'.tr(),
                  textAlign: TextAlign.center,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              TextButton(
                onPressed: onSave,
                child: Text(
                  'dialogs.save_btn'.tr(),
                  style: TextStyle(
                    color: theme.colorScheme.primary,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        // Scrollable form
        Flexible(
          child: SingleChildScrollView(
            padding: EdgeInsets.only(
              left: 20,
              right: 20,
              top: 16,
              bottom: MediaQuery.of(context).viewInsets.bottom + 24,
            ),
            child: brandsAsync.when(
              data: (allBrands) => Form(
                key: formKey,
                child: Column(
                  spacing: 8,
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const SizedBox(height: 8),
                    LayoutBuilder(
                      builder: (context, constraints) => RawAutocomplete<Brand>(
                        textEditingController: nameCtrl,
                        focusNode: brandFocusNode,
                        displayStringForOption: (option) => option.text,
                        optionsBuilder: (textEditingValue) {
                          if (textEditingValue.text.trim().isEmpty) {
                            return const Iterable<Brand>.empty();
                          }
                          final query = textEditingValue.text;
                          return allBrands
                              .where((option) => option.matchesQuery(query))
                              .take(30)
                              .toList();
                        },
                        onSelected: (selection) {
                          final accent = selection.brandAccentColor;
                          final defaultCurr = Currency.fromCode(
                            selection.defaultCurrency,
                          );
                          final pickedCurrency = settings == null
                              ? draftSlice.value.currency
                              : (defaultCurr == null ||
                                        defaultCurr == settings.currency
                                    ? null
                                    : defaultCurr);
                          draftSlice.value = draftSlice.value.copyWith(
                            brand: selection,
                            name: selection.text,
                            category:
                                selection.category ?? draftSlice.value.category,
                            color:
                                accent?.toARGB32() ?? draftSlice.value.color,
                            currency: pickedCurrency,
                          );
                          nameCtrl.value = TextEditingValue(
                            text: selection.text,
                            selection: TextSelection.collapsed(
                              offset: selection.text.length,
                            ),
                          );
                        },
                        fieldViewBuilder:
                            (
                              context,
                              textEditingController,
                              focusNode,
                              onFieldSubmitted,
                            ) {
                              return TextFormField(
                                controller: textEditingController,
                                focusNode: focusNode,
                                decoration: InputDecoration(
                                  labelText: 'dialogs.brand_label'.tr(),
                                  isDense: true,
                                  prefixIcon: draftSlice.value.brand != null
                                      ? Padding(
                                          padding: const EdgeInsets.all(8),
                                          child: BrandLogo(
                                            brand: draftSlice.value.brand,
                                          ),
                                        )
                                      : const Icon(Icons.search),
                                  suffixIcon: draftSlice.value.brand != null
                                      ? Tooltip(
                                          message: 'dialogs.selected_tooltip'
                                              .tr(
                                                args: [
                                                  draftSlice.value.brand!.text,
                                                ],
                                              ),
                                          child: Icon(
                                            Icons.check_circle,
                                            color: Theme.of(
                                              context,
                                            ).colorScheme.primary,
                                          ),
                                        )
                                      : null,
                                ),
                                validator: (value) =>
                                    (value == null || value.trim().isEmpty)
                                    ? 'dialogs.required'.tr()
                                    : null,
                                textInputAction: TextInputAction.search,
                                onChanged: (value) {
                                  if (draftSlice.value.brand != null &&
                                      draftSlice.value.brand!.text != value) {
                                    draftSlice.value = draftSlice.value
                                        .copyWith(brand: null);
                                  }
                                },
                                onFieldSubmitted: (_) => onFieldSubmitted(),
                              );
                            },
                        optionsViewBuilder: (context, onSelected, options) {
                          final list = options.toList(growable: false);
                          return Align(
                            alignment: Alignment.topLeft,
                            child: Material(
                              borderRadius: BorderRadius.circular(12),
                              clipBehavior: Clip.hardEdge,
                              elevation: 6,
                              child: ConstrainedBox(
                                constraints: BoxConstraints(
                                  maxWidth: constraints.maxWidth,
                                  maxHeight: 260,
                                ),
                                child: ListView.separated(
                                  padding: EdgeInsets.zero,
                                  shrinkWrap: true,
                                  itemCount: list.length,
                                  separatorBuilder: (_, _) =>
                                      const Divider(height: 0),
                                  itemBuilder: (context, index) {
                                    final option = list[index];
                                    return ListTile(
                                      leading: BrandLogo(
                                        brand: option,
                                        size: 40,
                                      ),
                                      title: Text(option.text),
                                      subtitle:
                                          option.category != null ||
                                              option.country != null
                                          ? Text(
                                              [
                                                if (option.category != null)
                                                  localizedCategoryLabel(
                                                    option.category!,
                                                  ),
                                                if (option.defaultCurrency !=
                                                    null)
                                                  option.defaultCurrency!,
                                                if (option.country != null)
                                                  option.country!,
                                              ].join(' • '),
                                            )
                                          : null,
                                      trailing: const Icon(
                                        Icons.north_east,
                                        size: 18,
                                      ),
                                      onTap: () => onSelected(option),
                                    );
                                  },
                                ),
                              ),
                            ),
                          );
                        },
                      ),
                    ),
                    TextFormField(
                      controller: amountCtrl,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: InputDecoration(
                        labelText: 'dialogs.amount_label'.tr(),
                        prefixText: '${billingCurrency.displaySymbol} ',
                        prefixIcon: const Icon(Icons.payments_outlined),
                        suffixIcon: settings == null
                            ? null
                            : Padding(
                                padding: const EdgeInsets.only(right: 8),
                                child: CurrencyDropdown(
                                  value: billingCurrency,
                                  onChanged: (c) async {
                                    final picked = c == settings.currency
                                        ? null
                                        : c;
                                    draftSlice.value = draftSlice.value
                                        .copyWith(currency: picked);
                                    if (picked != null &&
                                        !settings.hasRate(picked)) {
                                      await ref
                                          .read(
                                            exchangeRateSyncProvider.notifier,
                                          )
                                          .refresh(requiredCurrency: picked);
                                    }
                                  },
                                ),
                              ),
                        suffixIconConstraints: const BoxConstraints(),
                        isDense: true,
                      ),
                      validator: (v) {
                        final d = double.tryParse(
                          (v ?? '').replaceAll(',', '.'),
                        );
                        if (d == null || !d.isFinite || d < 0) {
                          return 'dialogs.invalid_number'.tr();
                        }
                        return null;
                      },
                    ),
                    if (settings != null && billingCurrency != previewCurrency)
                      ValueListenableBuilder<TextEditingValue>(
                        valueListenable: amountCtrl,
                        builder: (_, value, _) => LiveConversionBanner(
                          amountText: value.text,
                          billingCurrency: billingCurrency,
                          previewCurrency: previewCurrency,
                          settings: settings,
                          isRefreshing: isRefreshingRates,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 12,
                            vertical: 8,
                          ),
                          onCyclePreviewCurrency: () {
                            previewCurrencyState.value = nextPreviewCurrency(
                              current: previewCurrency,
                              billingCurrency: billingCurrency,
                              settings: settings,
                            );
                          },
                          onRefreshRates: () => ref
                              .read(exchangeRateSyncProvider.notifier)
                              .refresh(force: true),
                          onEditRate: () async {
                            final targetForEdit =
                                billingCurrency == settings.currency
                                ? previewCurrency
                                : billingCurrency;
                            final edit = await showExchangeRateDialog(
                              context,
                              from: targetForEdit,
                              main: settings.currency,
                              current: settings.rateFor(targetForEdit),
                            );
                            if (!context.mounted) return;
                            if (edit is RateSet) {
                              ref
                                  .read(settingsControllerProvider.notifier)
                                  .setExchangeRate(targetForEdit, edit.rate);
                            } else if (edit is RateRemoved) {
                              ref
                                  .read(settingsControllerProvider.notifier)
                                  .setExchangeRate(targetForEdit, null);
                            }
                          },
                        ),
                      ),
                    ListTile(
                      onTap: () async {
                        final pickedDate = await showCadenzaDatePicker(
                          context: context,
                          initialDate: draftSlice.value.startDate,
                          firstDate: DateTime(2000),
                          lastDate: DateTime(2100),
                          helpText: 'dialogs.start_date'.tr(),
                        );
                        if (!context.mounted) return;
                        if (pickedDate != null) {
                          draftSlice.value = draftSlice.value.copyWith(
                            startDate: pickedDate,
                          );
                        }
                      },
                      contentPadding: EdgeInsets.zero,
                      leading: CircleAvatar(
                        backgroundColor: Theme.of(
                          context,
                        ).colorScheme.primaryContainer,
                        child: const Icon(Icons.event, size: 20),
                      ),
                      title: Text('dialogs.start_date'.tr()),
                      subtitle: Text(
                        draftSlice.value.startDate
                            .toLocal()
                            .toString()
                            .split(' ')
                            .first,
                        style: Theme.of(context).textTheme.bodyMedium,
                      ),
                      trailing: const Icon(Icons.edit_calendar_outlined),
                    ),
                    DropdownButtonFormField<Frequency>(
                      initialValue: draftSlice.value.frequency,
                      isExpanded: true,
                      menuMaxHeight: 320,
                      borderRadius: BorderRadius.circular(12),
                      decoration: InputDecoration(
                        labelText: 'dialogs.frequency_label'.tr(),
                        prefixIcon: const Icon(Icons.repeat),
                        isDense: true,
                      ),
                      items: Frequency.values.map((f) {
                        return DropdownMenuItem(
                          value: f,
                          child: Text(
                            'frequency.${f.name}'.tr(),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                          ),
                        );
                      }).toList(),
                      onChanged: (v) {
                        if (v != null) {
                          draftSlice.value = draftSlice.value.copyWith(
                            frequency: v,
                          );
                        }
                      },
                    ),
                    Text(
                      'dialogs.slice_color'.tr(),
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: kSliceColors.map((c) {
                        final isSelected =
                            c.toARGB32() == draftSlice.value.color;
                        return GestureDetector(
                          onTap: () => draftSlice.value = draftSlice.value
                              .copyWith(color: c.toARGB32()),
                          child: AnimatedContainer(
                            duration: const Duration(milliseconds: 200),
                            curve: Curves.easeOut,
                            width: isSelected ? 44 : 38,
                            height: isSelected ? 44 : 38,
                            decoration: BoxDecoration(
                              color: c,
                              shape: BoxShape.circle,
                              border: Border.all(
                                color: isSelected
                                    ? Theme.of(context).colorScheme.primary
                                    : Colors.black12,
                                width: isSelected ? 3 : 1,
                              ),
                              boxShadow: [
                                if (isSelected)
                                  BoxShadow(
                                    color: Theme.of(context).colorScheme.primary
                                        .withValues(alpha: 0.25),
                                    blurRadius: 12,
                                    offset: const Offset(0, 4),
                                  ),
                              ],
                            ),
                            child: isSelected
                                ? const Icon(
                                    Icons.check,
                                    color: Colors.white,
                                    size: 20,
                                    shadows: [
                                      Shadow(
                                        color: Colors.black45,
                                        blurRadius: 2,
                                      ),
                                    ],
                                  )
                                : null,
                          ),
                        );
                      }).toList(),
                    ),
                    Builder(
                      builder: (context) {
                        final isCustomColor = !kSliceColors.any(
                          (c) => c.toARGB32() == draftSlice.value.color,
                        );
                        return Row(
                          children: [
                            Expanded(
                              child: OutlinedButton.icon(
                                onPressed: openCustomColorPicker,
                                icon: Icon(
                                  isCustomColor
                                      ? Icons.check_circle
                                      : Icons.colorize,
                                ),
                                label: Text(
                                  isCustomColor
                                      ? 'dialogs.custom_color_selected'.tr()
                                      : 'dialogs.custom_color_btn'.tr(),
                                ),
                                style: isCustomColor
                                    ? OutlinedButton.styleFrom(
                                        side: BorderSide(
                                          color: Theme.of(
                                            context,
                                          ).colorScheme.primary,
                                          width: 2,
                                        ),
                                        backgroundColor: Theme.of(context)
                                            .colorScheme
                                            .primaryContainer
                                            .withValues(alpha: 0.3),
                                      )
                                    : null,
                              ),
                            ),
                            if (isCustomColor) ...[
                              const SizedBox(width: 8),
                              Container(
                                width: 40,
                                height: 40,
                                decoration: BoxDecoration(
                                  color: Color(draftSlice.value.color),
                                  shape: BoxShape.circle,
                                  border: Border.all(
                                    color: Theme.of(
                                      context,
                                    ).colorScheme.primary,
                                    width: 2,
                                  ),
                                  boxShadow: [
                                    BoxShadow(
                                      color: Theme.of(context)
                                          .colorScheme
                                          .primary
                                          .withValues(alpha: 0.25),
                                      blurRadius: 8,
                                      offset: const Offset(0, 2),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ],
                        );
                      },
                    ),
                  ],
                ),
              ),
              loading: () => const SizedBox(
                height: 100,
                child: Center(child: CircularProgressIndicator()),
              ),
              error: (err, _) => Padding(
                padding: const EdgeInsets.symmetric(vertical: 16),
                child: Text('dialogs.error_loading'.tr(args: [err.toString()])),
              ),
            ),
          ),
        ),
      ],
    );
  }
}
