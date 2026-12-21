import 'dart:async';
import 'dart:io';

import 'package:easy_localization/easy_localization.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../models/money.dart';
import '../models/settings_view_model.dart';
import '../providers/app_lock.dart';
import '../providers/exchange_rate_provider.dart';
import '../providers/installments_controller.dart';
import '../providers/settings_controller.dart';
import '../providers/subs_controller.dart';
import '../providers/webdav_sync_provider.dart';
import '../services/app_icon_service.dart';
import '../services/desktop_tray_service.dart';
import '../services/live_activity_service.dart';
import '../utils/app_name.dart';
import '../utils/app_theme.dart';
import '../utils/currency_labels.dart';
import '../utils/notification_service.dart';
import '../widgets/app_icon_picker.dart';
import '../widgets/cadenza_app_bar.dart';
import '../widgets/color_scheme_picker.dart';
import '../widgets/display_currency_sheet.dart';
import '../widgets/exchange_rate_dialog.dart';
import '../widgets/qr_sync_desktop_sheet.dart';
import '../widgets/qr_sync_mobile_sheet.dart';
import '../widgets/rate_lookup_sheet.dart';
import '../widgets/update_dialog.dart';
import '../widgets/webdav_sync_sheet.dart';

class SettingsScreen extends HookConsumerWidget {
  const SettingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settingsAsync = ref.watch(settingsControllerProvider);

