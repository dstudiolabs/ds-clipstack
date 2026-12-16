// Проверки без мыши и без буфера обмена владельца Мака (только при DSKIT_TEST=1):
//   hook clipboard "clip demo"                 — нейтральные примеры (наборы Shop/Blog, история) для снимков
//   hook clipboard "clip show <экран> [арг]"   — окно позади всех: history | set <имя> | search <текст> | filter <claude|codex|grok>
//                                                | editor | newline | newset | delete | toast | empty
//   hook clipboard "clip hide"
//   hook clipboard "clip ingest <имя буфера> <файл>"  — запись из своего именованного буфера (как настоящий буфер)
//   hook clipboard "clip pastecheck <файл>"    — ⌘V в своё окно с полем ввода (postToPid, только этому процессу)
//   hook clipboard "selftest <файл.json>"      — логика на временной папке и отдельных настройках
import AppKit
import Carbon.HIToolbox
import SwiftUI

@MainActor
func clipHook(_ c: Clip, _ args: [String]) {
    guard let cmd = args.first else { return }
    let rest = Array(args.dropFirst())
    switch cmd {
    case "demo": clipDemo(c)
    case "hide": c.hide(restore: false)
    case "show":
        c.show(atCursor: false)          // сначала окно (show сбрасывает лист), потом состояние экрана
        c.sheet = nil; c.draft = nil; c.toast = nil; c.tool = nil; c.query = ""
        let what = rest.first ?? "history"
        let arg = rest.dropFirst().joined(separator: " ")
        switch what {
        case "set": if let s = c.sets.first(where: { $0.name == arg }) ?? c.sets.first { c.select(.set(s.id)) }; c.cursor = 0
        case "search": c.select(.history); c.query = arg
        case "filter": c.select(.history); c.tool = ClipTool(rawValue: arg)
        case "editor":
            if let s = c.sets.first(where: { $0.name == arg }) ?? c.sets.first, let p = s.pins.first { c.select(.set(s.id)); c.editDraft(p) }
        case "newline":
            if let s = c.sets.first(where: { $0.name == arg }) ?? c.sets.first { c.select(.set(s.id)) }
            c.newDraft()
            c.applyFolder(NSHomeDirectory() + "/Projects/blog")
        case "newset": c.naming = L("demo.set.new"); c.sheet = .newSet
        case "delete": if let s = c.sets.first { c.select(.set(s.id)); c.sheet = .deleteSet(s.id) }
        case "toast":
            if let s = c.sets.first { c.select(.set(s.id)) }
            c.showToast(L("clip.toast.varadded", "Grok", "Shop · Grok"), action: L("clip.edit"))
        case "empty": c.history = []; c.select(.history)
        default: c.select(.history); c.cursor = 1
        }
    case "settings":
        // вся страница «Основное» одним окном (для просмотра нижних групп без прокрутки)
        Kit.shared.window("clip-settings-test", title: "test", size: NSSize(width: 600, height: 1000)) {
            ScrollView { ClipSettings(c: c).padding(24) }.environmentObject(Kit.shared)
        }
    case "ingest":
        guard rest.count >= 2 else { return }
        let pb = NSPasteboard(name: .init(rest[0]))
        let r = c.ingest(pb, bundle: rest.count > 2 ? rest[2] : "ua.dstudio.test", appName: "test")
        let top = c.history.first?.text == pb.string(forType: .string)
        try? "\(r.rawValue) top=\(top) count=\(c.history.count)".write(toFile: rest[1], atomically: true, encoding: .utf8)
    case "pastecheck":
        let out = rest.first ?? NSTemporaryDirectory() + "clip-paste.txt"
        Clip.pasteCheck { res in try? res.write(toFile: out, atomically: true, encoding: .utf8) }
    default: break
    }
}

