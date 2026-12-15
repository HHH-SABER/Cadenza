# 月序（Cadenza）主动式质量保障机制

为避免弹窗截断、字体割裂、布局溢出、交互死锁和性能退化等同类隐患反复依赖人工截图排查，项目建立了一套**四层自动化质量防线**，在本地开发、PR 提交与构建发版全流程中自动拦截风险。

---

## 一、四层质量防线总览

| 防线层级 | 执行载体 | 核心拦截目标 | 失败处理方式 |
| :--- | :--- | :--- | :--- |
| **L1 · 静态反模式扫描** | `tool/qa_check.dart` + `tool/qa_baseline.json` | 窄下拉菜单、`alignedDropdown: true`、局部硬编码 `fontFamily`、锁死 `TextScaler`、不安全 `.name[0]`、`PieChart` 动态 `hashCode` key、新增无 `tooltip` 图标按钮、新增宽泛 `ref.watch` | **零容忍规则立即失败**；存量基线规则超过基线计数立即阻断 |
| **L2 · 严格静态分析** | `analysis_options*.yaml` + `flutter analyze --no-pub --fatal-infos --fatal-warnings` | 类型不安全（`strict-casts/inference/raw-types`）、未使用导入/声明、错误 `await`、格式与规范 lint | 任意 `info / warning / error` 均判定失败（0 issues 门禁） |
| **L3 · 自动化多视口与无障碍冒烟测试** | `test/smoke/core_screens_qa_test.dart` + 全量 `test/` | 5 大主界面 + 2 个高频表单弹窗在窄屏 `360dp + 1.3×` 字体缩放与 `1280×800` 桌面端、中文亮/暗主题下的 `RenderFlex` 溢出、异常崩溃与交互语义 | 任意 `FlutterError` / 布局溢出 / 断言失败立即阻断 |
| **L4 · CI 门禁与本地一键脚本** | `.github/workflows/lint.yaml` + `Makefile` (`make qa`) | 保证每次 Push / Pull Request 自动跑完 L1 + L2 + L3 全套校验 | GitHub Actions 标红禁止合并 |

---

## 二、反模式静态扫描规则（`tool/qa_check.dart`）

### 1. 零容忍规则（新增即阻断）
- `UI_ALIGNED_DROPDOWN`：禁止在主题中启用 `alignedDropdown: true`（防止 `DropdownButton` 弹出宽度被按钮宽度锁死）。
- `UI_NARROW_DROPDOWN`：所有 `DropdownButton<T>` / `DropdownButtonFormField<T>` 必须显式配置 `isExpanded: true` 或 `menuWidth:`。
- `UI_RAW_FONT_FAMILY`：除全局主题模块 `lib/utils/app_theme.dart` 与 `lib/providers/theme_provider.dart` 外，禁止在业务页面/组件内散写 `fontFamily:`，保证 Windows `Microsoft YaHei UI` + `['Segoe UI', 'Microsoft YaHei']` 回退链不被破坏。
- `A11Y_TEXT_SCALER_LOCK`：禁止在普通 UI 中使用 `TextScaler.noScaling` 屏蔽系统字体缩放（仅固定像素海报绘制等场景可通过显式注释 `// qa-ignore: A11Y_TEXT_SCALER_LOCK` 豁免）。
- `UI_UNSAFE_STRING_INDEX_ZERO`：禁止直接写 `.name[0]`，须复用 `SubLeadingIcon` 或安全空串/Rune 处理。
- `PERF_PIE_HASHCODE_KEY`：禁止在 `PieChart` 等图表上使用 `ValueKey(...hashCode)` 导致父重建时销毁重挂载。

### 2. 基线防回归规则（只减不增）
记录于 `tool/qa_baseline.json`（禁止通过随意拔高基线绕过检查；修复存量后可运行 `--update-baseline` 收窄基线）：
- `A11Y_ICON_TOOLTIP`：拦截缺失 `tooltip:` 参数的 `IconButton(...)`。
- `PERF_BROAD_REF_WATCH`：拦截在 Widget 中直接整对象监听 `settingsControllerProvider` / `subsControllerProvider` / `transactionsControllerProvider` / `exchangeRateSyncProvider` 而未使用 `.select(...)` 的写法。

---

## 三、日常开发使用方式

### 1. 本地一键全检（推荐每次提交前运行）
在 `Cadenza/` 目录下执行：
```bash
dart run tool/qa_check.dart
```
说明：该命令会自动依次执行 **L1 反模式扫描 → L2 `flutter analyze --fatal-infos --fatal-warnings` → L3 全量 `flutter test --no-pub`**，并在执行测试子进程时自动清空代理变量与设置 `NO_PROXY=127.0.0.1,localhost`，防止 Windows 本地代理拦截 `flutter_tester` 回环端口。

### 2. 常用子命令
- **快速仅跑反模式扫描与静态分析**（跳过耗时单测）：
  ```bash
  dart run tool/qa_check.dart --skip-tests
  ```
- **仅修复存量基线后收敛基线文件**：
  ```bash
  dart run tool/qa_check.dart --update-baseline --skip-tests
  ```
- **通过 Makefile 运行**：
  ```bash
  make qa
  ```

### 3. 新增页面或弹窗的测试接入规范
每当新增一级页面、BottomSheet 或高复杂卡片组件，须同步加入 `test/smoke/core_screens_qa_test.dart` 的 `targets` 清单，自动接受「360dp 窄屏 + 1.3× 中文缩放 + 亮暗主题」与「1280×800 桌面端 + 暗/亮主题」双矩阵零溢出验证。
