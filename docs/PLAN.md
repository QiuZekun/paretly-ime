# Paretly 迭代开发计划（PLAN）

- **关联文档**：[docs/PRD.md](./PRD.md)
- **当前基线**：`0.1.0-beta.58`（`main` 分支 `322bacb`）
- **发布策略**：先小步收口发布首个正式版 **v0.1.0**，再以 **v0.2.0** 专注交付 **皮肤功能（内置精选现代皮肤 + 皮肤导入/导出/管理）**。

---

## 1. 里程碑总览

| 里程碑 | 版本目标 | 核心主题 | 状态 |
| --- | --- | --- | --- |
| **Phase 1–3 & Beta 打磨** | `0.1.0-beta.58` | 鼠须管改名、内置雾凇拼音、原生设置窗、试用框、共存与升级、更新检查、About/Electron 修复（PR #1–#21） | 已完成 |
| **Milestone 1** | **v0.1.0** | 正式版收口：文案与文档对齐、截图补齐、真机验收、发布首个 Stable Release | 待启动（当前优先） |
| **Milestone 2** | **v0.2.0** | 皮肤功能：内置精选现代皮肤 + 皮肤导入/导出/管理 + 毛玻璃圆角渲染打磨 | 规划完成，紧随 M1 |
| **Milestone 3+** | `v0.3.0+` | Backlog 按需评估：可视化皮肤微调、App 默认英文配置 UI、词库在线更新、签名公证等 | 待定 |

---

## 2. Milestone 1：v0.1.0 正式版收口计划

**目标**：在不引入高风险新特性的前提下，消除代码与文档/文案偏差，完成真机回归验收，打下 `v0.1.0` 标签发布首个正式版。

### 任务拆解

#### M1.1 文案与文档对齐（1 个小 PR）
- [ ] **对齐更新主按钮文案**：
  - 将 [resources/Localizable.xcstrings](../resources/Localizable.xcstrings) 中 `"Update Now"` 对应中文从「一键更新 / 一鍵更新」调整为准确反映当前手动安装流程的文案（如「下载更新 / 下載更新」），英文评估保持 `"Download Update"` 或 `"Update Now"`。
  - 同步更新 [sources/ParetlyInterface.swift](../sources/ParetlyInterface.swift) 与 [tests/ParetlyInterfaceTests.swift](../tests/ParetlyInterfaceTests.swift) 中对应的文案断言，确保 CI 单测通过。
- [ ] **同步更新 README.md 与 CHANGELOG.md**：
  - 修正 [README.md](../README.md) 中仍描述「重新部署 + 应用」两按钮与「管理员密码原地安装」的过时段落，对齐为单一「应用并部署」按钮与「下载并校验后在 Finder/Installer 中手动安装」。
  - 整理 [CHANGELOG.md](../CHANGELOG.md) 中 `Unreleased` 与 `v0.1.0` 条目，汇总 beta.1 → beta.58 期间的关键交付作为正式 `v0.1.0` 发布说明。
- [ ] **补齐产品截图**：
  - 在实机截取浅色/深色候选窗与设置窗口截图，放入 `docs/screenshots/`（或合适静态路径）并嵌入 [README.md](../README.md)。

#### M1.2 真机回归验收清单
合并 M1.1 后，基于 `main` 自动产出的最新 `beta-N` 安装包在 macOS 真机执行以下验收：
- [ ] **全新安装 / 原地升级**：双击 `Paretly-unsigned.pkg` 安装，确认无需注销即可在菜单栏选中 Paretly，不出现重复输入源、不弹出额外启用确认。
- [ ] **与鼠须管共存**：若装有鼠须管，菜单栏各自显示独立图标与名称，互不干扰。
- [ ] **设置与试用框**：打开设置（分别从输入法菜单与 `/Applications/Paretly.app`）均能前置且仅 1 个 Dock 图标；顶部试用框打字弹出圆角无方框候选窗；「应用并部署」后试用框继续正常弹候选窗；`⌘Q` 仅关窗不杀输入法。
- [ ] **外部应用兼容性**：在系统原生 App（如备忘录/终端）与 Electron/Chromium App（如 Typora/VS Code/Chrome）中打字，候选窗位置正常、圆角无方形外框。
- [ ] **关于与更新检查**：从输入法菜单与设置菜单栏分别打开「关于 Paretly」，窗口正常居中显示完整版本/构建/commit；手动「检查更新…」反馈清晰，下载流程正常打开 Finder 与 Installer。

