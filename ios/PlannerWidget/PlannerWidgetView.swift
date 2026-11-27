import SwiftUI
import WidgetKit

struct PlannerWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let summary: PlannerWidgetSummary
    var message: String? = nil
    let period: PlannerWidgetPeriod

    var body: some View {
        if #available(iOS 17.0, macOS 14.0, *) {
            content.containerBackground(for: .widget) { PlannerWidgetBackground() }
        } else {
            content.background { PlannerWidgetBackground() }
        }
    }

    private var content: some View {
        PlannerWidgetContent(summary: summary, message: message, period: period, large: family == .systemLarge)
            .padding(16)
    }
}

struct PlannerWidgetBackground: View {
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency
    @Environment(\.colorSchemeContrast) private var contrast
    var image = Image("GoalBackdrop")

    var body: some View {
        GeometryReader { geometry in
            image.resizable().scaledToFill()
                .frame(width: geometry.size.width, height: geometry.size.height, alignment: .bottomTrailing)
                .clipped()
                .overlay {
                    (colorScheme == .dark ? Color.black : Color.white)
                        .opacity(reduceTransparency ? 1 : contrast == .increased ? 0.94 : 0.78)
                }
        }
        .accessibilityHidden(true)
    }
}

struct PlannerWidgetContent: View {
    @Environment(\.colorScheme) private var colorScheme
    let summary: PlannerWidgetSummary
    var message: String? = nil
    let period: PlannerWidgetPeriod
    let large: Bool

    private var accent: Color {
        switch period {
        case .today:
            return colorScheme == .dark ? Color(red: 0.49, green: 0.79, blue: 0.65) : Color(red: 0.13, green: 0.35, blue: 0.27)
        case .week:
            return colorScheme == .dark ? Color(red: 0.56, green: 0.75, blue: 1.0) : Color(red: 0.15, green: 0.29, blue: 0.52)
        case .half:
            return colorScheme == .dark ? Color(red: 0.90, green: 0.70, blue: 0.48) : Color(red: 0.50, green: 0.25, blue: 0.12)
        case .todos:
            return colorScheme == .dark ? Color(red: 0.48, green: 0.82, blue: 0.81) : Color(red: 0.10, green: 0.36, blue: 0.38)
        }
    }

    private var secondaryText: Color { Color(white: colorScheme == .dark ? 0.76 : 0.30) }

    private var symbol: String {
        switch period {
        case .today: return "sun.max"
        case .week: return "calendar"
        case .half: return "scope"
        case .todos: return "checklist"
        }
    }

    private var limit: Int { period.visibleLimit(large: large) }
    private var emptyMessage: String? {
        switch period {
        case .today: return summary.today.isEmpty ? "今天还没有安排" : nil
        case .week: return summary.week.isEmpty ? "本周暂无目标" : nil
        case .half: return summary.half.isEmpty ? "本半年暂无目标" : nil
        case .todos: return summary.todos.isEmpty ? "本周暂无待办" : nil
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: large ? 12 : 6) {
            HStack(spacing: 8) {
                Label(period.title, systemImage: symbol)
                    .font(.system(size: large ? 16 : 14, weight: .semibold))
                    .foregroundStyle(accent).fixedSize()
                Spacer(minLength: 0)
                Text(period == .half ? summary.halfLabel : summary.dateLabel)
                    .font(.system(size: 11)).foregroundStyle(secondaryText).lineLimit(1)
            }
            .fixedSize(horizontal: false, vertical: true)
            if let text = message ?? emptyMessage {
                Text(text).font(.system(size: large ? 18 : 15, weight: .medium))
                    .foregroundStyle(secondaryText).lineLimit(3)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
            } else {
                switch period {
                case .today: today
                case .week: week
                case .half: half
                case .todos: todos
                }
                Spacer(minLength: 0)
            }
            footer
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .foregroundStyle(.primary)
        .dynamicTypeSize(...DynamicTypeSize.large)
    }

    private var today: some View {
        Text(String(summary.today.prefix(400)))
            .font(.system(size: large ? 24 : 20, weight: .medium))
            .lineSpacing(large ? 4 : 2)
            .lineLimit(large ? 8 : 3)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
    }

    private var week: some View {
        VStack(alignment: .leading, spacing: large ? 10 : 4) {
            ForEach(summary.week.prefix(limit)) { task in
                goalRow(task.text, done: task.done)
            }
        }
    }

    private var half: some View {
        VStack(alignment: .leading, spacing: large ? 10 : 4) {
            ForEach(summary.half.prefix(limit)) { goal in
                goalRow(goal.title, done: goal.done)
            }
        }
    }

    private var todos: some View {
        VStack(alignment: .leading, spacing: large ? 10 : 4) {
            ForEach(summary.todos.prefix(limit)) { task in
                goalRow(task.text, done: task.done)
            }
        }
    }

    private func goalRow(_ text: String, done: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Image(systemName: done ? "checkmark.circle.fill" : "circle")
                .font(.system(size: large ? 13 : 11))
                .foregroundStyle(done ? accent : secondaryText)
                .accessibilityLabel(done ? "已完成" : "未完成")
            Text(String(text.prefix(180))).strikethrough(done)
                .foregroundStyle(done ? secondaryText : .primary)
                .lineLimit(large ? 2 : 1)
                .frame(maxWidth: .infinity, alignment: .leading)
        }
        .font(.system(size: large ? 15 : 13))
        .accessibilityElement(children: .combine)
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 4) {
            if period == .today {
                Text("拾光计划")
            } else if period == .todos {
                HStack {
                    Text("拾光计划")
                    Spacer(minLength: 0)
                    if message == nil {
                        let more = max(0, summary.todos.count - limit)
                        Text("\(summary.todos.filter(\.done).count)/\(summary.todos.count) 已完成" + (more > 0 ? " · 另有\(more)项" : ""))
                    }
                }
            } else {
                let time = period == .week ? summary.weekTime : summary.halfTime
                HStack(spacing: 8) {
                    Text("\(period == .week ? "本周" : "半年")已过 \(time.percent)%")
                        .monospacedDigit().foregroundStyle(accent)
                    Spacer(minLength: 0)
                    if message == nil {
                        let total = period == .week ? summary.week.count : summary.half.count
                        let done = period == .week ? summary.week.filter(\.done).count : summary.half.filter(\.done).count
                        let more = max(0, total - limit)
                        Text("\(done)/\(total) 已完成" + (more > 0 ? " · 另有\(more)项" : ""))
                    }
                }
                GeometryReader { geometry in
                    ZStack(alignment: .leading) {
                        Rectangle().fill(accent.opacity(0.18))
                        Rectangle().fill(accent).frame(width: geometry.size.width * CGFloat(time.fraction))
                    }
                }
                .frame(height: 3).clipShape(Capsule()).accessibilityHidden(true)
            }
        }
        .font(.system(size: 10)).foregroundStyle(secondaryText)
        .lineLimit(1).minimumScaleFactor(0.8).fixedSize(horizontal: false, vertical: true)
    }
}