    return Scaffold(
      appBar: const CadenzaAppBar(),
      body: settingsAsync.when(
        data: (settings) => _buildSettings(context, settings, ref),
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (err, stack) => Center(child: Text('Error: $err')),
      ),
    );
  }

  Widget _buildSettings(
    BuildContext context,
    SettingsViewModel settings,
    WidgetRef ref,
  ) {
    return SafeArea(
      bottom: false,
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 880),
          child: ListView(
            padding: EdgeInsets.fromLTRB(
              16,
              16,
              16,
              96 + MediaQuery.paddingOf(context).bottom,
            ),
            children: [
          Text(
            'settings.title',
            style: Theme.of(
              context,
            ).textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.bold),
          ).tr(),
          const SizedBox(height: 24),
          // Theme Section
          _SettingsSection(
            title: 'settings.appearance'.tr(),
            children: [
              _SettingsTile(
                title: 'settings.theme'.tr(),
                subtitle: _getThemeLabel(settings.theme).tr(),
                onTap: () => _showThemeBottomSheet(context, settings, ref),
              ),
              _SettingsTile(
                title: 'settings.color_scheme'.tr(),
                subtitle: schemeDisplayName(settings.colorScheme),
                onTap: () =>
                    _showColorSchemeBottomSheet(context, settings, ref),
              ),
              _SettingsTile(
                title: 'app_icon.title'.tr(),
                subtitle:
                    ref.watch(currentAppIconProvider).value?.labelKey.tr() ??
                    '',
                onTap: () => _showAppIconSheet(context),
              ),
            ],
          ),
          const SizedBox(height: 24),
          // Currency Section
          _SettingsSection(
            title: 'settings.currency'.tr(),
            children: [
              _SettingsTile(
                title: 'settings.currency_unit'.tr(),
                subtitle: currencyTitle(settings.currency, context.locale),
                onTap: () => _showCurrencyBottomSheet(context, settings, ref),
              ),
              _SettingsTile(
                title: 'currency.display_currency_title'.tr(),
                subtitle: currencyTitle(
                  settings.effectiveDisplayCurrency,
                  context.locale,
                ),
                onTap: () => showDisplayCurrencySheet(context, ref, settings),
              ),
              _SettingsTile(
                title: 'settings.exchange_rates'.tr(),
                subtitle: settings.rateCount == 0
                    ? 'settings.exchange_rates_none'.tr()
                    : 'settings.exchange_rates_count'.plural(
                        settings.rateCount,
                      ),
                onTap: () => _showExchangeRatesSheet(context),
              ),
              _SettingsTile(
                title: 'rates.lookup_title'.tr(),
                subtitle: 'rates.lookup_desc'.tr(),
                onTap: () => showRateLookupSheet(context),
              ),
              _SettingsTile(
                title: 'settings.budget'.tr(),
                subtitle: settings.monthlyBudget == null
                    ? 'settings.budget_none'.tr()
                    : '${settings.currency.symbol}${formatRate(settings.monthlyBudget!)}',
                onTap: () => _editBudget(context, settings, ref),
              ),
            ],
          ),
          const SizedBox(height: 24),
          // Language Section
          _SettingsSection(
            title: 'settings.language'.tr(),
            children: [
              _SettingsTile(
                title: 'settings.language'.tr(),
                subtitle: switch (context.locale.languageCode) {
                  'en' => 'English',
                  'zh' => '简体中文',
                  _ => 'Türkçe',
                },
                onTap: () => _showLanguageBottomSheet(context),
              ),
            ],
          ),
          const SizedBox(height: 24),
          _SettingsSection(
            title: 'settings.security'.tr(),
            children: [_AppLockTile(enabled: settings.appLock)],
          ),
          const SizedBox(height: 24),
          if (DesktopTrayService.instance.isSupported) ...[
            const _DesktopTraySettingTile(),
            const SizedBox(height: 24),
          ],
          _SettingsSection(
            title: 'settings.notifications_title'.tr(),
            children: [
              _SettingsTile(
                title: 'settings.reminder_time'.tr(),
                subtitle: !kIsWeb && !(Platform.isAndroid || Platform.isIOS)
                    ? '${_reminderTime(settings).format(context)} · ${'settings.desktop_reminder_title'.tr()}'
                    : _reminderTime(settings).format(context),
                onTap: () => _pickReminderTime(context, settings, ref),
              ),
              const _ExactRemindersTile(),
            ],
          ),
          const SizedBox(height: 24),
          _SettingsSection(
            title: 'webdav.section_title'.tr(),
            children: [
              const _WebDavSyncTile(),
              _SettingsTile(
                title: 'qr_sync.entry_title'.tr(),
                subtitle: 'qr_sync.entry_subtitle'.tr(),
                onTap: () {
                  if (!kIsWeb &&
                      (Platform.isWindows ||
                          Platform.isMacOS ||
                          Platform.isLinux)) {
                    unawaited(showDesktopQrSyncSheet(context));
                  } else {
                    unawaited(showMobileQrSyncSheet(context));
                  }
                },
              ),
            ],
          ),
          const SizedBox(height: 24),
          // About Section
          _SettingsSection(
            title: 'settings.about'.tr(),
            children: [
              const _VersionTile(),
              _SettingsTile(
                title: 'update.check_title'.tr(),
                subtitle: 'update.check_subtitle'.tr(),
                onTap: () => showUpdateCheckDialog(context),
              ),
              _SettingsTile(
                title: appName,
                subtitle: 'Cadenza',
                onTap: null,
              ),
            ],
          ),
          const SizedBox(height: 24),
          if (kDebugMode)
            _SettingsSection(
              title: 'Developer',
              children: [
                _ResetOnboardingTile(ref: ref),
                _TestLiveActivityTile(),
              ],
            ),
        ],
          ),
        ),
      ),
    );
  }

  void _showAppIconSheet(BuildContext context) {
    showModalBottomSheet<void>(
      useRootNavigator: true,
      context: context,
      isScrollControlled: true,
      builder: (context) => const AppIconPicker(),
    );
  }

  String _getThemeLabel(ThemeMode mode) {
    switch (mode) {
      case ThemeMode.light:
        return 'settings.light';
      case ThemeMode.dark:
        return 'settings.dark';
      case ThemeMode.system:
        return 'settings.system';
    }
  }

  void _showThemeBottomSheet(
    BuildContext context,
    SettingsViewModel settings,
    WidgetRef ref,
  ) {
    showModalBottomSheet<void>(
      useRootNavigator: true,
      context: context,
      builder: (context) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  'settings.select_theme'.tr(),
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              ...[ThemeMode.light, ThemeMode.dark, ThemeMode.system].map(
                (mode) => _ThemeOption(
                  label: _getThemeLabel(mode).tr(),
                  isSelected: settings.theme == mode,
                  onTap: () {
                    ref
                        .read(settingsControllerProvider.notifier)
                        .updateTheme(mode);
                    Navigator.pop(context);
                  },
                ),
              ),
              const SizedBox(height: 16),
            ],
          ),
        );
      },
    );
  }

  void _showColorSchemeBottomSheet(
    BuildContext context,
    SettingsViewModel settings,
    WidgetRef ref,
  ) {
    showModalBottomSheet<void>(
      useRootNavigator: true,
      context: context,
      builder: (context) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  'settings.select_color_scheme'.tr(),
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              ColorSchemePicker(
                selectedScheme: settings.colorScheme,
                onSchemeSelected: (scheme) {
                  ref
                      .read(settingsControllerProvider.notifier)
                      .updateColorScheme(scheme);
                  Navigator.pop(context);
                },
              ),
              const SizedBox(height: 16),
            ],
          ),
        );
      },
    );
  }

  void _showCurrencyBottomSheet(
    BuildContext context,
    SettingsViewModel settings,
    WidgetRef ref,
  ) {
    final outerContext = context;
    showModalBottomSheet<void>(
      useRootNavigator: true,
      context: context,
      builder: (context) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  'settings.select_currency'.tr(),
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              Flexible(
                child: ConstrainedBox(
                  constraints: BoxConstraints(
                    maxHeight: MediaQuery.sizeOf(context).height * 0.6,
                  ),
                  child: ListView.builder(
                    itemCount: Currency.values.length,
                    itemBuilder: (_, i) {
                      final currency = Currency.values[i];
                      return _CurrencyOption(
                        currency: currency,
                        isSelected: settings.currency == currency,
                        onTap: () {
                          Navigator.pop(context);
                          _changeMainCurrency(
                            outerContext,
                            ref,
                            settings,
                            currency,
                          );
                        },
                      );
                    },
                  ),
                ),
              ),
              const SizedBox(height: 16),
            ],
          ),
        );
      },
    );
  }

  Future<void> _showLanguageBottomSheet(BuildContext context) async {
    await showModalBottomSheet<void>(
      useRootNavigator: true,
      context: context,
      builder: (context) {
        return SafeArea(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Padding(
                padding: const EdgeInsets.all(16),
                child: Text(
                  'settings.select_language'.tr(),
                  style: Theme.of(context).textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.bold,
                  ),
                ),
              ),
              LanguageOption(
                label: 'English',
                isSelected: context.locale.languageCode == 'en',
                onTap: () => _changeLanguage(context, const Locale('en')),
              ),
              LanguageOption(
                label: 'Türkçe',
                isSelected: context.locale.languageCode == 'tr',
                onTap: () => _changeLanguage(context, const Locale('tr')),
              ),
              LanguageOption(
                label: '简体中文',
                isSelected: context.locale.languageCode == 'zh',
                onTap: () => _changeLanguage(context, const Locale('zh')),
              ),
              const SizedBox(height: 16),
            ],
          ),
        );
      },
    );
  }
}