#### M1.3 独立 Agent 全面冒烟测试与发布 v0.1.0
- [ ] **独立 Agent 全面冒烟测试（必过门禁）**：在 M1 收口及打 `v0.1.0` 标签前，单独派发一个冒烟测试 Agent，针对代码、CI 构建与单测结果、打包脚本、`Info.plist`、本地化三语 JSON、文档与文案一致性以及历史红线执行全面冒烟检查并出具报告；所有 FAIL 项清零后方可放行。
- [ ] 真机回归验收与 Agent 冒烟报告均通过后，在对应 `main` 提交上打标签 `v0.1.0` 并推送，触发 [.github/workflows/build.yml](../.github/workflows/build.yml) 的 `Publish GitHub Release` 任务（注意不使用 `package/bump_version`）。
- [ ] 核验 GitHub Release 页面：`v0.1.0` 标为 Latest，附件包含 `Paretly-unsigned.pkg` 与 `Paretly-unsigned.pkg.sha256`，下载校验无误。

**M1 退出标准（DoD）**：CI 单测全绿 + 独立 Agent 全面冒烟测试通过 + 真机验收清单 100% 通过 + GitHub Release `v0.1.0` 正式上线。

---

## 3. Milestone 2：v0.2.0 皮肤功能研发计划

**目标**：交付「内置精选现代皮肤」与「皮肤导入 / 导出 / 管理」，拆分为 4 个独立、可验证的迭代切片（建议按 3–4 个 PR 推进，每步均可跑 CI 单测与 beta 真机验证）。

### M2.1 皮肤数据模型、导入解析与受控存储
**目标**：打通底层数据结构与 YAML 持久化，先不改 UI，确保零破坏且 100% 单元测试覆盖。

- [ ] **扩展皮肤模型**（[sources/ParetlyThemeDocument.swift](../sources/ParetlyThemeDocument.swift)）：
  - 为 `ThemeScheme` 增加来源与分类元数据：`source`（`.builtInFeatured` / `.builtInClassic` / `.userImported` / `.userManualYaml`）、可选推荐外观 `suggestedAppearance`、圆角/边框/透明度/毛玻璃等用于预览的样式字段。
- [ ] **实现皮肤包解析与校验器**（新增 `sources/ParetlySkinStore.swift` 或模块化扩展）：
  - 支持解析完整 `preset_color_schemes:` YAML（单套或多套）以及单皮肤简化 YAML。
  - 实施严格校验：文件大小限制（≤ 256 KB）、UTF-8 编码、合法 ID 规范化、必填色值检查、结构化错误提示枚举。
  - 实现冲突检测逻辑：内置 ID 不可覆盖（强制重命名或生成 `_custom` 后缀）；已导入 ID 支持 `.replace` / `.keepBoth` 策略。
- [ ] **实现受控存储与 `paretly.custom.yaml` 同步**：
  - 管理目录：`~/Library/Rime/paretly_skins/<id>.yaml`。
  - 实现受控同步写入 `paretly.custom.yaml` 的 `patch:` 下对应 `preset_color_schemes/<id>/*` 键（确保 librime 立即识别），且严格保留用户手写的其他所有 patch 与注释。
  - 实现单皮肤导出（生成干净标准的 `preset_color_schemes:` YAML）与删除逻辑（含“若当前浅/深色正使用该皮肤则回退至 `native` / `clean_black`”的保护逻辑）。
