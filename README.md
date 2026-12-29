# 拾光计划

面向 iPhone 的原生 SwiftUI 应用，支持 iOS 16 及以上。包含每日焦点、周与半年目标、例行和待办、健康记录及主屏幕小组件。数据保存在本机。

用 Xcode 打开 [Planner.xcodeproj](ios/Planner.xcodeproj)，选择 `Planner` 方案和 iPhone 或模拟器。真机签名、覆盖安装和数据恢复见 [安装与使用说明](ios/README.md)。

## 代码结构

- [Planner](ios/Planner)：应用入口、主题、规划、健康及备份。
- [PlannerWidget](ios/PlannerWidget)：WidgetKit 小组件。
- [Shared](ios/Shared)：应用与小组件共用的数据定义和山景图片集。

在装有 Xcode 的 Mac 上从仓库根目录运行 `./tests/run.sh`，检查数据逻辑、备份、图片资源和小组件渲染。界面测试请使用专用模拟器，见 [本地验证](ios/README.md#本地验证)。