/// Rates are stored relative to the main currency, so switching to a
/// currency without a rate would drop them all. Live rates are fetched first
/// when auto-fetch is on; otherwise (or when that fails) the one missing rate
/// is asked for in the old main currency, and cancelling keeps the current
/// main currency and rates.
Future<void> _changeMainCurrency(
  BuildContext context,
  WidgetRef ref,
  SettingsViewModel settings,
  Currency next,
) async {
  final notifier = ref.read(settingsControllerProvider.notifier);
  if (next != settings.currency &&
      settings.rateCount > 0 &&
      !settings.hasRate(next)) {
    if (settings.autoFetchExchangeRates) {
      await ref.read(exchangeRateSyncProvider.notifier).refresh(force: true);
    }
    final latest = ref.read(settingsControllerProvider).value ?? settings;
    if (!latest.hasRate(next)) {
      if (!context.mounted) return;
      final edit = await showExchangeRateDialog(
        context,
        from: next,
        main: latest.currency,
      );
      if (edit is! RateSet) return;
      notifier.setExchangeRate(next, edit.rate);
    }
  }
  notifier.updateCurrency(next);
}

void _showExchangeRatesSheet(BuildContext context) {
  showModalBottomSheet<void>(
    context: context,
    useRootNavigator: true,
    isScrollControlled: true,
    builder: (_) => const _ExchangeRatesSheet(),
  );
}