- [ ] **单元测试**（[tests/ParetlyThemeSettingsTests.swift](../tests/ParetlyThemeSettingsTests.swift) 或新增 `ParetlySkinStoreTests.swift`）：
  - 覆盖合法导入、多皮肤批量导入、单皮肤简化导入、非法 YAML/超大文件拦截、内置 ID 保护、重复 ID 替换与副本、导出后再导入无损往返、删除当前激活皮肤自动回退、不破坏手写 patch。

### M2.2 内置精选现代皮肤套件与毛玻璃圆角渲染对齐
**目标**：提供高颜值精选默认皮肤，并确保毛玻璃（`translucency: true`）在真实候选窗上无任何方形外框瑕疵。

- [ ] **设计并编写内置精选皮肤**（[data/paretly.yaml](../data/paretly.yaml)）：
  - 整理精选皮肤集合：`native`、`clean_white`、`clean_black`，新增 **晴空毛玻璃 / 暮夜毛玻璃**（`paretly_glass_light` / `paretly_glass_dark`）、**微信白 / 微信暗**（`wechat_light` / `wechat_dark`）、**纸墨浅 / 炭黑深**（`paper_light` / `ink_dark`）。
  - 精选皮肤集中在 `preset_color_schemes` 前部定义，经典鼠须管皮肤全部保留在后部以维持向后兼容。
- [ ] **核验并完善毛玻璃圆角渲染**（[sources/SquirrelPanel.swift](../sources/SquirrelPanel.swift)、[sources/SquirrelView.swift](../sources/SquirrelView.swift)）：
  - 验证 `theme.translucency == true` 时 `NSVisualEffectView` 在常规外部应用与设置页试用框两种模式下的圆角裁剪，确保四个角像素透明、无方形背板或系统矩形阴影。
  - 若 `NSVisualEffectView` 的 `maskImage` 比 `layer.mask` 更稳定（macOS AppKit 常见特性），采用圆角 `maskImage` 方案并加像素级单测验证。
- [ ] **升级设置页候选预览还原度**（[sources/ParetlyCandidatePreview.swift](../sources/ParetlyCandidatePreview.swift)）：
  - 让预览卡片正确体现皮肤的 `hilited_corner_radius`、边框色/透明度与毛玻璃效果示意，减少“卡片预览”与“实际打字”观感落差。
- [ ] **单测守卫**：
  - 为全部新增精选皮肤补充 WCAG AA 对比度断言。
  - 在 [tests/ParetlyPanelAndTryFieldTests.swift](../tests/ParetlyPanelAndTryFieldTests.swift) 增加 `translucency == true` 下的圆角透明与无方形外框回归测试。

### M2.3 设置页皮肤管理 UI 与交互
**目标**：在保持 800×760 固定单页清爽体验的前提下，顺滑接入精选分组与导入/导出/删除能力。

- [ ] **模型与状态接入**（[sources/ParetlySettingsWindow.swift](../sources/ParetlySettingsWindow.swift)）：
  - `ParetlySettingsModel` 接入 `ParetlySkinStore`，增加皮肤筛选状态（全部 / 精选 / 自定义）、导入、导出、删除（含激活回退）与状态提示。
- [ ] **设置页 UI 升级**（[sources/ParetlySettingsView.swift](../sources/ParetlySettingsView.swift)）：
  - 皮肤列表头部增加轻量的分组切换（全部 / 精选 / 自定义）与 **「导入皮肤…」** 按钮，支持将 `.yaml` 文件直接拖放至列表区导入。
  - 卡片展示来源标识（如精选/自定义轻标签）与右键菜单：**导出皮肤…**；（仅自定义皮肤）**在访达中显示**、**删除皮肤**。
  - 冲突弹窗与删除确认弹窗遵循原生 macOS Alert 规范，确保通过 `ParetlyWindowActivation` 正确置前，不产生第二个 Dock 图标。
- [ ] **三语本地化与接口测试**：
  - 在 [resources/Localizable.xcstrings](../resources/Localizable.xcstrings) 补齐 `en`、`zh-Hans`、`zh-Hant` 全部新文案。
  - 更新 [tests/ParetlyInterfaceTests.swift](../tests/ParetlyInterfaceTests.swift) 校验新增入口与本地化完整性（不破坏既有单页布局与单 Dock 图标约束）。

