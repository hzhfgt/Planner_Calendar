import AppKit
import SwiftUI
import WidgetKit

@main
private enum WidgetRenderTests {
    @MainActor
    static func main() throws {
        _ = NSApplication.shared
        let output = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        try FileManager.default.createDirectory(at: output, withIntermediateDirectories: true)
        let assetPath = CommandLine.arguments.count > 2 ? CommandLine.arguments[2] : "ios/PlannerWidget/Assets.xcassets/GoalBackdrop.imageset/GoalBackdrop.png"
        guard let photo = NSImage(contentsOfFile: assetPath) else { throw CocoaError(.fileReadNoSuchFile) }
        let backgroundImage = Image(nsImage: photo)
        let now = ISO8601DateFormatter().date(from: "2026-11-07T12:00:00Z")!
        let example = PlannerWidgetData.example(at: now)
        let period = example.summary(at: now)
        var long = example
        long.days[period.dayKey] = .init(mit: String(repeating: "完成这件很重要而且内容比较长的事情", count: 8))
        long.weeks[period.weekKey] = .init(goals: (1...6).map {
            .init(id: "week-\($0)", text: "\($0) " + String(repeating: "本周需要完成的目标", count: 12), done: $0 == 1)
        })
        long.goals = (1...6).map {
            .init(id: "half-\($0)", title: "\($0) " + String(repeating: "持续推进半年目标", count: 12),
                  progress: $0 == 1 ? 100 : 0, hy: 2026, hh: 1)
        }
        long.todosWeek[period.weekKey] = (1...7).map {
            .init(id: "todo-\($0)", text: "\($0) " + String(repeating: "按清单顺序完成待办", count: 12), done: $0 == 2)
        }

        struct Case {
            let name: String
            let data: PlannerWidgetData
            let family: WidgetFamily
            let size: CGSize
            var dark = false
            var message: String? = nil
        }
        let cases = [
            Case(name: "medium", data: example, family: .systemMedium, size: CGSize(width: 338, height: 158)),
            Case(name: "large", data: example, family: .systemLarge, size: CGSize(width: 338, height: 354)),
            Case(name: "medium-long", data: long, family: .systemMedium, size: CGSize(width: 292, height: 141)),
            Case(name: "large-long", data: long, family: .systemLarge, size: CGSize(width: 292, height: 311)),
            Case(name: "medium-dark", data: long, family: .systemMedium, size: CGSize(width: 292, height: 141), dark: true),
            Case(name: "large-dark", data: long, family: .systemLarge, size: CGSize(width: 338, height: 354), dark: true),
            Case(name: "medium-empty", data: .empty, family: .systemMedium, size: CGSize(width: 292, height: 141)),
            Case(name: "medium-error", data: .empty, family: .systemMedium, size: CGSize(width: 292, height: 141),
                 message: "打开拾光计划，同步你的目标")
        ]

        func render<V: View>(_ view: V) throws -> CGImage {
            let renderer = ImageRenderer(content: view)
            renderer.scale = 2
            guard let image = renderer.cgImage else { throw CocoaError(.fileWriteUnknown) }
            return image
        }

        for card in PlannerWidgetPeriod.allCases {
            for item in cases {
                let name = "\(card)-\(item.name)"
                let background = PlannerWidgetBackground(image: backgroundImage)
                    .frame(width: item.size.width, height: item.size.height)
                    .environment(\.colorScheme, item.dark ? .dark : .light)
                let baseline = NSBitmapImageRep(cgImage: try render(background))
                let view = PlannerWidgetContent(summary: item.data.summary(at: now), message: item.message,
                                                period: card, large: item.family == .systemLarge)
                    .padding(16)
                    .frame(width: item.size.width, height: item.size.height)
                    .background { PlannerWidgetBackground(image: backgroundImage) }
                    .environment(\.colorScheme, item.dark ? .dark : .light)
                let image = try render(view)
                let bitmap = NSBitmapImageRep(cgImage: image)
                guard let png = bitmap.representation(using: .png, properties: [:]) else { throw CocoaError(.fileWriteUnknown) }
                precondition(image.width == Int(item.size.width * 2) && image.height == Int(item.size.height * 2))
                func foregroundSamples(in rows: Range<Int>) -> Int {
                    var count = 0
                    for y in stride(from: rows.lowerBound, to: rows.upperBound, by: 3) {
                        for x in stride(from: 24, to: image.width - 24, by: 3) {
                            guard let color = bitmap.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB),
                                  let backdrop = baseline.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB) else { continue }
                            if abs(color.redComponent - backdrop.redComponent) > 0.18 { count += 1 }
                        }
                    }
                    return count
                }
                // Compare with the photo-only render, so scenery cannot hide missing text.
                precondition(foregroundSamples(in: 24..<72) > 20, "Header missing: " + name)
                precondition(foregroundSamples(in: 72..<(image.height - 48)) > 30, "Blank content: " + name)
                let top = baseline.colorAt(x: 32, y: 32)!.usingColorSpace(.deviceRGB)!
                let bottom = baseline.colorAt(x: image.width - 32, y: image.height - 32)!.usingColorSpace(.deviceRGB)!
                precondition(abs(top.redComponent - bottom.redComponent) > 0.02, "Background photo missing: " + name)
                try png.write(to: output.appendingPathComponent(name + ".png"))
            }
        }
        print("Rendered and checked \(cases.count * PlannerWidgetPeriod.allCases.count) widget layouts to \(output.path)")
    }
}