/// Every non-main currency with live auto-refresh toggle and manual override.
class _ExchangeRatesSheet extends ConsumerWidget {
  const _ExchangeRatesSheet();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final settings = ref.watch(
      settingsControllerProvider.select((s) => s.value),
    );
    if (settings == null) return const SizedBox.shrink();
    final rateSync = ref.watch(exchangeRateSyncProvider);
    final theme = Theme.of(context);
    final others = Currency.values
        .where((c) => c != settings.currency)
        .toList();
    final updatedLabel = settings.exchangeRatesUpdatedAt == null
        ? 'settings.exchange_rates_hint'.tr()
        : 'rates.updated_with_source'.tr(
            args: [
              DateFormat.yMd().add_Hm().format(
                settings.exchangeRatesUpdatedAt!.toLocal(),
              ),
              settings.exchangeRatesSource ?? 'Live',
            ],
          );

    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(context).height * 0.78,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 20, 12, 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      'settings.exchange_rates'.tr(),
                      style: theme.textTheme.titleMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                  ),
                  FilledButton.tonalIcon(
                    onPressed: rateSync.isRefreshing
                        ? null
                        : () => ref
                              .read(exchangeRateSyncProvider.notifier)
                              .refresh(force: true),
                    icon: rateSync.isRefreshing
                        ? const SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(strokeWidth: 2),
                          )
                        : const Icon(Icons.sync_rounded, size: 16),
                    label: Text(
                      rateSync.isRefreshing
                          ? 'rates.fetching'.tr()
                          : 'rates.refresh_now'.tr(),
                    ),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Text(
                updatedLabel,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ),
            SwitchListTile.adaptive(
              contentPadding: const EdgeInsets.symmetric(horizontal: 20),
              dense: true,
              title: Text('rates.auto_fetch_title'.tr()),
              subtitle: Text('rates.auto_fetch_desc'.tr()),
              value: settings.autoFetchExchangeRates,
              onChanged: (v) => ref
                  .read(settingsControllerProvider.notifier)
                  .setAutoFetchExchangeRates(enabled: v),
            ),
            if (rateSync.lastError != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Text(
                  'rates.fetch_failed'.tr(),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.error,
                  ),
                ),
              ),
            const Divider(height: 1),
            Flexible(
              child: ListView.builder(
                itemCount: others.length,
                itemBuilder: (context, i) => _ExchangeRateTile(
                  currency: others[i],
                  main: settings.currency,
                  rate: settings.rateFor(others[i]),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ExchangeRateTile extends ConsumerWidget {
  const _ExchangeRateTile({
    required this.currency,
    required this.main,
    required this.rate,
  });

  final Currency currency;
  final Currency main;
  final double? rate;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    return ListTile(
      title: Text('rates.equals'.tr(args: [currency.code])),
      subtitle: showsChineseCurrencyNames(context.locale)
          ? Text(currency.zhName)
          : null,
      trailing: Text(
        rate == null ? '—' : '${formatRate(rate!)} ${main.symbol}',
        style: theme.textTheme.titleSmall?.copyWith(
          color: rate == null
              ? theme.colorScheme.onSurfaceVariant
              : theme.colorScheme.primary,
          fontWeight: FontWeight.w600,
        ),
      ),
      onTap: () async {
        final edit = await showExchangeRateDialog(
          context,
          from: currency,
          main: main,
          current: rate,
        );
        final notifier = ref.read(settingsControllerProvider.notifier);
        switch (edit) {
          case RateSet(:final rate):
            notifier.setExchangeRate(currency, rate);
          case RateRemoved():
            notifier.setExchangeRate(currency, null);
          case null:
            break;
        }
      },
    );
  }
}

/// Turning the lock on or off asks for authentication first, so someone
/// holding an unlocked phone can't quietly remove it.
class _AppLockTile extends ConsumerWidget {
  const _AppLockTile({required this.enabled});

  final bool enabled;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Same look as _SettingsTile.
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: Theme.of(context).colorScheme.surfaceContainer,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
          side: BorderSide(
            color: Theme.of(context).colorScheme.outline.withValues(alpha: 0.2),
          ),
        ),
        child: SwitchListTile(
          title: Text('settings.app_lock'.tr()),
          subtitle: Text('settings.app_lock_desc'.tr()),
          value: enabled,
          onChanged: (on) async {
            final messenger = ScaffoldMessenger.of(context);
            final lock = ref.read(appLockProvider.notifier);
            final auth = ref.read(deviceAuthProvider);
            if (!await auth.isSupported()) {
              messenger.showSnackBar(
                SnackBar(content: Text('settings.app_lock_unsupported'.tr())),
              );
              return;
            }
            if (!await lock.confirm(
              reason: 'lock.reason'.tr(namedArgs: {'name': appName}),
            )) {
              return;
            }
            ref
                .read(settingsControllerProvider.notifier)
                .setAppLock(enabled: on);
          },
        ),
      ),
    );
  }
}

