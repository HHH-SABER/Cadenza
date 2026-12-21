# Changelog

All notable changes to Cadenza will be documented in this file.

The format is based on [Keep a Changelog](https://keepachangelog.com/en/1.1.0/),
and this project adheres to [Semantic Versioning](https://semver.org/spec/v2.0.0.html).

## [Unreleased]

## [2.3.9+92] - 2026-12-21

### 中文

* **增强：Windows 长截图自动分片识别与中文优先：** 超过系统 OCR 尺寸上限（约 2600px）的手机长截图会自动等比缩放并带重叠纵向分片识别去重；优先选用简体中文语言包，并在缺失时给出更清晰的提示。
* **修复：Android 双栏账单 OCR 行排序更稳：** 按视觉行容差聚类后再左右排序，避免右侧金额比左侧标签高几像素时错位。
* **修复：截图录入跨年与日期边界：** 支持刚逾期 14 天内的账单保持当年、多张截图跨年自动衔接年份、2 月不存在日期自动钳位、跨年标题不再误取下一年金额，并支持「12月20日应还 317.58」同行无「元」格式。
* **增强：截图录入核对页体验：** 新增「追加截图」、切换渠道自动联动默认名称与标题、已有同渠道未结清计划时温和提醒防重复记账、超过 4 行未识别文本提示剩余行数、采用出现最多的众数还款日，并消除分期计划总金额可能出现的 `0.01` 舍入差。
* **修复：通知同步更可靠：** 首次清理提醒失败不再被静默吞掉；WebDAV / 扫码恢复及切换语言后同时强刷订阅与分期账单提醒。
* **修复：统计页跨午夜自动刷新与数据库时间一致：** 统计页纳入日期变化键并缓存支付方式分组，数据库写入与按月范围查询统一为本地时间格式，桌面关闭守卫销毁时清理托盘回调。

### English

* **Improved: Windows long-screenshot OCR tiling & Chinese preference:** Long mobile screenshots exceeding the Windows OCR max dimension (~2600 px) are now scaled and processed in overlapping vertical tiles with deduplication, preferring `zh-Hans-CN` when available.
* **Fixed: Android two-column OCR line ordering:** Lines are now clustered into visual rows with vertical tolerance before sorting left to right, preventing slightly higher right-column amounts from jumping ahead of left-column labels.
* **Fixed: screenshot bill parser date and year edge cases:** Recent overdue bills (within 14 days) stay in the current year, consecutive screenshots carry forward the running year, invalid February days clamp to month-end, year headers stop lookahead searches, and same-line amounts without "元" (e.g. `12月20日应还 317.58`) are recognized.
* **Improved: screenshot import review UX:** Added "Add screenshots", automatic default provider/title syncing when switching providers, a non-blocking duplicate active-plan warning, overflow count for unparsed lines beyond 4, mode-based repayment day, and exact rounded principal totals matching schedule rows.
* **Fixed: notification sync reliability:** Errors in `cancelNotificationsInRange` now propagate so failed first-run cleanup invalidates the cache; WebDAV/QR restore and language switches now force-reschedule both subscription and installment reminders.
* **Fixed: analytics rollover caching, DB date normalization & tray cleanup:** Analytics memoization now keys on the current day and caches payment-method groups, DB inserts/updates/range queries normalize dates to local ISO-8601, and `DesktopCloseGuard.dispose()` clears the tray close handler.

## [2.3.8+91] - 2026-12-21

### 中文

* **修复：截图录入不再误造「幽灵账单」期数：** 收紧独立金额行识别规则，避免花呗等账单里紧邻的「12月待还」「共12期」「已还3期」等文字被误认成金额。
* **修复：截图录入弹窗稳定性与金额校验：** 识别或创建期间防止被下滑/返回键强关，补充异步返回检查避免报错；清空或输入非法金额时不再静默保留旧值，并在保存前明确提示与拦截。
* **修复：保护账单隐私（Android）：** 移除正式版 Android OCR 识别时向系统日志打印账单原文的调试输出。
* **修复：Windows 截图识别退出稳定性：** 修正后台 OCR 线程在窗口关闭后的内存访问与消息队列泄漏风险。
* **修复：直达记账页编辑流水的汇率冻结问题：** 确保在记账页直接增删改流水时等待历史数据加载完成，切换币种时正确冻结汇率且不会覆盖最新数据。
* **修复：开启应用锁时点击窗口关闭按钮卡死（Windows）：** 锁屏状态下关闭确认弹窗现在会正确显示在锁屏界面上方并可正常操作，同时减少启动早期读取关闭偏好的竞态。
* **修复：Android 切换「精确提醒」权限后立即生效：** 权限变化后强制刷新订阅与分期账单提醒，不再因增量缓存一致而跳过重排。

### English

* **Fixed: phantom bill periods in screenshot import:** Tightened standalone amount matching so adjacent labels such as "12月待还", "共12期", or "已还3期" are no longer mistaken for amounts.
* **Fixed: screenshot import dialog lifecycle and amount validation:** Disabled drag/back dismissal while busy, added `mounted` guards after async steps, stopped keeping stale amounts when fields are cleared or invalid, and rejected invalid/non-positive rows before saving.
* **Fixed: Android bill privacy:** Removed unconditional `debugPrint` logging of raw OCR text lines on release builds.
* **Fixed: Windows OCR shutdown safety:** Removed the detached worker thread's `this` capture and added cleanup for stale result messages posted after window destruction.
* **Fixed: FX-rate freezing when editing directly from Ledger:** Ledger mutations now await initial controller load so currency changes always freeze the right rate and never race with `build()`.
* **Fixed: desktop close dialog deadlock while locked (Windows):** When App Lock is active, the close confirmation dialog now renders above the lock screen and stays interactive, while awaiting saved close preferences during startup.
* **Fixed: Android exact-alarm toggle taking effect immediately:** Permission changes now force a full reschedule for both subscription and installment reminders instead of being skipped by the incremental cache.

## [2.3.7+90] - 2026-12-19

### 中文

* **修复：Android 截图录入识别结果错乱：** Android 端系统 OCR（ML Kit）返回的文字块并不按阅读顺序，年份标题（如「2027年」）会插在某期名称与金额之间并被误当成金额，导致期数与合计错乱。现在先按文字行的位置（从上到下、从左到右）排序，再交给解析器；京东白条 22 期长截图在 Android 上可完整识别（识别合计 ¥1633.12 与截图总额一致）。
* **增强：截图录入解析容错：** 独立的年份行不再被当作金额；「还款日」等字被 OCR 认错（如「还教日」）时，只要同一行仍有「还…元」和日期，仍可识别该期的金额与日期。

### English

* **Fixed: scrambled OCR results in Android screenshot import:** ML Kit returns text blocks out of reading order — a year header (e.g. "2027") could land between a period label and its amount and be mistaken for an amount, corrupting periods and totals. Lines are now sorted by position (top→bottom, left→right) before parsing; the 22-period JD Baitiao long screenshot now imports completely on Android (recognized sum ¥1633.12 matches the screenshot total).
* **Improved parser tolerance:** standalone year lines are no longer treated as amounts; when OCR misreads 还款日 (e.g. "还教日"), a line that still contains "还…元" before a date now yields that period's amount and date.

## [2.3.6+89] - 2026-12-19

### 中文

* **新增「截图录入」账单 / 分期账单：**
  * 「记账 → 分期账单」新增**「截图录入」**入口，可一次选择多张花呗 / 京东白条等「全部待还」列表或账单页截图；文字在**本机**识别（Windows 用系统内置 OCR，Android 用 ML Kit 捆绑中文模型），图片不会上传。
  * 自动识别**渠道、每期金额、还款日、年份与总额**，并提示「识别合计」与「截图总额」是否一致；未能识别的行会单独列出，提醒手动补充。
  * 识别结果先进入**可编辑的核对页**（改金额 / 日期、增删期数、改渠道与计划名称），确认后才创建分期账单，并支持各期还款日不同。
* **性能优化：**
  * 提醒改为**增量重排**：编辑订阅或记一笔还款时，只取消 / 重排发生变化的提醒，不再每次全量重排。
  * 统计页的汇率换算、排序、分组与流水汇总改为**按输入缓存**，不再每次重绘都重算。
  * 记账页改为**按月查询数据库**（走日期索引），不再把全部流水载入内存再过滤。
  * 收窄了 13 处宽泛的 provider 监听（23 → 10），减少无关重建。

### English

* **New: import bills / installment bills from screenshots:**
  * A new **Import from screenshot** entry under Transactions → Installments reads one or more screenshots of a Huabei / JD Baitiao bill list **on the device** (built-in Windows OCR, bundled ML Kit Chinese model on Android); images are never uploaded.
  * Recognizes the **provider, per-period amount, due date, year and total**, reports whether the recognized sum matches the total in the screenshot, and lists the lines it could not read.
  * The result lands in an **editable review sheet** (amounts, dates, add/remove periods, provider, plan name) before the plan is created, and periods may have different due days.
* **Performance:**
  * Reminders are now **rescheduled incrementally**: an edit only cancels / re-registers the reminders that changed instead of rebuilding the whole schedule.
  * The analytics screen **caches** currency conversion, sorting, grouping and the ledger summary per input.
  * The ledger reads **one month from the database** (date index) instead of loading every transaction into memory.
  * 13 broad provider watches were narrowed (23 → 10), so unrelated changes no longer rebuild screens.

## [2.3.5+88] - 2026-12-19

### 中文

* **修复：离开首页后点窗口关闭按钮毫无反应（Windows）：** 关闭/托盘的处理逻辑原先挂在首页组件上，一旦切换到「记账 / 日历 / 统计 / 设置 / 订阅详情」等页面，首页组件被销毁，系统的关闭请求就被静默丢弃——既不弹出「隐藏到托盘 / 直接退出」选项，程序也不会退出。现在关闭处理提升到应用根节点，**在任何页面**点关闭都会正常弹出选项；若此前已勾选「记住我的选择」，则直接按记住的行为执行（可在「设置 → 关闭窗口行为」随时修改）。

### English

* **Fixed: the window close button did nothing outside the home page (Windows):** The close/tray handling used to live in the home-page widget, so after switching to Transactions, Calendar, Analytics, Settings or a subscription detail page that widget was disposed and the native close request was silently dropped — no "Hide to tray / Exit" dialog and no exit. The handler now lives at the app root, so closing from **any page** shows the dialog, or immediately follows a remembered choice (changeable in Settings → Window Close Behavior).

## [2.3.4+87] - 2026-12-17

### 中文

* **按月待还总览与阶梯不等额分期（对标花呗 / 京东白条）：**
  * 「分期账单」新增**「按月账单 | 按计划」**切换，顶部同时展示**本月待还、下月待还、全部待还**三项核心金额；下方支持**待还账单 / 历史账单**分栏与按年份分组（如 `2026年` / `2027年`）展示每月待还总额，展开即可一键还清或部分还款。
  * 新建账单分期新增**「逐月自定义（总账单）」**模式，支持逐月输入、复制上月、**批量粘贴**每月不等额金额并实时合计，轻松录入花呗/白条多笔分期叠加后的阶梯账单。
* **完善金融细节与灵活还款：**
  * 新增可选**账单日 / 出账日**（自动换算并展示记账周期如 `11.12–12.11` 与「已出账 / 累计中 / 未出账」状态）及**前 N 期免服务费**（例如前 8 期服务费全免，后 N 期起计费）。
  * 支持每期**部分还款**与一键回滚（自动记录并精准清理全部关联流水），以及随时修改分期计划名称/账单日和单期金额/到期日。
* **桌面端系统托盘与关闭选项（Windows）：**
  * 点击窗口关闭按钮支持选择**「隐藏到系统托盘（保留后台到期提醒）」**或**「直接退出程序」**并可记住选择；可在「设置 → 关闭窗口行为」随时更改，托盘支持左键呼出与右键打开/退出菜单。

### English

* **Monthly bill overview & unequal stepped schedules (Huabei / Baitiao style):**
  * Added a **Monthly Bills | By Plan** switcher inside Installments along with a 3-metric header (**Due This Month**, **Due Next Month**, **Total Remaining**), Upcoming/History sub-tabs, and year-grouped monthly cards (`2026`, `2027`, etc.) with inline repayment actions.
  * Added **Custom Monthly** bill creation with inline editing, Repeat Last Month, and **Batch Paste** to effortlessly track stepped monthly installment totals.
* **Statement cycles, fee-free initial periods, partial payments & editing:**
  * Added optional **Statement Day** (calculating billing cycles and `Billed` / `Accumulating` / `Unbilled` badges) and **Fee-Free Initial Periods** (e.g., 0 fee for the first N periods).
  * Added **Partial Payments** (with full rollback of multiple linked transactions) and inline editing for plan details and individual schedule amounts/dates.
* **Windows System Tray & Close-to-Tray Option:**
  * Closing the Windows app now lets you **Hide to System Tray** (keeping reminders active) or **Exit**, with an optional "Remember my choice" checkbox and a dedicated **Settings → Window Close Behavior** selector.

## [2.3.3+86] - 2026-12-16

### 中文

* **新增花呗 / 京东白条分期账单与分期购物记账：** 在「记账」页新增「分期账单」看板，支持**已有账单分期还账**（花呗、京东白条、信用卡分期及自定义渠道）与**分期购买物品**（含可选首付、消费分类）两种模式。
* **完整分期生命周期与防重复记账：** 支持存量分期已还期数迁移、免息/每期费/总手续费/每期费率四种算费方式、实时折算实际年化利率（APR）与每期精确拆账预览；支持一键「标记已还 / 撤销已还」、自动生成带分期徽标的关联流水、防重复记账口径切换以及「提前结清（减免后续手续费）」。
* **日历联动与多天自定义提醒：** 分期每期应还日同步展示在「日历」页并支持点开直接还款；支持为每个分期计划**多选**提醒时机（还款日当天、提前 1/3/7 天），且与订阅提醒隔离、天然兼容坚果云与局域网扫码同步。

## [2.3.2+85] - 2026-12-15

### 中文

* **统一全新三级日期选择器：** 新建订阅、编辑订阅、记账与订阅详情页全部升级为统一的年 / 月 / 日三级日历弹窗；顶部独立拆分「年份」与「月份」胶囊按钮，支持 12 个月网格一键直达、跨月与闰年日期自动修正以及「今天」快捷跳转，并修复了订阅详情页开始日期滚动即直接保存的问题。

### English

* **Unified three-level date picker:** Replaced all date pickers across New Subscription, Edit Subscription, Ledger, and Subscription Details with a unified Year / Month / Day calendar dialog featuring independent Year and Month selector pills, a 12-month quick grid, automatic end-of-month and leap-year clamping, a "Today" shortcut, and explicit Cancel/Confirm actions on Subscription Details.

## [2.3.1+84] - 2026-12-15

### 中文

* **修复同步恢复后主页仍显示为空的问题：** 修复从坚果云或局域网扫码恢复数据后，控制器未及时重载新数据库导致旧空状态写回覆盖的问题；现在同步完成后无需重启应用即可立即显示全部订阅与设置。

### English

* **Fix empty screen after sync restore:** Fixed a rebuild caching issue where subscriptions, settings, and custom brands skipped reading newly restored SQLite files on invalidation and overwrote them with stale pre-sync state. Restored data now appears immediately without restarting the app.

## [2.3.0+83] - 2026-12-15

* **Fix (Mobile WebDAV sync):** Fixed the Android close-then-invalidate race where listening UI reopened unlinked empty SQLite inodes before disk replacement; added consistent upload snapshots around database close/reopen, included `brands.db` in backups, backed up WAL/SHM sidecars atomically, and skipped false timestamp conflict alerts when pulling on a fresh empty install.
* **Feat (Mobile updates):** Enabled Android in-app update downloads with ZIP/APK signature verification, native `FileProvider` APK installer channel (`app.cadenza/apk_installer`) with unknown-sources permission guidance, and iOS release notifications linking to GitHub Releases.
* **Feat (LAN QR-code sync):** Added desktop QR pairing (`qr_flutter` + local `HttpServer` with 128-bit Bearer token, multi-NIC LAN IP selection, 5-minute expiry, and optional WebDAV credential sync) paired with mobile camera scanning (`mobile_scanner` + manual link fallback, VPN proxy bypass via `DIRECT`, handshake summary confirmation, SHA-256 bundle verification, atomic database replacement, and mutual ACK confirmation).

## [2.2.0+82] - 2026-12-14

* **Feat (In-app updates):** Added GitHub Releases update check in Settings → About, Sidebar → About, and post-startup silent check (with "Skip this version"). Setup and MSI installers automatically download with live progress, verify file integrity, and launch the update; portable single-file `.exe` builds detect their distribution marker and guide users to GitHub Releases without auto-downloading.
* **Feat (Currency picker):** Replaced the narrow `DropdownButton` with a Material 3 `MenuAnchor` three-column aligned panel (`symbol | code | zhName`), disabled global `alignedDropdown`, and unified the Windows font chain (`Microsoft YaHei UI` + `Segoe UI` fallback).
* **Fix & Perf:** Guarded `/subscription` routing and empty names, fixed Ledger/WebDAV async busy locks and Analytics missing-rate fallback, fixed calendar/settings/transactions bottom bar and FAB overlaps, prevented `EditableText` and `FixedExtentScrollController` leaks, optimized chart repaints and home/form rebuilds, and added an automated `tool/qa_check.dart` + multi-viewport smoke suite.

## [2.1.2+81] - 2026-12-13

* **Fix (Desktop UI):** Disabled `ReorderableListView`'s overlaid default drag handle and moved the desktop drag handle inline to the right of the price column inside each subscription card, preventing it from overlapping dual-currency prices while keeping long-press reordering on mobile.

## [2.1.1+80] - 2026-12-13

* **Fix (Windows data recovery):** Automatically recovers missing SQLite databases (`-wal`/`-shm` sidecars included) and `shared_preferences.json` from orphaned sibling app-support directories on startup before opening databases, preferring complete data roots and using atomic copy-then-rename without overwriting or deleting existing files.
* **Fix (Ledger FX):** Stores the base currency (`fx_base_currency`, DB schema v3) alongside each transaction's frozen `fx_rate_at_charge` so historical amounts cross-convert accurately after switching the main currency instead of misreading the old base amount.
* **Fix (Reminders):** Evaluates high-value auto-renewal decision reminders using CNY/USD conversion or per-currency fallback thresholds instead of comparing raw numbers across currencies, and offsets desktop sweep toast notification IDs (`10000+`) so they never collide with scheduled reminders (`0..63`).
* **Fix (Rate lookup):** Drops stale out-of-order responses in the live rate lookup sheet so a slower earlier query cannot overwrite a newer selection.
* **Fix (Bill paste):** Recognizes currency codes and Chinese currency names written before the amount (e.g. `USD 20.00`, `人民币 30.00`) while ignoring dates/years, and prevents generic `给...` phrases from being parsed as the merchant name.
* **Chore:** Removed three unused root screenshots, dropped the legacy `flutter_icons` block in `pubspec.yaml` and `changeIcon` target in `Makefile`, and updated `CLAUDE.md` localization/persistence notes.

## [2.1.0+79] - 2026-12-12

* **Feat (Currency names):** Currency pickers and rows show the symbol and the code in every language, plus the Chinese name on a Chinese UI (for example `₺ TRY 土耳其里拉`); other languages show `₺ TRY` only.
* **Feat (Rate lookup):** Settings → Currency → Rate lookup queries the live rate between any two currencies and converts an amount, without changing the rates you store.
* **Feat (Rates):** Changing the main currency fetches the missing rate automatically while auto-fetch is on, and imported or restored subscriptions in a currency without a rate trigger a refresh.
* **Fix:** The exchange rate sheet no longer claims rates are never downloaded when no live sync has happened yet.

## [2.0.0+78] - 2026-12-12

* **Rename:** Subara → Cadenza (月序). The package name, application id (`io.devopen.subzilla` → `app.cadenza`), bundle ids, app group, method channels, WebDAV remote folder (`/Subara` → `/Cadenza`) and platform display names changed. Installs of the old app cannot upgrade in place — export a backup first.
* **Desktop:** Windows installers (single-file exe, MSI, setup.exe) are published with the release. They install for the current user (no admin prompt) and default to `F:\Cadenza`; pick another folder in the installer if you have no F: drive.
* **Feat (Theme):** New installs follow the system light/dark mode. Settings → Theme still offers light, dark and system, and the menu switch flips between light and dark by hand.
* **Feat (Name):** The app name follows the system language: 月序 on any Chinese system (launcher label, window title, in-app name), Cadenza on every other one.
* **Feat (Icon):** New logo — a crescent moon with three rising dots. All fifteen selectable icons, the Windows icon and the in-app logo were redrawn on it.
* **Fix:** Service names in the "New subscription" grid use one font on Windows instead of mixing Segoe UI with Microsoft YaHei.

## [1.3.0+77] - 2026-12-11

* **Feat (Ecosystem):** Expanded built-in brand catalog with mainstream AI & Agent platforms (WorkBuddy, ChatGPT Plus, Claude Pro, Google Gemini, Cursor Pro, DeepSeek, Kimi, Doubao, Coze, Manus, etc.), high-frequency Chinese local services (QQ Music, NetEase Cloud Music, Baidu Netdisk, monthly telecom bills, Bilibili, etc.), and personal VPS providers (BandwagonHost, Vultr, DigitalOcean, Hetzner, Aliyun/Tencent Cloud, etc.), with bilingual alias search and auto-merge for existing users.
* **Feat (Multi-Currency & Live FX):** Added HKD, TWD, SGD, KRW and JPY symbol disambiguation (`JP¥`), automatic key-free live exchange-rate fetching with multi-source fallback, real-time foreign currency conversion preview during entry, dual-layer amount display, and free switching between billing currency and display currency.
* **Feat (Analytics & Reminders):** Added ecosystem distribution (Domestic vs Global AI & VPS vs Other Global), billing currency exposure analysis, category-level aggregation, and 7-day urgent renewal detail chips on Home.
* **Feat (Localization & Desktop):** Added Simplified Chinese (`zh`) localization, Windows desktop SQLite FFI support, Nutstore WebDAV cloud sync, and daily transaction ledger.
* **License:** Relicensed derivative distribution under GNU GPL v3.0 (with upstream MIT attribution retained in `NOTICE`).

## [1.2.0+76] - 2026-12-06

* **Feat:** Subara Wrapped: a year in review of your subscription spending (Dec 1 – Jan 31). Story slides for total spend, top subscriptions, top category, priciest month, new subscriptions, price hikes, cancellations and savings, and your subscription personality, ending with a shareable image. Amounts on the image are hidden unless you turn them on.
* **Feat:** New cat logo, and a choice of app icons (Settings → Appearance → App icon): colours, textures, bold colours and fun versions (Disco, Melting).
* **Build:** Android launches through an activity alias (`.MainActivity`, now pointing at `MainActivityImpl`) so the app icon can change; existing home-screen shortcuts keep working.
* **Feat:** "Paid" button on due-today and overdue reminders of manually paid subscriptions; it opens the app and marks that payment.
* **Feat:** Exact reminder time (Android): an optional setting that lets reminders fire at the chosen minute instead of up to an hour late.
* **Fix:** Turning off "Renews automatically" no longer shows earlier payments as unpaid; charges before that day count as paid.
* **Fix:** Editing a subscription on its detail screen could undo payments marked paid in the meantime.
* **Build:** Adds the Android `SCHEDULE_EXACT_ALARM` permission. Android 14+ asks the user (Settings tile); on Android 12–13 it is usually granted at install, so reminders there become exact without asking.
* **Feat:** Snooze a subscription's reminders for a week or a month.
* **Feat:** Cancelled subscriptions move to an Archive at the bottom of the home list (search still finds them); reordering skips them.
* **Feat:** Add your own categories (and remove them) in the category picker.
* **Fix:** Repeating reminders for a subscription starting more than a cycle later (or snoozed) fired early, because the OS starts a repeat at the next matching day; those now use one-off reminders.
* **Feat:** Restore from backup during onboarding (the link used to say "coming soon"). Backups now also carry the main currency and exchange rates.
* **Feat:** Search and filter the home list by name, category, note and status.
* **Feat:** Export subscriptions as CSV, or as a calendar file (.ics) with a recurring event per subscription.
* **Feat:** Shared subscriptions: set how many people split the cost; totals, budget and the widget use your share.
* **Feat:** Monthly budget with a progress bar and an over-budget warning on the home screen.
* **Feat:** App lock with fingerprint, face or the device screen lock.
* **Feat:** Payment method per subscription (with suggestions) and a spending breakdown by payment method in Analytics.
* **Feat:** Manually paid subscriptions: turn off "Renews automatically" to mark each payment as paid; unpaid ones show as overdue and get a reminder.
* **Build:** Android `MainActivity` is now a `FlutterFragmentActivity` and the app themes use AppCompat (required by `local_auth`); adds the `USE_BIOMETRIC` permission and iOS `NSFaceIDUsageDescription`.

## [1.1.0+75] - 2026-11-17

* **Feat:** Flexible billing cycles: every 2–12 days, weeks, months or years (e.g. every 2 weeks, every 3 months). The Android and iOS home widgets follow them too.
* **Feat:** Choose how early the "due soon" reminder fires (1, 3 or 7 days before) and the reminder time of day (Settings → Notifications).
* **Feat:** Cancelling a subscription records the date, shows how much you've saved since then (detail screen and Analytics), and stops its payment history at that date.
* **Feat:** Save a manage/cancel link per subscription and open it from the detail screen. Only http(s) links are accepted.
* **Feat:** "Next 7 days" card on the home screen with the upcoming payment count and total.
* **Feat:** Per-subscription currency, chosen when adding or on the detail screen, with exchange rates you enter yourself (Settings → Exchange rates; nothing is downloaded). Totals, charts and the home widget convert to the main currency; subscriptions without a rate are listed on the home and analytics screens instead of being silently counted. Changing the main currency asks for its rate so the others can be converted.
* **Feat:** Price history: changing a subscription's price keeps the old one, the detail screen lists price changes (tap one to remove a mistaken entry), and payment history shows the price charged on each date.
* **Fix:** Reminders scheduled at app start could use 12:00 instead of the chosen time if settings loaded after subscriptions.
* **Fix:** Two subscriptions with the same name could break the home list.
* **Fix:** Starting the app on Android on a day with a due subscription logged an unhandled Live Activity error.
* **Build:** Bump Android `targetSdk` from 35 to 36 (Android 16).
* **Fix:** Fix subscription import silently failing on iPhone due to disposed widget state after drawer close.
* **Fix:** Reminders fired at 12:00 UTC instead of local noon; the device timezone is now used.
* **Fix:** Billing dates were computed differently on each screen. Monthly subscriptions from the 29th–31st drifted to the 28th, the calendar hid them in short months, and the home list showed the start date as "Renews". All now use one shared calculation, including the Android home widget.
* **Fix:** Monthly reminders on the 29th–31st and "due tomorrow" reminders for the 1st never fired in some months; they are now scheduled for the next 12 charges.
* **Fix:** Paused and cancelled subscriptions showed on the calendar and in the Live Activity.
* **Fix:** The iOS home widget computed due dates on its own and drifted month-end dates (Jan 31 -> Feb 28 -> Mar 28); it now matches the app.
* **Fix:** More than 32 subscriptions exceeded the iOS limit of 64 pending notifications; the soonest 64 are kept.
* **Fix:** Reminder texts were English only; they now follow the app language.
* **Fix:** Notification permission is asked after onboarding instead of on first launch (and still at launch for users who already finished onboarding).
* **Fix:** The calendar showed amounts in $ regardless of the chosen currency, ignored the app language, and would stop opening after 2030.
* **Fix:** Paused and cancelled subscriptions showed a renewal / next charge date on the home list and detail screen.
* **Fix:** The detail screen's back button wrapped onto two lines in Turkish.
* **Fix:** The detail screen's cost card read "per /mo" ("/ay başına" in Turkish); it now shows the billing cycle.
* **Fix:** Importing a backup or clearing data did not refresh the home widget.
* **Fix:** Daily and weekly costs used different month lengths in totals.
* **Data:** Subscriptions get a stable id (added automatically to existing data and imported backups).
* **Data:** Stored data that can't be read is now kept and backed up instead of being silently replaced by an empty list.

## [1.0.0+73] - 2026-03-11

* **Build:** Bump Flutter to 3.41.4.
* **Build:** Bump `build_runner` from 2.10.4 to 2.12.2.
* **Build:** Bump `file_picker` from 10.3.8 to 10.3.10.

## [1.0.0+68] - 2026-02-24

* **Feat:** Switch to icon-based brand logos for subscription services.
* **Feat:** Add icon field to Brand model and update brand data.
* **Build:** Update Flutter SDK to 3.41.0.
* **Build:** Update Android manifest permissions.
* **Chore:** Drop `MinimumOSVersion` from iOS `AppFrameworkInfo.plist`.

## [1.0.0+62] - 2026-01-20

* **Refactor:** Convert `build.gradle` from Groovy to Kotlin DSL.
* **Refactor:** Improve signing configuration for CI/CD and local builds.
* **Fix:** Add `isShrinkResources = false` for release build compatibility.

## [1.0.0+59] - 2026-01-13

* **Build:** Set up JDK 17 in CI/CD workflow.
* **Build:** Improve APK signing configuration in GitHub Actions.
* **Build:** Simplify APK build command in workflow.

## [1.0.0+57] - 2026-01-06

* **Fix:** Update short description in Turkish localization.

## [1.0.0+55] - 2025-12-30

* **Feat:** Add `.flutter-version` file for consistent Flutter SDK management.
* **Build:** Bump Riverpod ecosystem packages (`riverpod_sqflite`, `riverpod_generator`, `riverpod_annotation`, `flutter_riverpod`, `hooks_riverpod`).
* **Build:** Update Flutter to 3.38.5.

## [1.0.0+3] - 2025-10-15

* **Feat:** Add exact alarm permission handling.
* **Feat:** Integrate `go_router` for navigation and add `RootLayout`.
* **Refactor:** Refactor app bar actions and clean up unused providers.

## [1.0.0+2] - 2025-10-01

* **Feat:** Implement local notification system with scheduling support.
* **Feat:** Improve pie chart rendering and badge styling.
* **Build:** Configure build settings for Android and iOS.
* **Chore:** Update dependencies for notification support.

## [1.0.0+1] - 2025-09-15

* **Feat:** Initial release of Subara.
* **Feat:** Subscription tracking with local SQLite database.
* **Feat:** Visual analytics with interactive spending charts.
* **Feat:** Dark mode and custom theme support.
* **Feat:** Multi-language support (English and Turkish).
* **Feat:** Add/edit/delete subscription management.
* **Feat:** Persistent storage with Riverpod and SQLite.
