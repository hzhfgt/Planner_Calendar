# 把「拾光计划」装到自己的 iPhone

这是独立安装的 iOS App，支持 iOS 16 及以上。界面和计划逻辑随 App 一起安装，第一次打开即可离线使用，不需要启动电脑或服务器。

## 第一次安装

1. 在 Mac 上用 Xcode 打开同目录下的 `Planner.xcodeproj`。
2. 用数据线连接并解锁 iPhone，按提示信任这台 Mac。Xcode 顶部的运行设备选你的 iPhone，而不是模拟器。
3. 在 **Xcode → Settings → Apple Accounts** 登录你的 Apple 账户。在左侧点蓝色的 **Planner** 工程，分别选 **TARGETS → Planner** 和 **PlannerWidget → Signing & Capabilities**，保留自动签名，并在 **Team** 选同一个自己的团队。没有付费会员也可以选 **Personal Team**。两个 target 的 **App Groups** 都应勾选同一个组，默认是 `group.com.personal.shiguangplanner`。
4. 按 **⌘R** 安装并启动。如果手机提示需要开发者模式，在 **设置 → 隐私与安全性 → 开发者模式** 打开，按提示重启并确认，再按一次 **⌘R**。完成后断开数据线，就能从主屏幕打开「拾光计划」。

如果首次安装提示标识符已被使用，修改 `PlannerShared.xcconfig` 中的 `PLANNER_BUNDLE_IDENTIFIER` 为自己独有的值，App、小组件和 App Group 会一起跟随。若 App Group 提示需要注册，在两个 target 的 App Groups 中配置这个相同的组，再运行。以后更新请保留旧 App 的标识符和 Team，不要先删除旧 App；如果以前在签名面板自定义过 App 标识符，请把同一个值填入 `PLANNER_BUNDLE_IDENTIFIER`，避免小组件标识符与 App 不匹配。如果 Xcode 报缺少 iOS 平台组件，按它的 **Get** 提示安装；若提示不支持手机的系统版本，先将 Xcode 更新到支持该版本的版本。

