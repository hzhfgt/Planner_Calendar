import UIKit
import UniformTypeIdentifiers
import WebKit
import WidgetKit

@MainActor
final class PlannerController: UIViewController, WKNavigationDelegate, WKUIDelegate,
    WKScriptMessageHandlerWithReply, UIDocumentPickerDelegate {
    private let files = PlannerFiles(widgetDirectory: PlannerWidgetStore.directory, onWidgetChange: {
        WidgetCenter.shared.reloadAllTimelines()
    })
    private let bridge = "shiguangPlanner"
    private let page = Bundle.main.url(forResource: "index", withExtension: "html", subdirectory: "app")
    private var webView: WKWebView!
    private var pickerReply: ((URL?) -> Void)?
    private var pendingEditorFlush: Task<Void, Never>?
    private var widgetBackgroundTask: UIBackgroundTaskIdentifier = .invalid
    private var widgetUpdateGeneration = 0
    private var requestedWeekTodos: UUID?
    private var deliveredWeekTodos: UUID?
    private var pageLoaded = false

    override func viewDidLoad() {
        super.viewDidLoad()
        NotificationCenter.default.addObserver(self, selector: #selector(refreshWidgets),
                                               name: UIApplication.significantTimeChangeNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(refreshWidgets),
                                               name: UIApplication.didBecomeActiveNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(prepareWidgetUpdate),
                                               name: UIApplication.willResignActiveNotification, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(refreshWidgets),
                                               name: UIApplication.didEnterBackgroundNotification, object: nil)
        view.backgroundColor = UIColor(red: 246/255, green: 244/255, blue: 238/255, alpha: 1)
        let config = WKWebViewConfiguration()
        config.defaultWebpagePreferences.preferredContentMode = .mobile
        config.userContentController.addScriptMessageHandler(self, contentWorld: .page, name: bridge)
        webView = WKWebView(frame: .zero, configuration: config)
        webView.navigationDelegate = self
        webView.uiDelegate = self
        webView.isOpaque = false
        webView.scrollView.contentInsetAdjustmentBehavior = .never
        webView.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(webView)
        let safe = view.safeAreaLayoutGuide
        NSLayoutConstraint.activate([
            webView.leadingAnchor.constraint(equalTo: safe.leadingAnchor),
            webView.trailingAnchor.constraint(equalTo: safe.trailingAnchor),
            webView.topAnchor.constraint(equalTo: safe.topAnchor),
            webView.bottomAnchor.constraint(equalTo: safe.bottomAnchor)
        ])
        loadPlanner()
    }

    func disconnect() {
        NotificationCenter.default.removeObserver(self)
        pendingEditorFlush?.cancel()
        endWidgetBackgroundTask()
        webView?.configuration.userContentController.removeScriptMessageHandler(forName: bridge, contentWorld: .page)
        finishPicking(nil)
    }

    @objc private func refreshWidgets() {
        let generation = widgetUpdateGeneration
        let editorFlush = pendingEditorFlush
        Task {
            await editorFlush?.value
            _ = try? await files.read()
            // Foreground reloads may be coalesced; reload once more after the last
            // edit is durable and the user returns to the Home Screen.
            WidgetCenter.shared.reloadAllTimelines()
            if generation == widgetUpdateGeneration {
                pendingEditorFlush = nil
                endWidgetBackgroundTask()
            }
        }
    }

    @objc private func prepareWidgetUpdate() {
        widgetUpdateGeneration += 1
        if widgetBackgroundTask == .invalid {
            widgetBackgroundTask = UIApplication.shared.beginBackgroundTask(withName: "Save planner and refresh widgets") { [weak self] in
                self?.endWidgetBackgroundTask()
            }
        }
        // Going Home does not reliably blur a focused WKWebView input.
        webView.endEditing(true)
        let previous = pendingEditorFlush
        pendingEditorFlush = Task { [weak self] in
            await previous?.value
            guard let self, !Task.isCancelled, isPlanner(webView.url) else { return }
            _ = try? await webView.callAsyncJavaScript("return await window.plannerFlushPendingEdits?.();",
                                                      arguments: [:], in: nil, contentWorld: .page)
        }
    }

    private func endWidgetBackgroundTask() {
        guard widgetBackgroundTask != .invalid else { return }
        UIApplication.shared.endBackgroundTask(widgetBackgroundTask)
        widgetBackgroundTask = .invalid
    }

    private func loadPlanner() {
        pageLoaded = false
        guard let page else {
            let label = UILabel()
            label.text = "无法打开计划：安装包缺少页面文件。"
            label.textAlignment = .center
            view = label
            return
        }
        webView.loadFileURL(page, allowingReadAccessTo: page.deletingLastPathComponent())
    }

    func webViewWebContentProcessDidTerminate(_ webView: WKWebView) { loadPlanner() }

    func openWeekTodos(for request: UUID?) {
        requestedWeekTodos = request
        deliverWeekRequest()
    }

    func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
        pageLoaded = isPlanner(webView.url)
        deliverWeekRequest()
    }

    private func deliverWeekRequest() {
        guard pageLoaded, let request = requestedWeekTodos, request != deliveredWeekTodos else { return }
        deliveredWeekTodos = request
        Task {
            _ = try? await webView.callAsyncJavaScript("return await window.plannerOpenWeekTodos();",
                                                      arguments: [:], in: nil, contentWorld: .page)
        }
    }

    private func isPlanner(_ url: URL?) -> Bool {
        guard let url, let page, url.isFileURL else { return false }
        return url.standardizedFileURL.path == page.standardizedFileURL.path
    }

    func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction,
                 decisionHandler: @escaping (WKNavigationActionPolicy) -> Void) {
        decisionHandler(action.targetFrame?.isMainFrame == true && isPlanner(action.request.url) ? .allow : .cancel)
    }

    func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String,
                 initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping (Bool) -> Void) {
        guard frame.isMainFrame, isPlanner(frame.request.url), presentedViewController == nil else {
            completionHandler(false)
            return
        }
        let alert = UIAlertController(title: "拾光计划", message: message, preferredStyle: .alert)
        alert.addAction(UIAlertAction(title: "取消", style: .cancel) { _ in completionHandler(false) })
        alert.addAction(UIAlertAction(title: "确定", style: .destructive) { _ in completionHandler(true) })
        present(alert, animated: true)
    }

    func userContentController(_ userContentController: WKUserContentController, didReceive message: WKScriptMessage,
                               replyHandler: @escaping (Any?, String?) -> Void) {
        guard message.frameInfo.isMainFrame, isPlanner(message.frameInfo.request.url),
              let body = message.body as? [String: String], let action = body["action"] else {
            replyHandler(nil, "INVALID_REQUEST")
            return
        }
        Task {
            do {
                switch action {
                case "read":
                    replyHandler(try await files.read(), nil)
                case "write":
                    guard let json = body["json"] else { replyHandler(nil, "INVALID_REQUEST"); return }
                    try await files.write(json)
                    replyHandler(true, nil)
                case "import":
                    let picker = UIDocumentPickerViewController(forOpeningContentTypes: [.json], asCopy: true)
                    guard let url = try await pick(picker) else { replyHandler(nil, nil); return }
                    replyHandler(try await files.readBackup(url), nil)
                case "export":
                    guard let json = body["json"] else { replyHandler(nil, "INVALID_REQUEST"); return }
                    let url = try await files.makeExport(json)
                    defer { try? FileManager.default.removeItem(at: url.deletingLastPathComponent()) }
                    let picker = UIDocumentPickerViewController(forExporting: [url], asCopy: true)
                    let destination = try await pick(picker)
                    replyHandler(destination != nil, nil)
                default:
                    replyHandler(nil, "INVALID_REQUEST")
                }
            } catch let error as CocoaError where [.fileReadTooLarge, .fileReadInapplicableStringEncoding].contains(error.code) {
                replyHandler(nil, "INVALID_DATA")
            } catch {
                replyHandler(nil, "FILE_ERROR")
            }
        }
    }

    private func pick(_ picker: UIDocumentPickerViewController) async throws -> URL? {
        guard pickerReply == nil, presentedViewController == nil else { throw CocoaError(.userCancelled) }
        picker.delegate = self
        picker.modalPresentationStyle = .fullScreen
        return await withCheckedContinuation { continuation in
            pickerReply = { continuation.resume(returning: $0) }
            present(picker, animated: true)
        }
    }

    private func finishPicking(_ url: URL?) {
        let reply = pickerReply
        pickerReply = nil
        reply?(url)
    }

    private func closePicker(_ picker: UIDocumentPickerViewController, url: URL?) {
        // Do not show the import confirmation underneath a dismissing file picker.
        if picker.isBeingDismissed, let transition = picker.transitionCoordinator,
           transition.animate(alongsideTransition: nil, completion: { _ in self.finishPicking(url) }) { return }
        if picker.presentingViewController != nil {
            picker.dismiss(animated: true) { self.finishPicking(url) }
        } else {
            finishPicking(url)
        }
    }

    func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
        closePicker(controller, url: urls.first)
    }

    func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) {
        closePicker(controller, url: nil)
    }
}