/// Android only: lets reminders fire at the chosen minute instead of when
/// the OS batches them (up to about an hour late). The switch opens the
/// system screen; the state is re-read when the app comes back.
class _ExactRemindersTile extends ConsumerStatefulWidget {
  const _ExactRemindersTile();

  @override
  ConsumerState<_ExactRemindersTile> createState() =>
      _ExactRemindersTileState();
}

class _ExactRemindersTileState extends ConsumerState<_ExactRemindersTile>
    with WidgetsBindingObserver {
  bool? _allowed;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_refresh());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_refresh());
  }

  Future<void> _refresh() async {
    final allowed = await ref
        .read(notificationServiceProvider)
        .exactRemindersAllowed();
    if (!mounted || allowed == _allowed) return;
    final changed = _allowed != null;
    setState(() => _allowed = allowed);
    // Re-register with the new precision.
    if (changed) {
      unawaited(
        ref
            .read(subsControllerProvider.notifier)
            .forceRescheduleNotifications(),
      );
      unawaited(
        ref
            .read(installmentsControllerProvider.notifier)
            .forceRescheduleNotifications(),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final allowed = _allowed;
    if (allowed == null) return const SizedBox.shrink();
    // Same look as _SettingsTile.
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: Theme.of(context).colorScheme.surfaceContainer,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
          side: BorderSide(
            color: Theme.of(context).colorScheme.outline.withValues(alpha: 0.2),
          ),
        ),
        child: SwitchListTile(
          title: Text('settings.exact_reminders'.tr()),
          subtitle: Text(
            allowed
                ? 'settings.exact_reminders_on'.tr()
                : 'settings.exact_reminders_off'.tr(),
          ),
          value: allowed,
          onChanged: (_) async {
            await ref.read(notificationServiceProvider).requestExactReminders();
            await _refresh();
          },
        ),
      ),
    );
  }
}

Future<void> _editBudget(
  BuildContext context,
  SettingsViewModel settings,
  WidgetRef ref,
) async {
  final result = await showDialog<_BudgetEdit>(
    context: context,
    builder: (_) => _BudgetDialog(
      current: settings.monthlyBudget,
      symbol: settings.currency.symbol,
    ),
  );
  if (result == null) return;
  ref.read(settingsControllerProvider.notifier).setMonthlyBudget(result.value);
}

/// Dialog result; [value] null means "remove the budget".
class _BudgetEdit {
  const _BudgetEdit(this.value);
  final double? value;
}

class _BudgetDialog extends HookWidget {
  const _BudgetDialog({required this.current, required this.symbol});

  final double? current;
  final String symbol;

  @override
  Widget build(BuildContext context) {
    final controller = useTextEditingController(
      text: current == null ? '' : formatRate(current!),
    );
    final error = useState<String?>(null);
    void save() {
      final v = double.tryParse(controller.text.trim().replaceAll(',', '.'));
      if (v == null || !v.isFinite || v <= 0) {
        error.value = 'settings.budget_invalid'.tr();
        return;
      }
      Navigator.of(context).pop(_BudgetEdit(v));
    }

    return AlertDialog.adaptive(
      title: Text('settings.budget_title'.tr()),
      content: Material(
        type: MaterialType.transparency,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              'settings.budget_hint'.tr(),
              style: Theme.of(context).textTheme.bodySmall,
            ),
            TextField(
              controller: controller,
              autofocus: true,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: InputDecoration(
                prefixText: symbol,
                errorText: error.value,
              ),
              onSubmitted: (_) => save(),
            ),
          ],
        ),
      ),
      actions: [
        if (current != null)
          TextButton(
            onPressed: () => Navigator.of(context).pop(const _BudgetEdit(null)),
            child: Text('settings.budget_remove'.tr()),
          ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text('dialogs.cancel'.tr()),
        ),
        FilledButton(onPressed: save, child: Text('common.save'.tr())),
      ],
    );
  }
}

TimeOfDay _reminderTime(SettingsViewModel settings) => TimeOfDay(
  hour: settings.reminderMinutes ~/ 60 % 24,
  minute: settings.reminderMinutes % 60,
);

