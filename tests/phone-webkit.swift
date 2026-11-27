// Run on macOS with PlannerFiles.swift and PlannerWidgetData.swift. Writes use a temporary directory.
import AppKit
import WebKit

@MainActor
private final class TestBridge: NSObject, WKScriptMessageHandlerWithReply {
    let page: URL
    let files: PlannerFiles
    var failedWritesRemaining = 0
    init(page: URL, files: PlannerFiles) { self.page = page; self.files = files }

    func userContentController(_ controller: WKUserContentController, didReceive message: WKScriptMessage,
                               replyHandler: @escaping (Any?, String?) -> Void) {
        guard message.frameInfo.isMainFrame, message.frameInfo.request.url?.standardizedFileURL == page,
              let body = message.body as? [String: String] else { replyHandler(nil, "unexpected origin"); return }
        Task {
            do {
                if body["action"] == "read" { replyHandler(try await files.read(), nil) }
                else if body["action"] == "write", let json = body["json"] {
                    try await Task.sleep(nanoseconds: 50_000_000)
                    if failedWritesRemaining > 0 {
                        failedWritesRemaining -= 1
                        replyHandler(nil, "FILE_ERROR")
                        return
                    }
                    try await files.write(json)
                    replyHandler(true, nil)
                } else { replyHandler(nil, "unexpected action") }
            } catch { replyHandler(nil, error.localizedDescription) }
        }
    }
}