/// Нейтральные примеры: два проекта с командами для Claude / ChatGPT / Grok, ответы-шаблоны и история
@MainActor
func clipDemo(_ c: Clip) {
    c.sets = []
    c.history = []
    let shop = c.addSet("Shop")!, blog = c.addSet("Blog")!, replies = c.addSet(L("demo.set.replies"))!
    func add(_ sid: UUID, _ title: String, _ text: String, _ uses: Int = 0) {
        if let i = c.sets.firstIndex(where: { $0.id == sid }) { c.sets[i].pins.append(ClipPin(title: title, text: text, tool: ClipTool.detect(text), uses: uses)) }
    }
    add(shop, "Shop · Claude", "cd ~/Projects/shop/ && claude", 41)
    add(shop, "Shop · ChatGPT", "cd ~/Projects/shop/ && codex", 12)
    add(shop, "Shop API · Claude", "cd ~/Projects/shop/api/ && claude", 7)
    add(shop, L("demo.pin.deploy"), "git pull && npm ci && npm run build")
    add(blog, "Blog · Claude", "cd ~/Projects/blog/ && claude", 9)
    add(replies, L("demo.pin.r1.title"), L("demo.pin.r1.text"))
    add(replies, L("demo.pin.r2.title"), L("demo.pin.r2.text"))
    add(replies, L("demo.pin.r3.title"), "hello@example.com")
    let hist: [(String, String, Double)] = [
        (L("demo.h1"), "Telegram", 40),
        ("cd ~/Projects/shop/ && claude", "Terminal", 300),
        ("https://example.com/pricing", "Safari", 900),
        ("npm run build && npm run preview", "Terminal", 2400),
        (L("demo.h2"), "Notes", 5000),
        ("cd ~/Projects/blog/ && codex", "Terminal", 8000),
        (L("demo.h3"), "Mail", 20000),
        ("git log --oneline | head -20", "Terminal", 90000),
    ]
    c.history = hist.map { ClipEntry(text: $0.0, at: Date(timeIntervalSinceNow: -$0.2), app: $0.1) }
    c.select(.history)
    c.save()
}