Future<void> _pickReminderTime(
  BuildContext context,
  SettingsViewModel settings,
  WidgetRef ref,
) async {
  final picked = await showTimePicker(
    context: context,
    initialTime: _reminderTime(settings),
  );
  if (picked == null) return;
  ref
      .read(settingsControllerProvider.notifier)
      .updateReminderMinutes(picked.hour * 60 + picked.minute);
}

/// Switches language and re-schedules reminders so their text follows it.
Future<void> _changeLanguage(BuildContext context, Locale locale) async {
  final container = ProviderScope.containerOf(context, listen: false);
  final subs = container.read(subsControllerProvider.notifier);
  final installments = container.read(installmentsControllerProvider.notifier);
  // Start the switch before popping: context may belong to the sheet.
  final switched = context.setLocale(locale);
  Navigator.pop(context);
  await switched;
  await subs.forceRescheduleNotifications();
  await installments.forceRescheduleNotifications();
}

class _SettingsSection extends StatelessWidget {
  const _SettingsSection({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: Theme.of(context).textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.bold,
            color: Theme.of(context).colorScheme.primary,
          ),
        ),
        const SizedBox(height: 12),
        ...children,
      ],
    );
  }
}

class _SettingsTile extends StatelessWidget {
  const _SettingsTile({
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    // Material (not a decorated Container) so ListTile ink splashes are visible.
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: Theme.of(context).colorScheme.surfaceContainer,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
          side: BorderSide(
            color: Theme.of(context).colorScheme.outline.withValues(alpha: 0.2),
          ),
        ),
        child: ListTile(
          title: Text(title),
          subtitle: Text(subtitle),
          trailing: onTap != null
              ? Icon(
                  Icons.chevron_right,
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                )
              : null,
          onTap: onTap,
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 8,
          ),
        ),
      ),
    );
  }
}

class _DesktopTraySettingTile extends ConsumerWidget {
  const _DesktopTraySettingTile();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final closeBehavior =
        ref.watch(desktopCloseBehaviorProvider).value ??
        DesktopCloseBehavior.ask;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: Theme.of(context).colorScheme.surfaceContainer,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
          side: BorderSide(
            color: Theme.of(context).colorScheme.outline.withValues(alpha: 0.2),
          ),
        ),
        child: ListTile(
          leading: const Icon(Icons.desktop_windows_outlined),
          title: Text('desktop_tray.setting_title'.tr()),
          subtitle: Text(
            switch (closeBehavior) {
              DesktopCloseBehavior.ask => 'desktop_tray.mode_ask'.tr(),
              DesktopCloseBehavior.tray => 'desktop_tray.mode_tray'.tr(),
              DesktopCloseBehavior.exit => 'desktop_tray.mode_exit'.tr(),
            },
          ),
          trailing: const Icon(Icons.chevron_right),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 8,
          ),
          onTap: () => _showDesktopCloseBehaviorDialog(
            context,
            ref,
            closeBehavior,
          ),
        ),
      ),
    );
  }
}

void _showDesktopCloseBehaviorDialog(
  BuildContext context,
  WidgetRef ref,
  DesktopCloseBehavior current,
) {
  unawaited(
    showDialog<void>(
      context: context,
      builder: (dialogContext) => SimpleDialog(
        title: Text('desktop_tray.setting_title'.tr()),
        children: [
          RadioGroup<DesktopCloseBehavior>(
            groupValue: current,
            onChanged: (selected) {
              if (selected == null) return;
              Navigator.of(dialogContext).pop();
              unawaited(
                ref
                    .read(desktopCloseBehaviorProvider.notifier)
                    .setBehavior(selected),
              );
            },
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                RadioListTile<DesktopCloseBehavior>(
                  value: DesktopCloseBehavior.ask,
                  title: Text('desktop_tray.mode_ask'.tr()),
                ),
                RadioListTile<DesktopCloseBehavior>(
                  value: DesktopCloseBehavior.tray,
                  title: Text('desktop_tray.mode_tray'.tr()),
                ),
                RadioListTile<DesktopCloseBehavior>(
                  value: DesktopCloseBehavior.exit,
                  title: Text('desktop_tray.mode_exit'.tr()),
                ),
              ],
            ),
          ),
        ],
      ),
    ),
  );
}