**免费签名不是永久安装。** Personal Team 的描述文件自签发起 7 天过期，到期后连接同一台 Mac，在同一个工程中再按 **⌘R** 即可。详见 [Apple 个人团队说明](https://developer.apple.com/help/account/basics/about-your-developer-account) 和 [开发者模式说明](https://developer.apple.com/documentation/xcode/enabling-developer-mode-on-a-device)。

## 全量打包备份与合并导入

手机 App 在 **规划 → 更多 → 数据备份与恢复** 以及 **健康 → 右上角设置 → 数据备份与恢复** 均提供统一的全量数据备份入口：

- **一键全量导出（ZIP）**：打包导出 `shiguang-backup-YYYY-MM-DD.zip`，内含 `manifest.json`、规划全量数据（`planner-v1.json`）、健康全量数据（`health-v1.json`）以及全部餐食照片（`health-photos/*.jpg`）。OpenRouter API Key 保存在系统钥匙串中，不随备份导出。
- **智能合并导入（ZIP / 旧版 JSON）**：导入前自动校验并展示将新增/更新的条目与照片数量，确认后执行**无损合并**（不删除或覆盖本地已有数据）：
  - 规划数据按 ID 去重补充半年目标、周目标、每日焦点、待办与周期习惯，自动合并跨设备同日习惯记录，并立即同步桌面小组件。
  - 健康数据按日期（取较新 `updatedAt`）合并体重、按 ID 补充饮食记录、按每日较大值合并步数缓存，并自动恢复本地缺失的餐食照片。
  - 向下兼容旧版电脑/手机导出的单文件 `planner-*.json` 和 `health-*.json`，均按合并模式导入。

手机数据保存在 App 自己的文件夹中，与 Safari 和电脑版分开，不会自动同步。删除 App 前请先使用 **全量备份导出** 把 `.zip` 存到“文件”或电脑等 App 以外的位置。

## 健康管理模块

手机 App 底部提供 **规划 / 健康** 双 Tab 切换。健康模块的数据独立存储在 App 目录的 `health-v1.json` 与 `health-photos/` 中，不影响原有规划数据与桌面小组件，并与规划数据一起纳入统一的一键全量打包备份与合并导入。

- **两个核心操作**：点击「记体重」输入当日体重（kg），点击「记一餐」拍摄或选择餐食照片和/或输入文字描述，由 AI 估算热量；其余统计、趋势图（7 天 / 30 天 / 90 天 / 全部）与近 7 日热量概览在「健康趋势」查看。
- **步数来源（Apple 健康 / HealthKit）**：点步数或设置页的授权按钮后会请求读取「健康」App 中的步数，按最新体重自动换算步数消耗，并与每日卡路里上限、当日饮食摄入共同计算当日剩余卡路里。请在 Xcode 的 **TARGETS → Planner → Signing & Capabilities** 确认已勾选 **HealthKit**（需要支持的 Apple 开发者账号签名）。
- **AI 热量识别（OpenRouter）**：在健康页右上角「设置 → 饮食识别」中填写 OpenRouter API Key（保存于系统钥匙串，不随 JSON 导出）；模型列表会从 OpenRouter 自动拉取，支持按名称/ID 搜索与筛选图片识别模型，并支持配置 `Thinking Effort`（默认 / 关闭 / 极低 / 低 / 中 / 高）和一键测试连接。
- **照片识别自动回退**：保留已选的首选模型（例如 Gemini 4 Neon）。遇到地区不可用、短暂网络故障、模型限流或结果不完整时，依次尝试 GPT-6.2 Sol、Qwen4 Max，跳过重复模型。各模型收到相同的照片与补充说明，通过同一套热量、营养和食物明细校验后即停止。餐食详情中可查看识别模型。估算受照片、份量和模型影响，不同模型的结果可能有差异。
- 自动切换默认开启，可在「设置 → 饮食识别」关闭。切换会通过 OpenRouter 再次发送照片及说明，可能产生额外费用。纯文字识别和连接测试只使用首选模型。API Key 无效、余额不足或网络持续无法连接 OpenRouter 时，需要先解决相应问题。

## 规划与近期待办

首页依次显示今日焦点、本周目标和时间进度、今日例行、近期待办。轻点标题打开相应页面。周规划只看本周；从右上角「更多 → 周全景与复盘」进入任意周，返回时保留浏览月份。跨月、跨半年和跨年周按周四归属，周全景和周详情都只读展示对应半年目标。半年目标在「更多 → 半年目标」维护。

轻点首页居中显示的「今日焦点」，可直接填写、从本周目标快速填入，或切换到「近期待办」「长期待办」选一条移入。也可以在待办详情中选择「移入今日焦点」。移入会从原清单移除这条待办；若今天已有不同的焦点，会先询问是否替换。从本周目标填入则保留原目标。

底部输入栏通过回车或提交按钮添加，选择长期只影响本次添加。按住清单项拖动可排序，详情列表也可拖动手柄。近期和长期可互转；周规划中可从长期待办多选移入周目标，也可将目标移回长期。

- **近期**：自添加、转入或取回的时刻起保留 168 小时，跨周不重置，编辑和排序不续期。最后 48 小时文字变淡。到期后可在「待办历史 → 已淡出」找回。
- **长期**：没有期限。两类待办完成后可立即撤销，也可从「待办历史 → 已完成」取回。
- **例行**：在「管理例行」设置重复方式与间隔阶段。「跳过今天」只处理当日记录；「停止重复」保留已有记录。可在「往日例行」按周查看、按日补记。
- **小组件**：原「本周待办」沿用原标识符和深链，升级后打开 App 一次，清单与「近期待办」同步。中号显示前 3 项，大号前 4 项。刷新由 iOS 调度，可能略有延迟。

## 原数据兼容

升级前建议导出一份完整 ZIP。请覆盖安装，保持签名、Bundle ID 与 App Group 不变，勿卸载旧 App。首次升级先校验，再在 Application Support 中保留原始文件的独立副本 `planner-v1.pre-rolling.json`，不会用后续保存覆盖该副本。读取、校验或备份失败不会以空白规划覆盖原文件。

继续使用 `planner-v1.json` 和原有周分组，新增可选的近期起始时间、完成时间及跨周排序。旧周待办没有准确添加时间：本周未完成项从升级或合并导入时起保留 168 小时，往周未完成项收进「已淡出」，原已完成项收进「已完成」，未来周未完成项从对应周一开始。原长期待办、周目标、半年目标、每日焦点和例行记录继续沿用。旧版 JSON 和 ZIP 均支持合并导入；新版导出的 ZIP 同时保存时限和顺序。

## 上下滑动的目标卡片

1. 更新安装 App 后先打开一次，原有计划会自动同步给小组件，无需重新填写。
2. 长按 iPhone 主屏幕空白处，选择 **编辑 → 添加小组件**（旧版 iOS 是左上角 **＋**），搜索 **拾光计划**。
3. 分别添加 **今日目标、本周目标、半年目标**，三个都选择**相同尺寸**（中号或大号）。旧版已添加的“目标一览”会变成“今日目标”，不需要重复添加。
4. 长按桌面进入编辑，把三个小组件拖到彼此上面，组成一个堆叠。
5. 长按堆叠 → **编辑叠放 / 编辑堆叠**，从上到下排成 **今日 → 本周 → 半年**，关闭 **智能轮换** 和 **小组件建议**，这样不会自动换页或插入其他卡片。

完成后回到今日卡片，向上滑动即可依次查看本周、半年，向下滑动可以返回。这里使用的是 iOS 原生的小组件堆叠，不是在单个 WidgetKit 视图里模拟滑动；**首次叠放和排序需要在手机上完成，App 不能替你自动摆放桌面**。操作可参考 [Apple 小组件堆叠说明](https://support.apple.com/zh-cn/118610)。

每张卡片只显示对应周期的目标。今日卡片突出“今天最重要的事”；本周和半年卡片均显示逐项勾选的完成状态，中号显示前 3 项，大号显示前 4 项。超出部分会标注“另有 N 项”，长文字会截断，点击卡片可打开 App。当天尚未填写时显示空状态，不会沿用昨天的内容。

本周和半年卡片底部的进度条表示**时间已经过去的比例**，不是目标完成比例；旁边另列已完成项数。按设备当地时区计算：一周从周一零点到下周一零点，半年从 1 月 1 日到 7 月 1 日，或从 7 月 1 日到次年 1 月 1 日。使用实际时间长度，兼容闰年与夏令时，百分比向下取整。App 内也显示相同口径的时间进度条。

半年计划已改为完成清单，不再显示每项的百分比或滑杆。在 App 中点目标前的勾选框完成或取消，点名称仍可编辑名称、备注和完成状态，小组件同步显示勾选及划线。兼容旧备份：原来的 100% 视为已完成，其余视为未完成；没有主动切换完成状态时保留原始数值，主动勾选或取消后保存为 100 或 0，不删除原计划。

三张卡片统一使用本地山湖背景图片，叠加半透明浅色或深色遮罩，文字保持独立清晰，不需要联网加载图片。系统开启“降低透明度”时使用纯色背景；“增强对比度”会进一步弱化背景。背景素材在 `PlannerWidget/Assets.xcassets/GoalBackdrop.imageset/GoalBackdrop.png`，使用内置图片生成工具生成，完整提示词记录在 [WidgetBackground.json](Artwork/WidgetBackground.json)。图片必须编译进小组件的 Asset Catalog，不能只复制一个同名 PNG 到安装包。

小组件使用当前日期，而不是 App 中正在浏览的历史周或半年。App 保存、勾选、删除目标或确认导入后会写入共享快照并请求刷新；时间线预先安排未来 24 小时的整点内容，并保留未来七天的午夜内容作为兜底，每天请求补充时间线。时间进度按小时更新，跨日、跨周和跨半年不需要先打开 App。实际刷新时间由 iOS 调度，可能略有延迟，详见 [Apple WidgetKit 刷新说明](https://developer.apple.com/documentation/widgetkit/keeping-a-widget-up-to-date)。

周目标、半年目标、待办及「最重要的事」在输入停顿后自动保存。半年目标需有名称，点「取消」会撤销本次弹窗内的修改。进入后台时，App 会先等待输入保存及共享快照写入，再请求更新小组件。中文输入法未确认的候选字不会提前保存。

主数据仍保存在原来的 App 文件中，小组件只读共享副本，不会修改计划。重启手机后需要先解锁一次才能读取受保护的共享文件。如果一直显示“共享数据不可用”，检查两个 target 是否使用相同的 Team 和 App Group，重新安装更新后打开 App 一次。

## 本地验证

在 Mac 上离线模拟照片识别的地区限制、断网、限流、结果校验、自动切换与取消，不需要 API Key，也不会上传照片：

```sh
swiftc ios/Planner/Health/HealthModels.swift ios/Planner/Health/MealAIService.swift tests/meal-ai.swift -o /tmp/planner-meal-ai
/tmp/planner-meal-ai
```

在 Xcode 顶部选 **Planner** 和专用测试模拟器，按 **⌘R** 打开 App。新版原生界面测试请在 Test Navigator 中单独运行名称以 `testNative` 开头的用例；测试会创建及清理临时待办和目标，不要在有个人数据的设备上运行。旧 Web 界面的测试不适用于新版导航。

在项目根目录运行 `npm test` 验证共享逻辑。没有连接手机或设置签名时也可以验证真机目标的编译：

```sh
xcodebuild -project ios/Planner.xcodeproj -target Planner -configuration Debug -sdk iphoneos CODE_SIGNING_ALLOWED=NO SYMROOT=/tmp/PlannerBuild/Products OBJROOT=/tmp/PlannerBuild/Intermediates build
```

在 Mac 上可以用系统 WebKit 加载这个构建产物，并用临时目录测试手机宽度布局、添加待办、文件保存、备份读写及重新打开。这不替代真机上的签名、软键盘和系统文件选择器测试。

```sh
swiftc ios/Shared/PlannerWidgetData.swift ios/Planner/PlannerFiles.swift tests/phone-webkit.swift -o /tmp/planner-webkit-test
/tmp/planner-webkit-test /tmp/PlannerBuild/Products/Debug-iphoneos/Planner.app/app/index.html
```

小组件的数据测试覆盖旧数据首次同步、写入和导入、删除清空、共享写入失败重试、时区、夏令时、ISO 跨年周和半年边界；所有写入均在临时目录中：

```sh
swiftc ios/Shared/PlannerWidgetData.swift ios/Planner/PlannerFiles.swift tests/widget-data.swift -o /tmp/planner-widget-data-tests
/tmp/planner-widget-data-tests
```

在 Mac 上生成四类卡片在中号、大号、长文字、空状态、错误状态和深色外观下的 32 张 SwiftUI 离屏截图，同时检查图片加载及文字非空：

```sh
swiftc ios/Shared/PlannerWidgetData.swift ios/PlannerWidget/PlannerWidgetView.swift tests/widget-render.swift -o /tmp/planner-widget-render
/tmp/planner-widget-render /tmp/planner-widget-previews
```

离屏渲染检查源图片和布局；`tests/widget-assets.test.cjs` 检查图片集及 Xcode 资源归属。设置 `PLANNER_WIDGET_BUNDLE` 为构建产物中的 `Planner.app/PlugIns/PlannerWidget.appex` 后运行该测试，还会检查实际编译的 `Assets.car`，避免“离屏有图、桌面无图”的问题。

离屏截图不替代 iPhone 主屏幕测试。真机验收：将三个同尺寸目标小组件叠放并关闭智能轮换及建议，确认向上滑动按今日、本周、半年切换；修改三类目标并返回桌面，核对内容和进度；退出 App 后再次查看；再用导入或删除验证旧内容已清除。另添加近期待办卡片，在 App 内新增和拖动待办后回到桌面检查顺序。更新后一次保存会请求刷新所有卡片，而不只刷新当前显示的那张。

原生界面回归：`testNativePlannerRoutes` 验证周规划、周全景、半年目标、待办历史和健康趋势的进入与返回。`testNativeCaptureAndPromote` 覆盖长期待办、周目标、近期待办之间的转换和重启后的保留。`testNativeMoveTodosToFocus` 在今日焦点为空时验证两类待办移入、取消替换和重启后的保留。`testNativeDragAndRestore` 验证直接拖动、完成和取回。`tests/planner-native-data.swift` 验证原始文件留存、旧记录迁移、跨周和夏令时的时效、历史取回、长短期转换、批量移入周目标以及小组件排序。`tests/backup-archive.swift` 验证新旧格式导入合并与幂等性。

### 模拟器堆叠回归

`testInstalledGoalWidgetStack` 已在 iPhone 17 Pro / iOS 26.1 模拟器通过原生手势测试。它实际向上切换 **今日 → 本周 → 半年**，再向下返回；使用 Vision 识别小组件截图中的标题，而不是只检查手势调用成功。还会终止 App 后查看卡片、新增一个临时周目标验证同步、删除这个目标并确认桌面不再显示，保存截图到测试结果。

该测试还会修改临时周目标和当天目标，不按回车直接回桌面，核对小组件是否显示新内容；保存半年目标后立即返回桌面并终止 App，核对内容仍然正确。测试结束恢复原今日目标并删除临时周、半年目标，保留十张截图。

该测试默认跳过，避免普通界面测试依赖桌面布局。运行前在测试模拟器准备一个三卡堆叠，按上述顺序排列并关闭智能轮换及建议；当前周和半年已有目标均不超过两项，保证新增测试目标不会被中号卡片截断。模拟器需使用英文系统界面，测试不会替换原有计划。指定模拟器 UUID 并显式启用：

```sh
TEST_RUNNER_PLANNER_WIDGET_STACK_TEST=1 xcodebuild \
  -project ios/Planner.xcodeproj -scheme Planner \
  -destination 'platform=iOS Simulator,id=你的模拟器UUID' \
  -parallel-testing-enabled NO \
  -only-testing:PlannerUITests/PlannerUITests/testInstalledGoalWidgetStack test
```

首次叠放时应先进入主屏幕编辑模式，再按住卡片拖动并在目标上稍停；已有堆叠也可通过 **编辑堆叠 → ＋** 直接加入第三张卡片。测试使用 XCTest 的原生触摸手势，不依赖 Mac 鼠标拖动对模拟器的转发。
