import SwiftUI
import WidgetKit

struct PlannerEntry: TimelineEntry {
    let date: Date
    let summary: PlannerWidgetSummary
    var message: String? = nil
}

struct PlannerTimelineProvider: TimelineProvider {
    func placeholder(in context: Context) -> PlannerEntry { example() }

    func getSnapshot(in context: Context, completion: @escaping (PlannerEntry) -> Void) {
        completion(context.isPreview ? example() : entries(from: Date())[0])
    }

    func getTimeline(in context: Context, completion: @escaping (Timeline<PlannerEntry>) -> Void) {
        let now = Date()
        let entries = entries(from: now)
        completion(Timeline(entries: entries, policy: .after(now.addingTimeInterval(24 * 60 * 60))))
    }

    private func example() -> PlannerEntry {
        let now = Date()
        return PlannerEntry(date: now, summary: PlannerWidgetData.example(at: now).summary(at: now))
    }

    private func entries(from now: Date) -> [PlannerEntry] {
        var data = PlannerWidgetData.empty
        var message: String?
        if let directory = PlannerWidgetStore.directory {
            do { data = try PlannerWidgetStore.read(from: directory) }
            catch let error as CocoaError where error.code == .fileReadNoSuchFile {
                message = "打开拾光计划，同步你的计划"
            } catch {
                message = "暂时无法读取计划，请打开拾光计划重试"
            }
        } else {
            message = "共享数据不可用，请检查 App Groups 配置"
        }
        return PlannerWidgetData.timelineDates(from: now).map {
            PlannerEntry(date: $0, summary: data.summary(at: $0), message: message)
        }
    }
}

@main
struct PlannerWidgets: WidgetBundle {
    var body: some Widget {
        TodayGoalsWidget()
        WeekGoalsWidget()
        HalfGoalsWidget()
        WeekTodosWidget()
    }
}

struct TodayGoalsWidget: Widget {
    var body: some WidgetConfiguration { goalConfiguration(for: .today) }
}

struct WeekGoalsWidget: Widget {
    var body: some WidgetConfiguration { goalConfiguration(for: .week) }
}

struct HalfGoalsWidget: Widget {
    var body: some WidgetConfiguration { goalConfiguration(for: .half) }
}

struct WeekTodosWidget: Widget {
    var body: some WidgetConfiguration { goalConfiguration(for: .todos) }
}

@MainActor
private func goalConfiguration(for period: PlannerWidgetPeriod) -> some WidgetConfiguration {
    StaticConfiguration(kind: period.rawValue, provider: PlannerTimelineProvider()) { entry in
        PlannerWidgetView(summary: entry.summary, message: entry.message, period: period)
            .widgetURL(period == .todos ? PlannerLink.currentWeekTodos : nil)
    }
    .configurationDisplayName(period.title)
    .description(period == .todos ? "本周待办与 App 内排序一致。" : "可将今日、本周、半年三个同尺寸小组件叠放，上下滑动切换。")
    .supportedFamilies([.systemMedium, .systemLarge])
    .contentMarginsDisabled()
}