extension Clip {
    /// ⌘V в своё окно (вне экрана) с полем ввода; ⌘V только этому процессу. Буфер обмена — вернуть как был.
    static func pasteCheck(_ done: @escaping (String) -> Void) {
        guard AXIsProcessTrusted() else { done("no-ax"); return }
        let w = ClipPanel(contentRect: NSRect(x: -7000, y: -7000, width: 300, height: 80), styleMask: [.titled, .nonactivatingPanel], backing: .buffered, defer: false)
        w.offscreen = true
        let tv = NSTextView(frame: NSRect(x: 0, y: 0, width: 300, height: 80))
        w.contentView = tv
        w.setFrameOrigin(NSPoint(x: -7000, y: -7000))
        w.orderFrontRegardless(); w.makeKey(); w.makeFirstResponder(tv)
        // как у любой программы: ⌘V работает через пункт меню «Правка → Вставить»
        let main = NSMenu(), edit = NSMenuItem(), sub = NSMenu(title: "Edit")
        sub.addItem(NSMenuItem(title: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v"))
        edit.submenu = sub; main.addItem(edit); NSApp.mainMenu = main
        let pb = NSPasteboard.general
        let saved: [NSPasteboardItem] = (pb.pasteboardItems ?? []).map { it in
            let x = NSPasteboardItem(); for t in it.types { if let dt = it.data(forType: t) { x.setData(dt, forType: t) } }; return x
        }
        let probe = "clipstack paste probe \(getpid())"
        // метка Transient — чтобы проба не осела ни в чьей истории буфера
        pb.clearContents()
        pb.declareTypes([.string, Clip.ownType, .init("org.nspasteboard.TransientType")], owner: nil)
        pb.setString(probe, forType: .string)
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { Clip.sendPaste(to: getpid()) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.3) {
            let got = tv.string
            pb.clearContents(); if !saved.isEmpty { pb.writeObjects(saved) }     // вернуть буфер как был
            w.orderOut(nil)
            done(got == probe ? "ok" : "FAIL got=\(got.count)")
        }
    }
}

// MARK: самопроверка

@MainActor
enum ClipSelfTest {
    static func run(out: String) {
        var r: [String: Any] = [:]
        var ok = true
        func check(_ name: String, _ v: Bool, _ note: String = "") { r[name] = v ? "ok" : "FAIL \(note)"; if !v { ok = false } }
        let suite = "ua.dstudio.clipstack.selftest.\(getpid())"
        let d = UserDefaults(suiteName: suite)!
        let dir = NSTemporaryDirectory() + "clipstack-selftest-\(getpid())"
        defer { d.removePersistentDomain(forName: suite); try? FileManager.default.removeItem(atPath: dir) }
        let c = Clip(dir: dir, defaults: d, isTest: true)

        // 1. копирование попадает в историю, дубль поднимается наверх (свой именованный буфер, не буфер обмена Мака)
        let pb = NSPasteboard(name: .init("ua.dstudio.clipstack.selftest.\(getpid())"))
        defer { pb.releaseGlobally() }
        func copy(_ s: String, extra: [String] = []) {
            pb.clearContents()
            pb.declareTypes([.string] + extra.map { NSPasteboard.PasteboardType($0) }, owner: nil)
            pb.setString(s, forType: .string)
            for e in extra { pb.setData(Data(), forType: .init(e)) }
        }
        copy("hello world"); check("history_add", c.ingest(pb, bundle: "com.apple.TextEdit", appName: "TextEdit") == .added)
        copy("second"); c.ingest(pb, bundle: nil, appName: nil)
        copy("hello world"); check("history_bump", c.ingest(pb, bundle: nil, appName: nil) == .bumped)
        check("history_dedupe_top", c.history.count == 2 && c.history.first?.text == "hello world", "\(c.history.count)")
        // 2. конфиденциальное, менеджеры паролей, похожее на пароль, своя метка
        copy("secret from manager", extra: ["org.nspasteboard.ConcealedType"]); check("skip_concealed", c.ingest(pb, bundle: nil, appName: nil) == .concealed)
        copy("one-time", extra: ["org.nspasteboard.TransientType"]); check("skip_transient", c.ingest(pb, bundle: nil, appName: nil) == .concealed)
        copy("from keychain"); check("skip_keychain_app", c.ingest(pb, bundle: "com.apple.keychainaccess", appName: nil) == .excludedApp)
        copy("Xk9#mP2qLz"); check("skip_password_like", c.ingest(pb, bundle: nil, appName: nil) == .secret)
        copy("sk-ant-api03-abcdefghijklmnop"); check("skip_api_key", c.ingest(pb, bundle: nil, appName: nil) == .secret)
        copy("password: hunter2"); check("skip_password_label", c.ingest(pb, bundle: nil, appName: nil) == .secret)
        c.put("ours", pb: pb); check("skip_own_paste", c.ingest(pb, bundle: nil, appName: nil) == .own)
        check("history_clean", c.history.count == 2, "\(c.history.count)")
        var falsePos: [String] = []
        for s in ["cd ~/Projects/shop/ && claude", "Hello, how are you?", "hello@example.com", "https://example.com/a?b=1",
                  "5550100", "ShopName", "2026-12-16", "npm run build"] where Clip.looksSecret(s) { falsePos.append(s) }
        check("no_false_secrets", falsePos.isEmpty, falsePos.joined(separator: " | "))
        // 3. лимит
        c.setLimit(50)
        for i in 0..<60 { c.remember("line \(i)", app: nil) }
        check("history_limit", c.history.count == 50 && c.history.first?.text == "line 59", "\(c.history.count)")
        // 4. наборы и строки
        let shop = c.addSet("Shop")!
        check("set_no_duplicate", c.addSet("shop") == shop && c.sets.count == 1)
        check("set_empty_name", c.addSet("   ") == nil)
        c.select(.set(shop))
        let cmd = "cd /Volumes/Work/shop/ && claude"
        c.newDraft(text: cmd, title: "Shop · Claude")
        check("tool_detected", c.draft?.tool == .claude)
        check("pin_saved", c.saveDraft() && c.sets[0].pins.count == 1)
        c.newDraft(); c.draft?.title = "no text"; check("pin_needs_text", !c.saveDraft())
        c.draft = nil
        // 5. вариации: по умолчанию — безопасные команды
        let p = c.sets[0].pins[0]
        check("missing_tools", c.missingTools(p, in: c.sets[0]) == [.codex, .grok])
        let v = c.makeVariation(p, tool: .codex)
        check("variation_codex_safe", v?.text == "cd /Volumes/Work/shop/ && codex", v?.text ?? "nil")
        check("variation_title", v?.title == "Shop · ChatGPT" && v?.tool == .codex, v?.title ?? "")
        check("variation_title_append", Clip.variantTitle("My shop", .grok) == "My shop · Grok")
        check("variation_next_to_source", c.sets[0].pins.count == 2 && c.sets[0].pins[1].id == v?.id)
        let g = c.makeVariation(p, tool: .grok)
        check("variation_order", c.sets[0].pins.map(\.tool) == [.claude, .codex, .grok])
        check("variation_grok", g?.text == "cd /Volumes/Work/shop/ && grok", g?.text ?? "")
        check("variation_no_duplicate", c.makeVariation(p, tool: .grok)?.id == g?.id && c.sets[0].pins.count == 3)
        check("variation_all_present", c.missingTools(p, in: c.sets[0]).isEmpty)
        // 6. команды: «без подтверждений» — только если включили; своя команда важнее
        c.setAutoApprove(true)
        check("auto_approve_cmd", Clip.variantText(cmd, .claude, d) == "cd /Volumes/Work/shop/ && claude --dangerously-skip-permissions")
        c.setAutoApprove(false)
        check("safe_default_cmd", ClipTool.allCases.map { $0.command(d) } == ["claude", "codex", "grok"])
        c.setCommand(.grok, "grok --model grok-4")
        check("custom_cmd", Clip.variantText(cmd, .grok, d).hasSuffix("&& grok --model grok-4"))
        c.setCommand(.grok, "")
        check("custom_cmd_reset", ClipTool.grok.command(d) == "grok")
        check("folder_with_space", Clip.variantText("cd \"/a b/c\" && claude", .codex, d) == "cd \"/a b/c\" && codex")
        check("folder_parse", Clip.folder("cd ~/x/y && claude") == "~/x/y" && Clip.folder("echo 1") == nil && Clip.folder("cd ~/\"a b/c/\" && grok") == "~/a b/c/")
        // 7. выбор папки собирает команду и название
        c.newDraft()
        c.applyFolder(NSHomeDirectory() + "/Projects/my blog/www")
        check("pick_folder_cmd", c.draft?.text == "cd ~/\"Projects/my blog/www/\" && claude", c.draft?.text ?? "")
        check("pick_folder_title", c.draft?.title == "my blog · Claude", c.draft?.title ?? "")
        c.draft = nil
        check("project_name", Clip.projectName("~/Sites/www.shop.com.ua/www-laravel") == "shop" && Clip.projectName("/a/b/my-app/") == "my-app",
              Clip.projectName("~/Sites/www.shop.com.ua/www-laravel"))
        // 8. фильтр по программе и поиск
        c.tool = .codex; check("filter_tool", c.rows.count == 1 && c.rows[0].pin?.tool == .codex)
        c.tool = nil
        c.query = "shop grok"; check("search_sets", c.rows.first?.pin?.id == g?.id)
        c.query = "line 59"; check("search_history", c.rows.first?.entry?.text == "line 59")
        c.query = ""
        // 9. закрепить из истории
        let e = c.history[0]
        c.pinEntry(e, to: shop); check("pin_from_history", c.sets[0].pins.last?.text == e.text)
        c.pinEntry(e, to: shop); check("pin_no_duplicate", c.sets[0].pins.filter { $0.text == e.text }.count == 1)
        // 10. удаление и «Вернуть»
        let before = c.sets[0].pins.count
        c.deletePin(g!.id); check("pin_delete", c.sets[0].pins.count == before - 1)
        c.runToastAction(); check("pin_undo", c.sets[0].pins.count == before && c.sets[0].pins.contains { $0.id == g!.id })
        c.deleteEntry(e.id); check("entry_delete", !c.history.contains { $0.id == e.id })
        c.runToastAction(); check("entry_undo", c.history.contains { $0.id == e.id })
        c.deleteSet(shop); check("set_delete", c.sets.isEmpty && c.section == .history)
        c.runToastAction(); check("set_undo", c.sets.count == 1)
        let hc = c.history.count
        c.clearHistory(); check("history_clear", c.history.isEmpty)
        c.runToastAction(); check("history_clear_undo", c.history.count == hc)
        // 11. сохранение на диск и обратно, права файлов
        c.save(now: true)
        let c2 = Clip(dir: dir, defaults: d, isTest: true)
        check("persist_reload", c2.sets == c.sets && c2.history == c.history)
        let attrs = try? FileManager.default.attributesOfItem(atPath: dir + "/history.json")
        check("file_private_0600", (attrs?[.posixPermissions] as? NSNumber)?.intValue == 0o600)
        let dattrs = try? FileManager.default.attributesOfItem(atPath: dir)
        check("dir_private_0700", (dattrs?[.posixPermissions] as? NSNumber)?.intValue == 0o700)
        // 12. ⌘1…⌘0
        check("digit_keys", Clip.digitKeys.count == 10 && Clip.digitKeys[9] == kVK_ANSI_0)
        // 13. перенос из CopyClip — тестовые строки (без настоящей базы), похожее на пароль пропускается
        let rows = [
            Clip.CCRow(pinned: true, pastes: 45, at: Date(), title: "connect Shop", text: "cd /Volumes/Work/www.shop.com/www-laravel && claude"),
            Clip.CCRow(pinned: true, pastes: 5, at: Date(), title: "Shop iOS", text: "cd /Volumes/Work/www.shop.com/ios && claude"),
            Clip.CCRow(pinned: true, pastes: 3, at: Date(), title: "", text: " cd /Volumes/Work/blog/www && codex\n\n"),
            Clip.CCRow(pinned: true, pastes: 9, at: Date(), title: "", text: "Thanks, I'll get back to you today."),
            Clip.CCRow(pinned: true, pastes: 1, at: Date(), title: "", text: "Qw7!zzPa9"),
            Clip.CCRow(pinned: false, pastes: 0, at: Date(timeIntervalSinceNow: -100), title: "", text: "old entry"),
            Clip.CCRow(pinned: false, pastes: 0, at: Date(timeIntervalSinceNow: -200), title: "", text: "Zx8$kLm2Qp"),
        ]
        c.setLimit(200)
        let rep = c.applyCopyClip(rows)
        check("import_counts", rep.pins == 4 && rep.skippedSecrets == 1 && rep.historySecrets == 1, rep.line)
        // «shop» уже есть как «Shop» — строки ложатся в него, а не в новый набор
        let s1 = c.sets.first { $0.name.lowercased() == "shop" }
        check("import_group_by_project", c.sets.filter { $0.name.lowercased() == "shop" }.count == 1
              && s1?.pins.filter { $0.text.contains("www.shop.com") }.count == 2 && s1?.pins.contains { $0.title == "connect Shop" } == true, c.sets.map(\.name).joined(separator: ","))
        check("import_trim", c.sets.first { $0.name == "blog" }?.pins.first?.text.hasPrefix("cd ") == true)
        check("import_misc", c.sets.first { $0.name == "CopyClip" }?.pins.first?.tool == nil)
        check("import_history", c.history.contains { $0.text == "old entry" })
        let rep2 = c.applyCopyClip(rows)
        check("import_repeat_no_dupes", rep2.pins == 0 && rep2.duplicates == 4, rep2.line)
        // 14. значки SF Symbols существуют
        var miss: [String] = []
        for s in ClipTool.allCases.map(\.symbol) + [SYMBOL, MENU_SYMBOL, "list.clipboard", "text.alignleft", "clock.arrow.circlepath", "folder.badge.plus", "pin.fill",
                                                    "menubar.rectangle", "exclamationmark.shield.fill", "hand.raised.fill", "key.fill"] where NSImage(systemSymbolName: s, accessibilityDescription: nil) == nil { miss.append(s) }
        check("sf_symbols", miss.isEmpty, miss.joined(separator: ","))
        // 15. сочетание по умолчанию и регистрация редкого сочетания (без нажатий)
        check("hotkey_default", Clip.defaultCombo.display == "⌃⌘V", Clip.defaultCombo.display)
        let rare = KeyCombo(keyCode: 80, mods: UInt32(cmdKey | shiftKey | optionKey | controlKey))
        check("hotkey_register", HotKeys.shared.register(99, rare) {})
        HotKeys.shared.unregister(99)
        // 16. «Универсальный доступ» — сведения (не ошибка: при проверке программа может быть не в списке)
        r["ax_trusted_info"] = AXIsProcessTrusted() ? "yes" : "no"
        r["ALL"] = ok ? "ok" : "FAIL"
        if let data = try? JSONSerialization.data(withJSONObject: r, options: [.prettyPrinted, .sortedKeys]) { try? data.write(to: URL(fileURLWithPath: out)) }
    }
}