@main
private enum SmokeTest {
    @MainActor
    static func main() async throws {
        _ = NSApplication.shared
        let page = URL(fileURLWithPath: CommandLine.arguments[1]).standardizedFileURL
        let scratch = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: scratch) }
        let widgetDirectory = scratch.appendingPathComponent("widget")
        let files = PlannerFiles(directory: scratch, widgetDirectory: widgetDirectory)
        let config = WKWebViewConfiguration()
        let bridge = TestBridge(page: page, files: files)
        config.userContentController.addScriptMessageHandler(bridge,
                                                            contentWorld: .page, name: "shiguangPlanner")
        let web = WKWebView(frame: CGRect(x: 0, y: 0, width: 390, height: 760), configuration: config)
        let window = NSWindow(contentRect: web.frame, styleMask: .borderless, backing: .buffered, defer: false)
        window.contentView = web
        func waitFor(_ condition: String) async throws {
            for _ in 0..<150 {
                if (try? await web.evaluateJavaScript(condition)) as? Bool == true { return }
                try await Task.sleep(nanoseconds: 100_000_000)
            }
            throw NSError(domain: "SmokeTest", code: 1, userInfo: [NSLocalizedDescriptionKey: "Timed out: " + condition])
        }

        web.loadFileURL(page, allowingReadAccessTo: page.deletingLastPathComponent())
        try await waitFor("!!document.querySelector('.wk-now') && document.querySelector('#saveError').hidden")
        try await waitFor("document.documentElement.scrollWidth <= window.innerWidth && window.scrollY === 0")
        _ = try await web.callAsyncJavaScript("""
        const image = new Image(); image.src = 'goal-landscape.jpg'; await image.decode();
        if (!getComputedStyle(document.querySelector('.goal-page')).backgroundImage.includes('goal-landscape.jpg') || image.naturalWidth < 300) throw Error('Missing overview artwork');
        return true;
        """, arguments: [:], in: nil, contentWorld: .page)
        try await waitFor("document.querySelector('.wk-now progress')?.value > 0 && document.querySelector('#halfTime progress')?.value > 0")
        _ = try await web.callAsyncJavaScript("""
        const field = $('#todoLongAdd');
        if (!field.hidden) throw Error('Composer must start closed');
        document.querySelector('[aria-controls="todoLongAdd"]').click();
        if (document.activeElement !== field) throw Error('Plus must focus the composer');
        field.dispatchEvent(new CompositionEvent('compositionstart', {bubbles:true}));
        field.value = 'shouji'; field.dispatchEvent(new Event('input', {bubbles:true}));
        await new Promise(resolve => setTimeout(resolve, 700));
        if (data.todosLong.length) throw Error('Do not save an IME candidate after a pause');
        field.value = '手机离线计划'; field.dispatchEvent(new CompositionEvent('compositionend', {bubbles:true}));
        return await window.plannerFlushPendingEdits();
        """, arguments: [:], in: nil, contentWorld: .page)
        let visible = "document.querySelector('#todoLong .tx')?.textContent === '手机离线计划'"
        try await waitFor(visible)
        guard let saved = try await files.read(), saved.contains("手机离线计划") else { throw CocoaError(.fileReadCorruptFile) }
        let widgetData = try PlannerWidgetStore.read(from: widgetDirectory)
        precondition(widgetData == .empty, "Unrelated todos should not leak into the widget")
        for (field, list) in [("todoWeekAdd", "todoWeek"), ("todoLongAdd", "todoLong")] {
            let initial = list == "todoLong" ? 1 : 0
            for index in 1...3 {
                _ = try await web.evaluateJavaScript("""
                var input = document.getElementById('\(field)');
                if (input.hidden) document.querySelector('[aria-controls="\(field)"]').click();
                input.focus(); input.value = '\(list)-\(index)';
                input.dispatchEvent(new KeyboardEvent('keydown', {key:'Enter', bubbles:true})); true
                """)
                try await waitFor("document.querySelectorAll('#\(list) .titem').length === \(initial + index)")
            }
        }
        try await waitFor("""
        [...document.querySelectorAll('#todoWeek .titem, #todoLong .titem')].every(row => {
            const bounds = row.getBoundingClientRect(), box = row.closest('.box').getBoundingClientRect();
            return bounds.height > 0 && bounds.top >= box.top && bounds.bottom <= box.bottom;
        }) && [...document.querySelectorAll('.rail > .box')].every(box =>
            !box.nextElementSibling || box.getBoundingClientRect().bottom <= box.nextElementSibling.getBoundingClientRect().top)
        """)
        // Native writes are deliberately delayed by the bridge. Later Return presses
        // must not be discarded while an earlier item is still being saved.
        _ = try await web.callAsyncJavaScript("""
        for (const name of ['todoWeek', 'todoLong']) {
            const input = document.getElementById(name + 'Add');
            for (let n = 1; n <= 3; n++) {
                input.value = name + '-rapid-' + n;
                input.dispatchEvent(new KeyboardEvent('keydown', {key:'Enter', bubbles:true}));
                await new Promise(resolve => setTimeout(resolve, 5));
            }
        }
        return true;
        """, arguments: [:], in: nil, contentWorld: .page)
        try await waitFor("document.querySelectorAll('#todoWeek .titem').length === 6 && document.querySelectorAll('#todoLong .titem').length === 7")
        try await waitFor("document.querySelector('#todoWeek .tx').textContent === 'todoWeek-rapid-3'")
        try await waitFor("JSON.stringify([...document.querySelectorAll('#todoWeek .tx')].map(x => x.textContent)) === JSON.stringify(['todoWeek-rapid-3', 'todoWeek-rapid-2', 'todoWeek-rapid-1', 'todoWeek-3', 'todoWeek-2', 'todoWeek-1'])")
        _ = try await web.evaluateJavaScript("""
        document.activeElement.blur();
        window.todoTexts = name => [...document.querySelectorAll('#' + name + ' .tx')].map(row => row.textContent);
        window.fireTodoTouch = (type, row, y) => {
            const event = new Event(type, {bubbles:true, cancelable:true});
            const touch = {identifier: 42, clientX: 80, clientY:y};
            Object.defineProperties(event, {changedTouches: {value:[touch]}, touches: {value:type === 'touchend' ? [] : [touch]}});
            return row.dispatchEvent(event);
        }; true
        """)
        for list in ["todoWeek", "todoLong"] {
            _ = try await web.callAsyncJavaScript("""
            const pane = document.getElementById('\(list)');
            pane.scrollIntoView({block:'center'});
            window.beforeDrag = todoTexts('\(list)');
            window.dragRow = pane.querySelector('.titem:last-child');
            const start = dragRow.getBoundingClientRect().top + 8;
            fireTodoTouch('touchstart', dragRow, start);
            fireTodoTouch('touchmove', dragRow, start - 30);
            fireTodoTouch('touchend', dragRow, start - 30);
            await new Promise(resolve => setTimeout(resolve, 400));
            if (document.querySelector('.titem.dragging') || JSON.stringify(beforeDrag) !== JSON.stringify(todoTexts('\(list)'))) throw Error('Swipe must not reorder');
            fireTodoTouch('touchstart', dragRow, start);
            await new Promise(resolve => setTimeout(resolve, 400));
            if (!dragRow.classList.contains('dragging')) throw Error('Hold must activate dragging');
            if (fireTodoTouch('touchmove', dragRow, pane.getBoundingClientRect().top + 1)) throw Error('Active drag must prevent native scroll');
            fireTodoTouch('touchend', dragRow, pane.getBoundingClientRect().top + 1);
            return true;
            """, arguments: [:], in: nil, contentWorld: .page)
            try await waitFor("!pendingWrites && !renderPending && JSON.stringify(todoTexts('\(list)')) === JSON.stringify([beforeDrag.at(-1), ...beforeDrag.slice(0, -1)])")
            _ = try await web.callAsyncJavaScript("""
            const pane = document.getElementById('\(list)'), row = pane.querySelector('.titem');
            window.afterDrag = todoTexts('\(list)');
            fireTodoTouch('touchstart', row, row.getBoundingClientRect().top + 8);
            await new Promise(resolve => setTimeout(resolve, 400));
            fireTodoTouch('touchmove', row, pane.getBoundingClientRect().bottom - 1);
            document.dispatchEvent(new Event('touchcancel'));
            return true;
            """, arguments: [:], in: nil, contentWorld: .page)
            try await waitFor("!renderPending && JSON.stringify(todoTexts('\(list)')) === JSON.stringify(afterDrag)")
        }
        let todoSnapshot = try PlannerWidgetStore.read(from: widgetDirectory).summary(at: Date()).todos
        let appTodos = try await web.evaluateJavaScript("todoTexts('todoWeek')") as! [String]
        precondition(todoSnapshot.map(\.text) == appTodos, "Widget and app use the same persisted manual order")
        // Return the long list's first item to its original position for the older smoke assertions.
        _ = try await web.callAsyncJavaScript("""
        const ids = data.todosLong.map(item => item.id);
        return await saveTodoPosition(null, ids[0], ids.length - 1, ids);
        """, arguments: [:], in: nil, contentWorld: .page)
        bridge.failedWritesRemaining = 2
        _ = try await web.callAsyncJavaScript("""
        const input = document.getElementById('todoWeekAdd');
        for (const value of ['retry-one', 'retry-two', 'retry-three']) {
            input.value = value;
            input.dispatchEvent(new KeyboardEvent('keydown', {key:'Enter', bubbles:true}));
            await new Promise(resolve => setTimeout(resolve, 5));
        }
        return true;
        """, arguments: [:], in: nil, contentWorld: .page)
        try await waitFor("!pendingWrites && !document.getElementById('saveError').hidden && failedAdds.size === 2 && todoTexts('todoWeek').includes('retry-three')")
        _ = try await web.evaluateJavaScript("document.getElementById('todoWeekAdd').value = '保留尚未提交的草稿'; document.getElementById('retrySave').click(); true")
        try await waitFor("!pendingWrites && document.getElementById('saveError').hidden && ['retry-one', 'retry-two', 'retry-three'].every(text => todoTexts('todoWeek').filter(x => x === text).length === 1)")
        try await waitFor("document.getElementById('todoWeekAdd').value === '保留尚未提交的草稿'")
        _ = try await web.callAsyncJavaScript("""
        document.getElementById('todoWeekAdd').value = '';
        return await changeData(snapshot => {
            snapshot.todosWeek[state.selWeek] = snapshot.todosWeek[state.selWeek].filter(item => !item.text.startsWith('retry-'));
        });
        """, arguments: [:], in: nil, contentWorld: .page)
        for (list, prefix) in [("todoWeek", "本周中文事项"), ("todoLong", "长期中文事项")] {
            for index in 1...3 {
                let before = try await web.evaluateJavaScript("document.querySelectorAll('#\(list) .titem').length") as! Int
                _ = try await web.evaluateJavaScript("""
                var chineseInput = document.getElementById('\(list)Add');
                chineseInput.focus();
                chineseInput.dispatchEvent(new CompositionEvent('compositionstart', {bubbles:true}));
                chineseInput.value = 'zhongwen';
                chineseInput.dispatchEvent(new CompositionEvent('compositionupdate', {bubbles:true, data:'zhongwen'}));
                chineseInput.dispatchEvent(new KeyboardEvent('keydown', {key:'Enter', isComposing:true, bubbles:true})); true
                """)
                try await Task.sleep(nanoseconds: 100_000_000)
                let during = try await web.evaluateJavaScript("document.querySelectorAll('#\(list) .titem').length") as! Int
                precondition(during == before, "IME confirmation must not submit an unfinished todo")
                _ = try await web.evaluateJavaScript("""
                chineseInput.value = '\(prefix)\(index)';
                chineseInput.dispatchEvent(new CompositionEvent('compositionend', {bubbles:true, data:chineseInput.value}));
                chineseInput.dispatchEvent(new KeyboardEvent('keydown', {key:'Enter', bubbles:true}));
                chineseInput.dispatchEvent(new KeyboardEvent('keydown', {key:'Enter', bubbles:true})); true
                """)
                try await waitFor("!pendingWrites && document.querySelectorAll('#\(list) .titem').length === \(before + 1) && todoTexts('\(list)').filter(text => text === '\(prefix)\(index)').length === 1")
                try await waitFor("document.getElementById('\(list)Add').value === ''")
            }
        }
        try await waitFor("todoTexts('todoWeek')[0] === '本周中文事项3'")
        let chineseTodos = try PlannerWidgetStore.read(from: widgetDirectory).summary(at: Date()).todos
        let chineseAppTodos = try await web.evaluateJavaScript("todoTexts('todoWeek')") as! [String]
        precondition(chineseTodos.map(\.text) == chineseAppTodos,
                     "Chinese todo order reaches the widget unchanged")
        _ = try await web.evaluateJavaScript("""
        var goalInput = document.querySelector('.wk-now .gadd-input');
        goalInput.focus(); goalInput.value = '桌面本周目标';
        goalInput.dispatchEvent(new Event('input', {bubbles:true})); goalInput.blur(); true
        """)
        try await waitFor("[...document.querySelectorAll('.wk-now .gline .tx')].some(x => x.textContent === '桌面本周目标')")
        let widgetWeek = try PlannerWidgetStore.read(from: widgetDirectory).summary(at: Date()).week
        precondition(widgetWeek.last?.text == "桌面本周目标", "Web edit must reach the widget projection")
        _ = try await web.evaluateJavaScript("document.querySelector('.wk-now .gline .tx').click(); true")
        try await waitFor("!!document.querySelector('.wk-now .gedit-input')")
        _ = try await web.evaluateJavaScript("""
        var editing = document.querySelector('.wk-now .gedit-input');
        editing.value = '暂停后继续'; editing.dispatchEvent(new Event('input', {bubbles:true})); true
        """)
        try await waitFor("data.weeks[state.selWeek].goals.at(-1)?.text === '暂停后继续' && document.activeElement === editing")
        _ = try await web.evaluateJavaScript("""
        document.querySelector('.wk-now .gedit-input').value = '离开 App 后的本周目标';
        window.dispatchEvent(new Event('pagehide')); true
        """)
        try await waitFor("document.querySelector('.wk-now .gline .tx')?.textContent === '离开 App 后的本周目标'")
        let backgroundWeek = try PlannerWidgetStore.read(from: widgetDirectory).summary(at: Date()).week
        precondition(backgroundWeek.last?.text == "离开 App 后的本周目标", "Leaving while editing must save before widget reload")
        _ = try await web.evaluateJavaScript("document.querySelector('.wk-now .gline .tx').click(); true")
        try await waitFor("!!document.querySelector('.wk-now .gedit-input')")
        let emptyEditSaved = try await web.callAsyncJavaScript("""
        document.querySelector('.wk-now .gedit-input').value = '';
        return await window.plannerFlushPendingEdits();
        """, arguments: [:], in: nil, contentWorld: .page)
        precondition(emptyEditSaved as? Bool == false, "Do not replace a weekly goal with an invalid empty edit")
        let unchangedWeek = try PlannerWidgetStore.read(from: widgetDirectory).summary(at: Date()).week
        precondition(unchangedWeek.last?.text == "离开 App 后的本周目标")
        _ = try await web.evaluateJavaScript("""
        document.querySelector('.wk-now .gedit-input').dispatchEvent(new KeyboardEvent('keydown', {key:'Escape', bubbles:true})); true
        """)
        try await waitFor("!document.querySelector('.wk-now .gedit-input') && document.querySelector('#saveError').hidden")
        _ = try await web.evaluateJavaScript("document.querySelector('.dp.today .mit').click(); true")
        try await waitFor("!!document.querySelector('.dp.today .mit-input')")
        _ = try await web.evaluateJavaScript("""
        var dailyInput = document.querySelector('.dp.today .mit-input');
        dailyInput.value = '桌面今日目标';
        dailyInput.dispatchEvent(new KeyboardEvent('keydown', {key:'Enter', bubbles:true})); true
        """)
        try await waitFor("document.querySelector('.dp.today .mit')?.textContent === '桌面今日目标'")
        _ = try await web.evaluateJavaScript("document.querySelector('.dp.today .mit').click(); true")
        try await waitFor("!!document.querySelector('.dp.today .mit-input')")
        _ = try await web.evaluateJavaScript("""
        var ime = document.querySelector('.dp.today .mit-input');
        ime.dispatchEvent(new CompositionEvent('compositionstart', {bubbles:true}));
        ime.value = '还未完成的拼音';
        window.dispatchEvent(new Event('pagehide')); true
        """)
        let duringComposition = try PlannerWidgetStore.read(from: widgetDirectory).summary(at: Date())
        precondition(duringComposition.today == "桌面今日目标", "Never publish unfinished IME composition")
        _ = try await web.evaluateJavaScript("""
        ime.value = '后台保存今日目标';
        ime.dispatchEvent(new CompositionEvent('compositionend', {bubbles:true})); true
        """)
        try await waitFor("document.querySelector('.dp.today .mit')?.textContent === '后台保存今日目标'")
        let backgroundDay = try PlannerWidgetStore.read(from: widgetDirectory).summary(at: Date())
        precondition(backgroundDay.today == "后台保存今日目标")
        _ = try await web.evaluateJavaScript("document.querySelector('.dp.today .mit').click(); true")
        try await waitFor("!!document.querySelector('.dp.today .mit-input')")
        _ = try await web.callAsyncJavaScript("""
        document.querySelector('.dp.today .mit-input').value = '';
        return await window.plannerFlushPendingEdits();
        """, arguments: [:], in: nil, contentWorld: .page)
        let clearedDay = try PlannerWidgetStore.read(from: widgetDirectory).summary(at: Date())
        precondition(clearedDay.today.isEmpty, "Clearing today's goal clears the widget before native flush returns")
        try await waitFor("!!document.querySelector('.dp.today .mit.none')")
        _ = try await web.evaluateJavaScript("document.querySelector('.dp.today .mit').click(); true")
        try await waitFor("!!document.querySelector('.dp.today .mit-input')")
        _ = try await web.callAsyncJavaScript("""
        document.querySelector('.dp.today .mit-input').value = '桌面今日目标';
        return await window.plannerFlushPendingEdits();
        """, arguments: [:], in: nil, contentWorld: .page)
        _ = try await web.evaluateJavaScript("document.querySelector('#goalAdd').click(); true")
        try await waitFor("!document.querySelector('#goalMask').hidden")
        _ = try await web.evaluateJavaScript("""
        document.querySelector('#mTitle').value = '桌面半年目标';
        document.querySelector('#mDone').checked = false;
        document.querySelector('#mSave').click(); true
        """)
        try await waitFor("document.querySelector('#goalMask').hidden && document.querySelector('#goalList').textContent.includes('桌面半年目标')")
        let widgetSummary = try PlannerWidgetStore.read(from: widgetDirectory).summary(at: Date())
        precondition(widgetSummary.today == "桌面今日目标" && widgetSummary.half.first?.done == false)
        _ = try await web.evaluateJavaScript("document.querySelector('.goal-mini .chk').click(); true")
        try await waitFor("document.querySelector('.goal-mini .chk')?.getAttribute('aria-checked') === 'true' && document.querySelector('#goalMask').hidden")
        let checkedHalf = try PlannerWidgetStore.read(from: widgetDirectory).summary(at: Date()).half.first
        precondition(checkedHalf?.done == true)
        _ = try await web.evaluateJavaScript("document.querySelector('.goal-mini .chk').click(); true")
        try await waitFor("document.querySelector('.goal-mini .chk')?.getAttribute('aria-checked') === 'false'")
        let uncheckedHalf = try PlannerWidgetStore.read(from: widgetDirectory).summary(at: Date()).half.first
        precondition(uncheckedHalf?.progress == 0)
        _ = try await web.evaluateJavaScript("document.querySelector('.goal-mini .tx').click(); true")
        try await waitFor("!document.querySelector('#goalMask').hidden && !document.querySelector('#mProg')")
        _ = try await web.evaluateJavaScript("document.querySelector('#mDone').checked = true; document.querySelector('#mSave').click(); true")
        try await waitFor("document.querySelector('#goalMask').hidden && !!document.querySelector('.goal-mini.done')")
        _ = try await web.evaluateJavaScript("document.querySelector('.goal-mini .tx').click(); true")
        try await waitFor("!document.querySelector('#goalMask').hidden")
        _ = try await web.callAsyncJavaScript("""
        document.querySelector('#mTitle').value = '半年修改后立即返回桌面';
        return await window.plannerFlushPendingEdits();
        """, arguments: [:], in: nil, contentWorld: .page)
        let autosavedHalf = try PlannerWidgetStore.read(from: widgetDirectory).summary(at: Date()).half.first
        precondition(autosavedHalf?.title == "半年修改后立即返回桌面", "Backgrounding must persist a valid goal without Return")
        _ = try await web.callAsyncJavaScript("""
        document.querySelector('#mSave').click();
        return await window.plannerFlushPendingEdits();
        """, arguments: [:], in: nil, contentWorld: .page)
        let editedHalf = try PlannerWidgetStore.read(from: widgetDirectory).summary(at: Date()).half.first
        precondition(editedHalf?.title == "半年修改后立即返回桌面" && editedHalf?.done == true,
                     "Native background flush waits for an in-flight half goal save")
        try await waitFor("document.querySelector('#goalMask').hidden")
        _ = try await web.evaluateJavaScript("document.querySelector('.wk-now .gline .chk').click(); true")
        try await waitFor("!!document.querySelector('.wk-now .gline.done')")
        let completedWeek = try PlannerWidgetStore.read(from: widgetDirectory).summary(at: Date()).week
        precondition(completedWeek.last?.done == true)
        try await waitFor("$('#overviewToday').textContent.includes('桌面今日目标') && $('#overviewWeek .done')?.textContent === '离开 App 后的本周目标' && $('#overviewHalf .done')?.textContent === '半年修改后立即返回桌面'")
        // Req 2: Today's goal is directly editable inside 目标一览, while Week and Half remain read-only.
        _ = try await web.callAsyncJavaScript("""
        if (document.querySelector('#overviewWeek button, #overviewWeek input, #overviewHalf button, #overviewHalf input')) {
            throw Error('Week and half overview cards must stay read-only');
        }
        $('#overviewToday .period-mit-btn').click();
        return true;
        """, arguments: [:], in: nil, contentWorld: .page)
        try await waitFor("!!document.querySelector('#overviewToday .period-mit-input')")
        _ = try await web.callAsyncJavaScript("""
        const input = $('#overviewToday .period-mit-input');
        input.value = '一览直接编辑的今日目标';
        input.dispatchEvent(new KeyboardEvent('keydown', {key:'Enter', bubbles:true}));
        return true;
        """, arguments: [:], in: nil, contentWorld: .page)
        try await waitFor("$('#overviewToday .period-mit-btn')?.textContent === '一览直接编辑的今日目标' && $('.dp.today .mit')?.textContent === '一览直接编辑的今日目标'")
        let overviewEditedDay = try PlannerWidgetStore.read(from: widgetDirectory).summary(at: Date())
        precondition(overviewEditedDay.today == "一览直接编辑的今日目标", "Editing today's goal in 目标一览 syncs to widget")
        // Req 3: Weeks section switches horizontally with a fixed, stable height and zero layout shift.
        _ = try await web.callAsyncJavaScript("""
        const weeks = $('#weeks');
        if (getComputedStyle(weeks).flexDirection !== 'row') throw Error('Weeks must lay out horizontally on mobile');
        if (weeks.scrollHeight > weeks.clientHeight + 2) throw Error('Weeks must not have nested vertical scroll');
        const initialWeekH = weeks.getBoundingClientRect().height;
        const initialHalfTop = $('.half-goals-box').getBoundingClientRect().top;
        const curKey = state.selWeek;
        const prevBtn = document.querySelector('#wk-' + curKey + ' .wk-step[data-dir="-1"]');
        const nextBtn = document.querySelector('#wk-' + curKey + ' .wk-step[data-dir="1"]');
        if (prevBtn && !prevBtn.disabled) {
            prevBtn.click();
            await new Promise(r => setTimeout(r, 80));
            if (state.selWeek === curKey) throw Error('Prev week button must switch week');
            const past = document.getElementById('wk-' + state.selWeek);
            if (!past.classList.contains('active-week')) throw Error('Switched past week must be active');
            if (past.querySelector('.wk-detail') && getComputedStyle(past.querySelector('.wk-detail')).display === 'none') {
                throw Error('Past week details must be visible on mobile swipe card');
            }
            if (Math.abs(weeks.getBoundingClientRect().height - initialWeekH) > 0.5) throw Error('Week height shifted on past week');
            if (Math.abs($('.half-goals-box').getBoundingClientRect().top - initialHalfTop) > 0.5) throw Error('Layout below weeks shifted on past week');
            document.querySelector('#wk-' + state.selWeek + ' .wk-step[data-dir="1"]').click();
            await new Promise(r => setTimeout(r, 80));
        }
        if (nextBtn && !nextBtn.disabled) {
            document.querySelector('#wk-' + curKey + ' .wk-step[data-dir="1"]').click();
            await new Promise(r => setTimeout(r, 80));
            if (Math.abs(weeks.getBoundingClientRect().height - initialWeekH) > 0.5) throw Error('Week height shifted on future week');
            if (Math.abs($('.half-goals-box').getBoundingClientRect().top - initialHalfTop) > 0.5) throw Error('Layout below weeks shifted on future week');
            document.querySelector('#wk-' + state.selWeek + ' .wk-step[data-dir="-1"]').click();
            await new Promise(r => setTimeout(r, 80));
        }
        return true;
        """, arguments: [:], in: nil, contentWorld: .page)
        try await waitFor("state.followNow && $('#weeks').scrollHeight <= $('#weeks').clientHeight + 2")
        // Req 1: Todo hub switches horizontally between Today / Week / Long with fixed height and zero layout shift.
        _ = try await web.callAsyncJavaScript("""
        const hub = $('#todoHub'), pages = $('#todoPages'), weeks = $('#weeks');
        if (getComputedStyle(pages).display !== 'flex') throw Error('Todo pages must be a horizontal pager on mobile');
        const initialHubH = hub.getBoundingClientRect().height;
        const initialWeeksTop = weeks.getBoundingClientRect().top;
        for (const id of ['tabTodoWeek', 'tabTodoLong', 'tabTodoToday']) {
            $('#' + id).click();
            if ($('#' + id).getAttribute('aria-selected') !== 'true') throw Error(id + ' must select');
            await new Promise(r => setTimeout(r, 80));
            if (Math.abs(hub.getBoundingClientRect().height - initialHubH) > 0.5) throw Error('Todo hub height shifted on ' + id);
            if (Math.abs(weeks.getBoundingClientRect().top - initialWeeksTop) > 0.5) throw Error('Weeks shifted on ' + id);
        }
        return true;
        """, arguments: [:], in: nil, contentWorld: .page)
        try await waitFor("$('#todoPages').scrollHeight <= $('#todoPages').clientHeight + 2")
        _ = try await web.evaluateJavaScript("""
        document.querySelector('[aria-controls="todoTodayAdd"]').click();
        $('#todoTodayAdd').value = '手动'; $('#todoTodayAdd').dispatchEvent(new Event('input', {bubbles:true})); true
        """)
        try await waitFor("data.todosDay[state.today]?.items[0]?.text === '手动' && document.activeElement === $('#todoTodayAdd')")
        _ = try await web.evaluateJavaScript("""
        $('#todoTodayAdd').value = '手动事项'; $('#todoTodayAdd').dispatchEvent(new Event('input', {bubbles:true}));
        $('#todoTodayAdd').blur();
        $('.repeat-settings').open = true; $('#ruleText').focus(); $('#ruleText').value = '周期事项';
        $('#ruleText').dispatchEvent(new Event('input', {bubbles:true})); $('#ruleText').blur(); true
        """)
        try await waitFor("todoTexts('todoToday').join() === '手动事项,周期事项' && $('.rule-edit').textContent.includes('周期事项')")
        _ = try await web.evaluateJavaScript("""
        $('#todoToday .chk').click(); $('.rule-edit').click();
        $('#ruleText').value = '更新后的规则'; $('#ruleFrequency').value = 'interval';
        $('#ruleFrequency').dispatchEvent(new Event('change'));
        $('#ruleInterval').value = '3'; $('#addPhase').click();
        $('.phase-start').value = state.today;
        $('.phase-start').dispatchEvent(new Event('input', {bubbles:true}));
        if ($('.repeat-form').checkValidity()) throw Error('Overlapping phase should be invalid');
        $('.phase-start').value = dkey(addDays(new Date(), 10));
        $('.phase-start').dispatchEvent(new Event('input', {bubbles:true}));
        $('.phase-days').value = '5';
        $('.repeat-form').requestSubmit(); true
        """)
        try await waitFor("$('#todoToday .done') && $('.rule-edit').textContent.includes('更新后的规则') && $('#todoToday .titem:last-child .tx').textContent === '周期事项'")
        _ = try await web.evaluateJavaScript("$('#todoToday .titem:last-child .del').click(); true")
        try await waitFor("todoTexts('todoToday').join() === '手动事项' && !pendingWrites")
        _ = try await web.callAsyncJavaScript("""
        await shiftHalf(-1); $('#tabHalf').click(); return true;
        """, arguments: [:], in: nil, contentWorld: .page)
        try await waitFor("$('#overviewHalf .done')?.textContent === '半年修改后立即返回桌面' && $('#tabHalf').getAttribute('aria-selected') === 'true' && $('.goal-pages').scrollLeft >= $('.goal-pages').clientWidth * 2 - 1 && $('#tdCnt').textContent === '0'")
        _ = try await web.callAsyncJavaScript("return await window.plannerOpenWeekTodos();", arguments: [:], in: nil, contentWorld: .page)
        try await waitFor("state.followNow && state.halfOffset === 0 && document.activeElement === $('#weekTodoSection') && $('#weekTodoSection').getBoundingClientRect().top >= $('.topbar').getBoundingClientRect().bottom - 1 && $('#weekTodoSection').getBoundingClientRect().top < innerHeight")
        try await waitFor("todoTexts('todoWeek')[0] === '本周中文事项3'")
        let latest = try await files.read()!
        let export = try await files.makeExport(latest)
        defer { try? FileManager.default.removeItem(at: export.deletingLastPathComponent()) }
        let imported = try await files.readBackup(export)
        precondition(imported == latest)
        let expectedWeekTodos = try await web.evaluateJavaScript("todoTexts('todoWeek')") as! [String]
        let expectedLongTodos = try await web.evaluateJavaScript("todoTexts('todoLong')") as! [String]
        _ = try await web.evaluateJavaScript("window.beforeReload = true")
        web.reload()
        try await waitFor("!window.beforeReload && (" + visible + ")")
        let reloadedWeekTodos = try await web.evaluateJavaScript("[...document.querySelectorAll('#todoWeek .tx')].map(row => row.textContent)") as! [String]
        let reloadedLongTodos = try await web.evaluateJavaScript("[...document.querySelectorAll('#todoLong .tx')].map(row => row.textContent)") as! [String]
        precondition(reloadedWeekTodos == expectedWeekTodos && reloadedLongTodos == expectedLongTodos,
                     "Every English and Chinese todo, including manual order, survives reload")
        try await waitFor("!!document.querySelector('.goal-mini.done') && !document.querySelector('#goalList progress, #goalList .bar')")
        try await waitFor("$('#todoToday .done .tx')?.textContent === '手动事项' && document.querySelectorAll('#todoToday .titem').length === 1 && $('.rule-edit').textContent.includes('更新后的规则')")
        _ = try await web.evaluateJavaScript("$('.repeat-settings').open = true; $('.rule-edit').click(); true")
        try await waitFor("$('#ruleInterval').value === '3' && $('.phase-days').value === '5' && $('.phase-start').value === dkey(addDays(new Date(), 10)) && $('.repeat-form').checkValidity() && document.documentElement.scrollWidth <= innerWidth")
        _ = try await web.evaluateJavaScript("$('.phase-remove').click(); $('#ruleInterval').value = '4'; $('.repeat-form').requestSubmit(); true")
        try await waitFor("$('.rule-edit').textContent.includes('每 4 天') && !data.recurringTodos[0].phases && $('#intervalSettings').disabled")
        _ = try await web.evaluateJavaScript("$('.repeat-settings').open = false; $('#tabTodoToday').click(); true")
        _ = try await web.evaluateJavaScript("window.scrollTo(0,0); true")
        try await waitFor("window.scrollY === 0 && $('.overview').getBoundingClientRect().top >= $('.topbar').getBoundingClientRect().bottom && $('#todoPages').scrollHeight <= $('#todoPages').clientHeight + 2 && $('#todayTodoSection').getBoundingClientRect().height < 260")
        if CommandLine.arguments.count > 2 {
            let image = try await web.takeSnapshot(configuration: nil)
            guard let tiff = image.tiffRepresentation,
                  let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:])
            else { throw CocoaError(.fileWriteUnknown) }
            try png.write(to: URL(fileURLWithPath: CommandLine.arguments[2]))
        }
        if CommandLine.arguments.count > 3 {
            _ = try await web.evaluateJavaScript("$('#weeks').scrollIntoView({block:'start', behavior:'auto'}); true")
            try await waitFor("$('#weeks').getBoundingClientRect().top >= $('.topbar').getBoundingClientRect().bottom - 2 && $('#weeks').getBoundingClientRect().top < innerHeight")
            let image = try await web.takeSnapshot(configuration: nil)
            guard let tiff = image.tiffRepresentation,
                  let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:])
            else { throw CocoaError(.fileWriteUnknown) }
            try png.write(to: URL(fileURLWithPath: CommandLine.arguments[3]))
        }
        print("Offline WebKit smoke test passed: daily and recurring todos, goal overview, rapid and Chinese IME entry, reorder, widget sync, native save, backup and reload.")
    }
}