class _WebDavSyncTile extends ConsumerWidget {
  const _WebDavSyncTile();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final config = ref.watch(webDavConfigControllerProvider).value;
    final subtitle = config == null || !config.isConfigured
        ? 'webdav.not_configured'.tr()
        : config.lastSyncAt == null
        ? 'webdav.never_synced'.tr()
        : 'webdav.last_sync'.tr(
            args: [
              DateFormat.yMd(
                context.locale.toString(),
              ).add_Hm().format(config.lastSyncAt!),
            ],
          );
    return _SettingsTile(
      title: 'webdav.title'.tr(),
      subtitle: subtitle,
      onTap: () => showWebDavSyncSheet(context),
    );
  }
}

class _VersionTile extends HookWidget {
  const _VersionTile();

  @override
  Widget build(BuildContext context) {
    final info = useFuture(useMemoized(PackageInfo.fromPlatform)).data;
    return _SettingsTile(
      title: 'settings.version'.tr(),
      subtitle: info == null ? '—' : '${info.version} (${info.buildNumber})',
      onTap: null,
    );
  }
}

class _ThemeOption extends StatelessWidget {
  const _ThemeOption({
    required this.label,
    required this.isSelected,
    required this.onTap,
  });

  final String label;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      title: Text(label),
      leading: isSelected
          ? Icon(
              Icons.radio_button_checked,
              color: Theme.of(context).colorScheme.primary,
            )
          : const Icon(Icons.radio_button_unchecked),
      onTap: onTap,
    );
  }
}

class _CurrencyOption extends StatelessWidget {
  const _CurrencyOption({
    required this.currency,
    required this.isSelected,
    required this.onTap,
  });

  final Currency currency;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      title: Text(currencyTitle(currency, context.locale)),
      leading: isSelected
          ? Icon(
              Icons.radio_button_checked,
              color: Theme.of(context).colorScheme.primary,
            )
          : const Icon(Icons.radio_button_unchecked),
      onTap: onTap,
    );
  }
}

class _ResetOnboardingTile extends StatelessWidget {
  const _ResetOnboardingTile({required this.ref});

  final WidgetRef ref;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: cs.errorContainer.withValues(alpha: 0.3),
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
          side: BorderSide(color: cs.error.withValues(alpha: 0.3)),
        ),
        child: ListTile(
          title: Text(
            'Reset onboarding',
            style: TextStyle(color: cs.error, fontWeight: FontWeight.w600),
          ),
          subtitle: Text(
            'Show intro screens again',
            style: TextStyle(color: cs.error.withValues(alpha: 0.7)),
          ),
          leading: Icon(Icons.restart_alt_rounded, color: cs.error),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 8,
          ),
          onTap: () async {
            final confirmed = await showDialog<bool>(
              context: context,
              builder: (ctx) => AlertDialog(
                title: const Text('Reset onboarding?'),
                content: const Text(
                  'This will show the intro screens on next app launch.',
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(ctx, false),
                    child: const Text('Cancel'),
                  ),
                  FilledButton(
                    onPressed: () => Navigator.pop(ctx, true),
                    style: FilledButton.styleFrom(backgroundColor: cs.error),
                    child: const Text('Reset'),
                  ),
                ],
              ),
            );
            if ((confirmed ?? false) && context.mounted) {
              ref
                  .read(settingsControllerProvider.notifier)
                  .updateIsFirstTime(isFirstTime: true);
              context.go('/intro');
            }
          },
        ),
      ),
    );
  }
}

class LanguageOption extends StatelessWidget {
  const LanguageOption({
    super.key,
    required this.label,
    required this.isSelected,
    required this.onTap,
  });

  final String label;
  final bool isSelected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      title: Text(label),
      leading: isSelected
          ? Icon(
              Icons.radio_button_checked,
              color: Theme.of(context).colorScheme.primary,
            )
          : const Icon(Icons.radio_button_unchecked),
      onTap: onTap,
    );
  }
}

class _TestLiveActivityTile extends StatelessWidget {
  @override
  Widget build(BuildContext context) {
    return ListTile(
      title: const Text('Test Live Activity'),
      subtitle: const Text('Force-starts with dummy Netflix sub'),
      leading: const Icon(Icons.live_tv),
      onTap: () async {
        const subsJson =
            r'[{"name":"Netflix","amount":15.99,"currency":"$","color":4294901760}]';
        await LiveActivityService.instance.startRaw(subsJson);
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text(
                'Live Activity started — lock the screen to see it',
              ),
            ),
          );
        }
      },
    );
  }
}