### M2.4 集成测试、Agent 全面冒烟、文档更新与 v0.2.0 发布
- [ ] 在 macOS 真机完整测试：精选皮肤逐一套用（浅色/深色系统切换）、毛玻璃皮肤在浅/深壁纸与 Electron App 下的边缘效果、从外部导入社区鼠须管 YAML、导出再导入、删除当前使用皮肤回退、原地升级保留已导入皮肤。
- [ ] 更新 [README.md](../README.md)（补充精选皮肤截图与导入/导出教程）与 [CHANGELOG.md](../CHANGELOG.md)。
- [ ] **独立 Agent 全面冒烟测试（必过门禁）**：在 M2 收口及推送 `v0.2.0` 标签前，单独派发一个冒烟测试 Agent 对皮肤解析/导入/导出/删除回退、毛玻璃圆角渲染、CI 单测与打包产物、历史红线及文档一致性做全面冒烟验收，输出通过报告后方可发布。
- [ ] 推送 `v0.2.0` 标签发布正式 Release。

---

## 4. 风险清单与缓解措施

| 风险 | 影响 | 缓解措施 |
| --- | --- | --- |
| **毛玻璃 `NSVisualEffectView` 在某些 macOS 版本下 `layer.mask` 失效露出方角** | 复发 PR #18/#19 方形外框 bug，破坏颜值口碑 | 优先使用 `NSVisualEffectView.maskImage` 配合圆角位图遮罩，并在单测与真机浅/深壁纸下双向验证 |
| **受控同步自定义皮肤到 `paretly.custom.yaml` 时误伤用户手写配置** | 用户已有 `app_options` 或手写方案补丁丢失 | 所有写入必须通过 `ParetlyThemeDocument` 保注释差异更新，保留 `.bak` 首次备份，并为混合手写配置编写专门单测 |
| **社区鼠须管 YAML 写法五花八门（缩进、注释、0x 颜色格式、无根节点）** | 导入失败率高，挫伤体验 | M2.1 解析器显式兼容 `preset_color_schemes` 多套/单套及裸字段格式，容错忽略未知扩展键并给出明确报错原因 |
| **弹窗（NSOpenPanel / NSSavePanel / 删除确认）打乱窗口激活态或试用框候选窗层级** | 设置窗掉到后台或候选窗残留 | 弹窗前结束试用框编辑（`ParetlyTryTyping.shared.end()`），所有 Alert 复用现有窗口激活管理 |
| **项目既有单测包含源码静态断言** | 改按钮文案或重构视图易误触现有测试失败 | 修改 `ParetlyInterface.swift`、`ParetlySettingsView.swift`、`Localizable.xcstrings` 时同步检查 `tests/` 全部 5 个测试文件 |

---

## 5. 开发与发布工作流规范

1. **小步 PR**：每个子任务独立分支提 PR，必须通过 CI `macOS unsigned pkg`（含 `ParetlyThemeSettings` 单元测试 + universal pkg 检查 + `inspect-icns.py`）。
2. **Beta 真机验证**：合并入 `main` 后，等待 CI 自动发布 `beta-<run_number>` 预发布包，在本地 macOS 覆盖安装做真机验证。
3. **Milestone 与 Release 前独立 Agent 全面冒烟测试（必过门禁）**：
   - 在**每个 Milestone 收口合并前**以及**每次推送 `v*` 正式 Release 标签前**，必须单独派发一个独立的冒烟测试 Agent，独立审阅代码/CI/产物/配置/本地化/文档与历史红线清单，并给出结构化 **PASS / FAIL / BLOCKED** 冒烟报告。
   - 存在任何未解决的 FAIL 项时，不得关闭 Milestone 或发布正式 Release。
4. **正式发布**：Milestone 验收与冒烟测试全部通过后，在目标 commit 上推送 `vX.Y.Z` 标签触发正式 Release（禁止使用遗留脚本 `package/bump_version`）。
