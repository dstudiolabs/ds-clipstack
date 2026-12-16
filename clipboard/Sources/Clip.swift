// DS ClipStack — история буфера обмена и наборы строк/команд (из модуля «Буфер» Помощника DStudio, 16.12.2026).
//
//  • ⌃⌘V (меняется в настройках) или клик по значку → окно у курсора: слева «История» и наборы, справа строки;
//    клик / ↩ — вставить в программу, где вы были (⌘V от имени программы, нужен «Универсальный доступ»),
//    ⌘↩ — только скопировать, ⌘1…⌘0 — первые десять;
//  • набор — папка строк «название + текст/команда»; у команды — метка программы (Claude / ChatGPT / Grok),
//    фильтр по программе и «+ ChatGPT», «+ Grok» — вариация: та же папка из `cd …`, команда из настроек;
//  • безопасность: не запоминаем помеченное как пароль (org.nspasteboard.ConcealedType/TransientType…), скопированное
//    из менеджеров паролей и строку, похожую на пароль или ключ; хранится только в папке данных программы (0600);
//  • перенос из CopyClip: копия его базы во временную папку, только чтение (sqlite3 -readonly), сам CopyClip не трогаем.
import AppKit
import Carbon.HIToolbox
import SwiftUI

// MARK: - программы для вариаций

enum ClipTool: String, Codable, CaseIterable, Identifiable {
    case claude, codex, grok
    var id: String { rawValue }
    /// названия программ — имена собственные, на всех языках одинаковые
    var title: String {
        switch self { case .claude: "Claude"; case .codex: "ChatGPT"; case .grok: "Grok" }
    }
    var symbol: String {
        switch self { case .claude: "asterisk"; case .codex: "hexagon.fill"; case .grok: "bolt.fill" }
    }
    var color: Color {
        switch self {
        case .claude: Color(red: 0.85, green: 0.47, blue: 0.34)
        case .codex: Color(red: 0.06, green: 0.60, blue: 0.47)
        case .grok: Color(red: 0.40, green: 0.42, blue: 0.95)
        }
    }
    /// Команда по умолчанию — безопасная: программа сама спросит разрешение на каждое действие
    var safeCommand: String {
        switch self { case .claude: "claude"; case .codex: "codex"; case .grok: "grok" }
    }
    /// «Без подтверждений» — только если человек сам включил это в настройках
    var autoCommand: String {
        switch self {
        case .claude: "claude --dangerously-skip-permissions"
        case .codex: "codex --dangerously-bypass-approvals-and-sandbox"
        case .grok: "grok --always-approve"
        }
    }
    func defaultCommand(_ d: UserDefaults) -> String { d.bool(forKey: "clip.autoApprove") ? autoCommand : safeCommand }
    func command(_ d: UserDefaults) -> String {
        let s = d.string(forKey: "clip.cmd." + rawValue)?.trimmingCharacters(in: .whitespaces) ?? ""
        return s.isEmpty ? defaultCommand(d) : s
    }
    /// Слова в названии строки, которые меняются на имя другой программы («Shop · Claude» → «Shop · Grok»)
    var words: [String] {
        switch self { case .claude: ["Claude"]; case .codex: ["ChatGPT", "Codex", "GPT"]; case .grok: ["Grok"] }
    }

    private static let rx = try! NSRegularExpression(pattern: "(?:^|[\\s;&|/@])(claude|codex|grok)(?:\\b|-)", options: [.caseInsensitive])
    /// Программа, которую запускает команда (nil — просто текст)
    static func detect(_ text: String) -> ClipTool? {
        let ns = text as NSString
        guard let m = rx.firstMatch(in: text, range: NSRange(location: 0, length: min(ns.length, 4000))) else { return nil }
        switch ns.substring(with: m.range(at: 1)).lowercased() {
        case "codex": return .codex
        case "grok": return .grok
        default: return .claude
        }
    }
}

// MARK: - данные

struct ClipEntry: Codable, Identifiable, Equatable {
    var id = UUID()
    var text: String
    var at = Date()
    var app: String?
}

struct ClipPin: Codable, Identifiable, Equatable {
    var id = UUID()
    var title: String
    var text: String
    var tool: ClipTool?
    var uses = 0
}

struct ClipSet: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var pins: [ClipPin] = []
}

enum ClipSection: Equatable { case history, set(UUID) }

struct ClipRow: Identifiable {
    let index: Int
    let entry: ClipEntry?
    let pin: ClipPin?
    let set: ClipSet?
    var id: UUID { entry?.id ?? pin!.id }
    var text: String { entry?.text ?? pin!.text }
}

struct ClipDraft: Equatable {
    var pinID: UUID?
    var setID: UUID?
    var title = ""
    var text = ""
    var tool: ClipTool?
    var toolTouched = false
    var valid: Bool {
        setID != nil && !title.trimmingCharacters(in: .whitespaces).isEmpty && !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }
}

enum ClipSheet: Equatable { case newSet, renameSet(UUID), deleteSet(UUID), clearHistory }

struct ClipToast: Equatable {
    let id = UUID()
    let text: String
    var action: String? = nil
    static func == (a: ClipToast, b: ClipToast) -> Bool { a.id == b.id }
}

enum ClipIngest: String { case added, bumped, own, concealed, excludedApp, secret, empty, tooLong }

struct ClipImportReport {
    var pins = 0
    var sets: [(String, Int)] = []
    var skippedSecrets = 0
    var duplicates = 0
    var history = 0
    var historySecrets = 0
    var error: String?
    var line: String {
        if let e = error { return e }
        var s = L("clip.import.line", "\(pins)", "\(sets.count)", "\(history)")
        if duplicates > 0 { s += " " + L("clip.import.dups", "\(duplicates)") }
        let sec = skippedSecrets + historySecrets
        if sec > 0 { s += " " + L("clip.import.secrets", "\(sec)") }
        return s
    }
}

/// Окно без рамки, которое может стать ключевым, не делая программу активной (вставка уйдёт туда, где вы были)
final class ClipPanel: NSPanel {
    var offscreen = false
    var onClose: (() -> Void)?
    override var canBecomeKey: Bool { true }
    override func cancelOperation(_ sender: Any?) { onClose?() }
    override func constrainFrameRect(_ r: NSRect, to s: NSScreen?) -> NSRect { offscreen ? r : super.constrainFrameRect(r, to: s) }
}

// MARK: - хранилище и логика

@MainActor
final class Clip: ObservableObject {
    @Published var history: [ClipEntry] = []
    @Published var sets: [ClipSet] = []
    @Published var section: ClipSection = .history
    @Published var query = "" { didSet { cursor = 0 } }
    @Published var tool: ClipTool? { didSet { cursor = 0 } }
    @Published var cursor = 0
    @Published var draft: ClipDraft?
    @Published var sheet: ClipSheet?
    @Published var naming = ""
    @Published var toast: ClipToast?
    @Published var focusTick = 0
    @Published var importLine = ""
    @Published var importing = false
    /// счётчик для перерисовки (настройки поменялись)
    @Published var tick = 0

    let dir: String
    let d: UserDefaults
    let isTest: Bool
    private var saveWork: DispatchWorkItem?
    private var toastAction: (() -> Void)?
    private var lastCount = 0
    private var timer: Timer?
    var window: ClipPanel?
    private var monitor: Any?
    private var previousApp: NSRunningApplication?
    var hotkey: HotKeySetting?
    /// показать/спрятать значок строки меню (делает делегат программы)
    var onStatusIcon: (Bool) -> Void = { _ in }

    static let ownType = NSPasteboard.PasteboardType("ua.dstudio.clipstack.own")
    /// Метки «не запоминать» (nspasteboard.org) и метки менеджеров паролей
    static let concealedTypes: Set<String> = [
        "org.nspasteboard.ConcealedType", "org.nspasteboard.TransientType", "org.nspasteboard.AutoGeneratedType",
        "com.agilebits.onepassword", "de.petermaurer.TransientPasteboardType", "com.typeit4me.clipping",
        "Pasteboard generator type", "net.antelle.keeweb",
    ]
    static let defaultExcluded = [
        "com.apple.keychainaccess", "com.apple.Passwords", "com.apple.SecurityAgent", "com.1password.1password",
        "com.agilebits.onepassword7", "com.bitwarden.desktop", "org.keepassxc.keepassxc", "com.lastpass.LastPass",
        "com.dashlane.dashlanephonefinal",
    ]
    static let limits = [50, 100, 200, 500, 1000]
    /// ⌃⌘V
    static let defaultCombo = KeyCombo(keyCode: UInt32(kVK_ANSI_V), mods: UInt32(cmdKey | controlKey))

    init(dir: String, defaults: UserDefaults, isTest: Bool) {
        self.dir = dir
        self.d = defaults
        self.isTest = isTest
        load()
        if let s = d.string(forKey: "clip.section"), let id = UUID(uuidString: s), sets.contains(where: { $0.id == id }) { section = .set(id) }
    }

    // MARK: настройки
    var limit: Int { let v = d.integer(forKey: "clip.limit"); return v > 0 ? v : 200 }
    var skipSecrets: Bool { d.object(forKey: "clip.skipSecrets") as? Bool ?? true }
    var excluded: [String] { d.stringArray(forKey: "clip.excluded") ?? Clip.defaultExcluded }
    var showStatusIcon: Bool { d.object(forKey: "clip.statusIcon") as? Bool ?? true }
    var autoApprove: Bool { d.bool(forKey: "clip.autoApprove") }

    func setLimit(_ n: Int) { d.set(n, forKey: "clip.limit"); if history.count > n { history = Array(history.prefix(n)); save() }; tick += 1 }
    func setSkipSecrets(_ on: Bool) { d.set(on, forKey: "clip.skipSecrets"); tick += 1 }
    func setExcluded(_ list: [String]) { d.set(list, forKey: "clip.excluded"); tick += 1 }
    func setCommand(_ t: ClipTool, _ s: String) {
        let v = s.trimmingCharacters(in: .whitespaces)
        if v.isEmpty || v == t.defaultCommand(d) { d.removeObject(forKey: "clip.cmd." + t.rawValue) } else { d.set(v, forKey: "clip.cmd." + t.rawValue) }
        tick += 1
    }
    func setAutoApprove(_ on: Bool) { d.set(on, forKey: "clip.autoApprove"); tick += 1 }
    func setStatusIcon(_ on: Bool) { d.set(on, forKey: "clip.statusIcon"); onStatusIcon(on); tick += 1 }

    // MARK: файлы
    private var historyFile: String { dir + "/history.json" }
    private var setsFile: String { dir + "/sets.json" }

    func load() {
        let dec = JSONDecoder()
        if let data = FileManager.default.contents(atPath: historyFile), let h = try? dec.decode([ClipEntry].self, from: data) { history = h }
        if let data = FileManager.default.contents(atPath: setsFile), let s = try? dec.decode([ClipSet].self, from: data) { sets = s }
    }

    func save(now: Bool = false) {
        saveWork?.cancel()
        let w = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.writeFiles() } }
        saveWork = w
        if now { w.perform() } else { DispatchQueue.main.asyncAfter(deadline: .now() + 0.4, execute: w) }
    }

    private func writeFiles() {
        if Kit.shared?.uninstalling == true { return }
        let fm = FileManager.default
        try? fm.createDirectory(atPath: dir, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted]
        for (file, data) in [(historyFile, try? enc.encode(history)), (setsFile, try? enc.encode(sets))] {
            guard let data else { continue }
            try? data.write(to: URL(fileURLWithPath: file), options: .atomic)
            try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: file)
        }
    }

    // MARK: запись буфера

    func start() {
        lastCount = NSPasteboard.general.changeCount
        // при проверке буфер обмена Мака не читаем (там чужое): только свои именованные буферы через хуки
        if !isTest {
            let t = Timer(timeInterval: 0.5, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.poll() } }
            RunLoop.main.add(t, forMode: .common)
            timer = t
        }
        hotkey = HotKeySetting(id: 1, key: "clip.hotkey", default: Clip.defaultCombo) { [weak self] in self?.toggle(atCursor: true) }
        if !isTest { hotkey?.activate() }
    }

    func stop() { save(now: true) }

    private func poll() {
        let pb = NSPasteboard.general
        guard pb.changeCount != lastCount else { return }
        lastCount = pb.changeCount
        let front = NSWorkspace.shared.frontmostApplication
        ingest(pb, bundle: front?.bundleIdentifier, appName: front?.localizedName)
    }

    @discardableResult
    func ingest(_ pb: NSPasteboard, bundle: String?, appName: String?) -> ClipIngest {
        let types = Set((pb.types ?? []).map(\.rawValue))
        if types.contains(Clip.ownType.rawValue) { return .own }
        if !types.isDisjoint(with: Clip.concealedTypes) { return .concealed }
        if let b = bundle, excluded.contains(b) { return .excludedApp }
        guard let s = pb.string(forType: .string), !s.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return .empty }
        if s.utf16.count > 200_000 { return .tooLong }
        if skipSecrets && Clip.looksSecret(s) { return .secret }
        return remember(s, app: appName)
    }

    @discardableResult
    func remember(_ s: String, app: String?, at: Date = Date()) -> ClipIngest {
        if let i = history.firstIndex(where: { $0.text == s }) {
            var e = history.remove(at: i)
            e.at = at
            if let app { e.app = app }
            history.insert(e, at: 0)
            save()
            return .bumped
        }
        history.insert(ClipEntry(text: s, at: at, app: app), at: 0)
        if history.count > limit { history.removeLast(history.count - limit) }
        save()
        return .added
    }

    /// Похоже на пароль или ключ: одно «слово» 6–128 знаков из букв разного регистра, цифр и знаков; или известный вид ключа.
    nonisolated static func looksSecret(_ raw: String) -> Bool {
        let t = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        let keyRx = "(sk-[A-Za-z0-9_-]{10,}|sk-ant-|gh[pousr]_[A-Za-z0-9]{10,}|github_pat_|AIza[0-9A-Za-z_-]{20,}|xox[abpr]-|-----BEGIN [A-Z ]*PRIVATE KEY|eyJ[A-Za-z0-9_-]{10,}\\.eyJ|AKIA[0-9A-Z]{16})"
        if t.range(of: keyRx, options: .regularExpression) != nil { return true }
        if t.range(of: "(?i)(password|passwd|passwort|mot de passe|contraseña|senha|hasło|пароль|парол)\\s*[:=]", options: .regularExpression) != nil { return true }      // i18n-ignore
        if t.contains(where: { $0.isWhitespace }) || t.contains("/") || t.contains("://") { return false }
        if t.contains("@") && t.contains(".") { return false }            // адрес почты
        guard (6...128).contains(t.count) else { return false }
        let lower = t.range(of: "\\p{Ll}", options: .regularExpression) != nil
        let upper = t.range(of: "\\p{Lu}", options: .regularExpression) != nil
        let digit = t.range(of: "[0-9]", options: .regularExpression) != nil
        let sym = t.range(of: "[^\\p{L}0-9]", options: .regularExpression) != nil
        let classes = [lower, upper, digit, sym].filter { $0 }.count
        if classes >= 3 { return true }
        // длинная мешанина букв и цифр без гласных подряд — ключ, а не слово
        if classes == 2, digit, lower || upper, t.count >= 12, t.range(of: "[aeiouyAEIOUY]{2}", options: .regularExpression) == nil { return true }
        return false
    }

    // MARK: строки на экране

    var currentSet: ClipSet? { if case .set(let id) = section { return sets.first { $0.id == id } }; return nil }
    var searching: Bool { !query.trimmingCharacters(in: .whitespaces).isEmpty }

    var rows: [ClipRow] {
        let words = query.lowercased().split(separator: " ").map(String.init).filter { !$0.isEmpty }
        func match(_ hay: String) -> Bool { words.allSatisfy { hay.localizedCaseInsensitiveContains($0) } }
        var pins: [(ClipPin, ClipSet)] = []
        var entries: [ClipEntry] = []
        if !words.isEmpty {
            var first: [(ClipPin, ClipSet)] = [], rest: [(ClipPin, ClipSet)] = []
            for s in sets {
                for p in s.pins where tool == nil || p.tool == tool {
                    if match(p.title + " " + s.name + " " + (p.tool?.title ?? "")) { first.append((p, s)) }
                    else if match(p.title + " " + p.text + " " + s.name + " " + (p.tool?.title ?? "")) { rest.append((p, s)) }
                }
            }
            pins = first + rest
            entries = history.filter { (tool == nil || ClipTool.detect($0.text) == tool) && match($0.text) }
        } else if let s = currentSet {
            pins = s.pins.filter { tool == nil || $0.tool == tool }.map { ($0, s) }
        } else {
            entries = history.filter { tool == nil || ClipTool.detect($0.text) == tool }
        }
        var out: [ClipRow] = []
        for (p, s) in pins { out.append(ClipRow(index: out.count, entry: nil, pin: p, set: s)) }
        for e in entries { out.append(ClipRow(index: out.count, entry: e, pin: nil, set: nil)) }
        return out
    }

    func select(_ s: ClipSection) {
        section = s
        query = ""
        cursor = 0
        draft = nil
        if case .set(let id) = s { d.set(id.uuidString, forKey: "clip.section") } else { d.removeObject(forKey: "clip.section") }
    }

    // MARK: выбор строки: в буфер и вставка

    /// Положить текст в буфер с нашей меткой (в историю второй раз не попадёт)
    func put(_ text: String, pb: NSPasteboard = .general) {
        pb.clearContents()
        pb.declareTypes([.string, Clip.ownType], owner: nil)
        pb.setString(text, forType: .string)
        pb.setData(Data(), forType: Clip.ownType)
        if pb == NSPasteboard.general { lastCount = pb.changeCount }
    }

    var canPaste: Bool { AXIsProcessTrusted() }

    func choose(_ row: ClipRow, paste: Bool) {
        if isTest { return }        // при проверке буфер обмена Мака не трогаем
        put(row.text)
        if let e = row.entry, let i = history.firstIndex(where: { $0.id == e.id }) {
            var x = history.remove(at: i); x.at = Date(); history.insert(x, at: 0)
        }
        if let p = row.pin { updatePin(p.id) { $0.uses += 1 } }
        save()
        let target = previousApp
        hide(restore: false)
        guard paste else { return }
        // окно не делало программу активной → фокус и так у вашей программы; если делало — сначала вернуть фокус
        let me = Bundle.main.bundleIdentifier
        if NSApp.isActive, let a = target, a.bundleIdentifier != me { a.activate() }
        if !canPaste {
            notify(Kit.shared.name, L("clip.notify.noax"))
            return
        }
        if NSWorkspace.shared.frontmostApplication?.bundleIdentifier == me && !NSApp.isActive { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + (NSApp.isActive ? 0.25 : 0.08)) { Clip.sendPaste(to: nil) }
    }

    /// ⌘V: pid == nil — в активную программу, иначе только в этот процесс (проверка)
    nonisolated static func sendPaste(to pid: pid_t?) {
        let src = CGEventSource(stateID: .combinedSessionState)
        for down in [true, false] {
            guard let e = CGEvent(keyboardEventSource: src, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: down) else { continue }
            e.flags = .maskCommand
            if let pid { e.postToPid(pid) } else { e.post(tap: .cghidEventTap) }
        }
    }

    // MARK: наборы

    @discardableResult
    func addSet(_ raw: String) -> UUID? {
        let name = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !name.isEmpty else { return nil }
        if let s = sets.first(where: { $0.name.caseInsensitiveCompare(name) == .orderedSame }) { return s.id }
        let s = ClipSet(name: name)
        sets.append(s)
        save()
        return s.id
    }

    func nameTaken(_ raw: String, except: UUID? = nil) -> Bool {
        let n = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        return sets.contains { $0.id != except && $0.name.caseInsensitiveCompare(n) == .orderedSame }
    }

    func renameSet(_ id: UUID, _ raw: String) {
        let n = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !n.isEmpty, !nameTaken(n, except: id), let i = sets.firstIndex(where: { $0.id == id }) else { return }
        sets[i].name = n
        save()
    }

    func deleteSet(_ id: UUID) {
        guard let i = sets.firstIndex(where: { $0.id == id }) else { return }
        let s = sets.remove(at: i)
        if section == .set(id) { select(.history) }
        save()
        showToast(L("clip.toast.setdeleted", s.name), action: L("clip.undo")) { [weak self] in
            guard let self else { return }
            self.sets.insert(s, at: min(i, self.sets.count)); self.select(.set(s.id)); self.save()
        }
    }

    func moveSet(_ id: UUID, by: Int) {
        guard let i = sets.firstIndex(where: { $0.id == id }), sets.indices.contains(i + by) else { return }
        sets.swapAt(i, i + by)
        save()
    }

    // MARK: строки наборов

    func updatePin(_ id: UUID, _ f: (inout ClipPin) -> Void) {
        for si in sets.indices { if let pi = sets[si].pins.firstIndex(where: { $0.id == id }) { f(&sets[si].pins[pi]); return } }
    }

    func setOf(_ pinID: UUID) -> ClipSet? { sets.first { $0.pins.contains { $0.id == pinID } } }

    func newDraft(text: String = "", title: String = "") {
        let sid = currentSet?.id ?? lastSetID ?? sets.first?.id
        draft = ClipDraft(pinID: nil, setID: sid, title: title, text: text, tool: ClipTool.detect(text))
    }

    func editDraft(_ p: ClipPin) {
        draft = ClipDraft(pinID: p.id, setID: setOf(p.id)?.id, title: p.title, text: p.text, tool: p.tool, toolTouched: true)
    }

    var lastSetID: UUID? {
        get { d.string(forKey: "clip.lastSet").flatMap(UUID.init(uuidString:)).flatMap { id in sets.contains { $0.id == id } ? id : nil } }
        set { d.set(newValue?.uuidString, forKey: "clip.lastSet") }
    }

    @discardableResult
    func saveDraft() -> Bool {
        guard let dr = draft, dr.valid, let sid = dr.setID, let si = sets.firstIndex(where: { $0.id == sid }) else { return false }
        let title = dr.title.trimmingCharacters(in: .whitespacesAndNewlines)
        if let pid = dr.pinID {
            // правка: если сменили набор — переносим в конец нового
            var old: ClipPin?
            for i in sets.indices { if let j = sets[i].pins.firstIndex(where: { $0.id == pid }) { old = sets[i].pins[j]; if sets[i].id != sid { sets[i].pins.remove(at: j) } } }
            guard var p = old else { return false }
            p.title = title; p.text = dr.text; p.tool = dr.tool
            if let j = sets[si].pins.firstIndex(where: { $0.id == pid }) { sets[si].pins[j] = p } else { sets[si].pins.append(p) }
        } else {
            sets[si].pins.append(ClipPin(title: title, text: dr.text, tool: dr.tool))
        }
        lastSetID = sid
        draft = nil
        if !searching { section = .set(sid) }
        save()
        showToast(dr.pinID == nil ? L("clip.toast.saved", sets[si].name) : L("clip.toast.changed"))
        return true
    }

    func deletePin(_ id: UUID) {
        for si in sets.indices {
            if let pi = sets[si].pins.firstIndex(where: { $0.id == id }) {
                let p = sets[si].pins.remove(at: pi), sid = sets[si].id
                save()
                showToast(L("clip.toast.pindeleted", p.title), action: L("clip.undo")) { [weak self] in
                    guard let self, let i = self.sets.firstIndex(where: { $0.id == sid }) else { return }
                    self.sets[i].pins.insert(p, at: min(pi, self.sets[i].pins.count)); self.save()
                }
                return
            }
        }
    }

    func movePin(_ id: UUID, by: Int) {
        for si in sets.indices {
            if let pi = sets[si].pins.firstIndex(where: { $0.id == id }), sets[si].pins.indices.contains(pi + by) {
                sets[si].pins.swapAt(pi, pi + by); save(); return
            }
        }
    }

    // MARK: вариации

    nonisolated private static let cdRx = try! NSRegularExpression(pattern: "^\\s*(cd\\s+((?:~/)?\"[^\"]+\"|(?:~/)?'[^']+'|\\S+))\\s*(&&|;)", options: [])

    /// Папка из «cd <папка> && …» (без кавычек)
    nonisolated static func folder(_ text: String) -> String? {
        let ns = text as NSString
        guard let m = cdRx.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)) else { return nil }
        var f = ns.substring(with: m.range(at: 2))
        if f.contains("\"") || f.contains("'") { f = f.replacingOccurrences(of: "\"", with: "").replacingOccurrences(of: "'", with: "") }
        return f
    }

    /// Та же папка, хвост — команда другой программы
    nonisolated static func variantText(_ text: String, _ t: ClipTool, _ d: UserDefaults) -> String {
        let ns = text as NSString
        if let m = cdRx.firstMatch(in: text, range: NSRange(location: 0, length: ns.length)) {
            return ns.substring(with: m.range(at: 1)) + " && " + t.command(d)
        }
        if let r = text.range(of: "&&", options: .backwards) { return text[..<r.lowerBound].trimmingCharacters(in: .whitespaces) + " && " + t.command(d) }
        return t.command(d)
    }

    nonisolated static func variantTitle(_ title: String, _ t: ClipTool) -> String {
        for w in ClipTool.allCases.flatMap(\.words) {
            if let r = title.range(of: "\\b" + NSRegularExpression.escapedPattern(for: w) + "\\b", options: [.regularExpression, .caseInsensitive]) {
                return title.replacingCharacters(in: r, with: t.title)
            }
        }
        return title + " · " + t.title
    }

    /// Программы, для которых в этом наборе ещё нет строки с той же папкой
    func missingTools(_ p: ClipPin, in s: ClipSet) -> [ClipTool] {
        guard p.tool != nil || Clip.folder(p.text) != nil else { return [] }
        let f = Clip.folder(p.text)
        let have = Set(s.pins.filter { f == nil ? $0.id == p.id : Clip.folder($0.text) == f }.compactMap(\.tool))
        return ClipTool.allCases.filter { !have.contains($0) }
    }

    @discardableResult
    func makeVariation(_ p: ClipPin, tool t: ClipTool) -> ClipPin? {
        guard let si = sets.firstIndex(where: { $0.pins.contains { $0.id == p.id } }),
              let pi = sets[si].pins.firstIndex(where: { $0.id == p.id }) else { return nil }
        let f = Clip.folder(p.text)
        if let f, let same = sets[si].pins.first(where: { $0.tool == t && Clip.folder($0.text) == f }) {
            showToast(L("clip.toast.varexists", t.title, same.title)); return same
        }
        let v = ClipPin(title: Clip.variantTitle(p.title, t), text: Clip.variantText(p.text, t, d), tool: t)
        // встаёт после последней строки с той же папкой: Claude, ChatGPT, Grok одного проекта — рядом
        let last = f.flatMap { f in sets[si].pins.lastIndex { Clip.folder($0.text) == f } } ?? pi
        sets[si].pins.insert(v, at: last + 1)
        save()
        showToast(L("clip.toast.varadded", t.title, v.title), action: L("clip.edit")) { [weak self] in self?.editDraft(v) }
        return v
    }

    // MARK: история

    func pinEntry(_ e: ClipEntry, to sid: UUID) {
        guard let si = sets.firstIndex(where: { $0.id == sid }) else { return }
        if let same = sets[si].pins.first(where: { $0.text == e.text }) { showToast(L("clip.toast.pinexists", sets[si].name, same.title)); return }
        let p = ClipPin(title: Clip.autoTitle(e.text), text: e.text, tool: ClipTool.detect(e.text))
        sets[si].pins.append(p)
        lastSetID = sid
        save()
        showToast(L("clip.toast.pinned", sets[si].name), action: L("clip.rename")) { [weak self] in self?.editDraft(p) }
    }

    /// «cd ~/Projects/shop/www && claude» → «shop · Claude»; иначе — начало текста
    nonisolated static func autoTitle(_ text: String) -> String {
        if let f = folder(text) {
            var name = projectName(f)
            if let t = ClipTool.detect(text) { name += " · " + t.title }
            return name
        }
        let first = text.trimmingCharacters(in: .whitespacesAndNewlines).components(separatedBy: .newlines).first ?? ""
        return first.count > 48 ? String(first.prefix(47)) + "…" : first
    }

    /// служебные имена папок внутри проекта — название берём у папки выше
    nonisolated static let genericFolders: Set<String> = ["www", "www-laravel", "src", "app", "web", "public", "public_html", "site", "frontend", "backend",
                                                         "ios", "android", "laravel", "server", "client", "code", "repo", "main", "trunk", "htdocs", "html"]

    /// Корень проекта: путь до последней «содержательной» папки («~/Projects/shop/www» → «~/Projects/shop»)
    nonisolated static func projectRoot(_ path: String) -> String {
        var parts = path.split(separator: "/", omittingEmptySubsequences: true).map(String.init)
        while parts.count > 1, let last = parts.last, genericFolders.contains(last.lowercased()) { parts.removeLast() }
        return (path.hasPrefix("/") ? "/" : "") + parts.joined(separator: "/")
    }

    /// «~/Projects/www.shop.com/www» → «shop», «/a/b/my-blog/» → «my-blog»
    nonisolated static func projectName(_ path: String) -> String {
        let root = projectRoot(path)
        var name = (root as NSString).lastPathComponent
        if name.isEmpty || name == "~" || name == "/" { return root.isEmpty ? path : root }
        // похоже на домен: «www.shop.com.ua» → «shop»
        var parts = name.split(separator: ".").map(String.init)
        if parts.count > 1, parts.dropFirst().allSatisfy({ $0.count <= 4 && $0.allSatisfy(\.isLetter) }) || parts.first?.lowercased() == "www" {
            while parts.count > 1, let f = parts.first, ["www", "www1", "1"].contains(f.lowercased()) { parts.removeFirst() }
            if let f = parts.first, !f.isEmpty { name = f }
        }
        return name
    }

    func deleteEntry(_ id: UUID) {
        guard let i = history.firstIndex(where: { $0.id == id }) else { return }
        let e = history.remove(at: i)
        save()
        showToast(L("clip.toast.entrydeleted"), action: L("clip.undo")) { [weak self] in
            guard let self else { return }
            self.history.insert(e, at: min(i, self.history.count)); self.save()
        }
    }

    func clearHistory() {
        let old = history
        history = []
        save()
        showToast(L("clip.toast.cleared", "\(old.count)"), action: L("clip.undo")) { [weak self] in self?.history = old; self?.save() }
    }

    // MARK: подсказка внизу окна

    func showToast(_ text: String, action: String? = nil, _ act: (() -> Void)? = nil) {
        let t = ClipToast(text: text, action: action)
        toast = t
        toastAction = act
        DispatchQueue.main.asyncAfter(deadline: .now() + (action == nil ? 2.5 : 6)) { [weak self] in
            MainActor.assumeIsolated { if self?.toast == t { self?.toast = nil; self?.toastAction = nil } }
        }
    }

    func runToastAction() { let a = toastAction; toast = nil; toastAction = nil; a?() }

    // MARK: перенос из CopyClip (только чтение копии базы)

    struct CCRow { let pinned: Bool; let pastes: Int; let at: Date; let title: String; let text: String }

    /// где CopyClip хранит базу (обычная установка и из App Store)
    nonisolated static var copyClipDirs: [String] {
        let h = NSHomeDirectory()
        return [h + "/Library/Application Support/CopyClip",
                h + "/Library/Containers/com.fiplab.copyclip2/Data/Library/Application Support/CopyClip",
                h + "/Library/Containers/com.fiplab.clipboard/Data/Library/Application Support/CopyClip"]
    }

    nonisolated static var copyClipFound: String? {
        copyClipDirs.first { FileManager.default.fileExists(atPath: $0 + "/copyclip.sqlite") }
    }

    nonisolated static func readCopyClip(_ src: String? = Clip.copyClipFound) -> ([CCRow], String?) {
        let fm = FileManager.default
        guard let src, fm.fileExists(atPath: src + "/copyclip.sqlite") else { return ([], L("clip.import.notfound")) }
        let tmp = NSTemporaryDirectory() + "clipstack-import-\(getpid())-\(Int(Date().timeIntervalSince1970))"
        try? fm.createDirectory(atPath: tmp, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        defer { try? fm.removeItem(atPath: tmp) }
        for ext in ["", "-wal", "-shm"] where fm.fileExists(atPath: src + "/copyclip.sqlite" + ext) {
            try? fm.copyItem(atPath: src + "/copyclip.sqlite" + ext, toPath: tmp + "/copyclip.sqlite" + ext)
        }
        let sql = "select c.ZPINNED as pinned, c.ZTOTALPASTES as pastes, c.ZDATERECORDED as at, c.ZDISPLAYTITLE as title, c.ZCONTENTS as text from ZCLIPPING c order by c.ZDATERECORDED desc"
        let (code, out) = run("/usr/bin/sqlite3", ["-readonly", "-json", tmp + "/copyclip.sqlite", sql], stderr: false, timeout: 60)
        guard code == 0 else { return ([], L("clip.import.readerr")) }
        guard let arr = (try? JSONSerialization.jsonObject(with: Data(out.utf8))) as? [[String: Any]] else { return ([], nil) }
        return (arr.map { r in
            CCRow(pinned: ((r["pinned"] as? NSNumber)?.intValue ?? 0) > 0, pastes: (r["pastes"] as? NSNumber)?.intValue ?? 0,
                  at: Date(timeIntervalSinceReferenceDate: (r["at"] as? NSNumber)?.doubleValue ?? 0),
                  title: (r["title"] as? String) ?? "", text: (r["text"] as? String) ?? "")
        }, nil)
    }

    /// Закреплённое → наборы по папке проекта из «cd …» (одна папка проекта — один набор), прочее → набор «CopyClip».
    func applyCopyClip(_ rows: [CCRow], withHistory: Bool = true) -> ClipImportReport {
        var rep = ClipImportReport()
        var groups: [String: [(CCRow, String, String)]] = [:]     // ключ → (строка, название, текст)
        var order: [String] = []
        let misc = "\u{1}misc"
        for r in rows where r.pinned {
            let text = r.text.trimmingCharacters(in: .whitespacesAndNewlines)
            if text.isEmpty { continue }
            if Clip.looksSecret(text) || Clip.looksSecret(r.title) { rep.skippedSecrets += 1; continue }
            var title = r.title.replacingOccurrences(of: "\\s+", with: " ", options: .regularExpression).trimmingCharacters(in: .whitespaces)
            if title.isEmpty { title = Clip.autoTitle(text) }
            let key = Clip.folder(text).map(Clip.projectRoot) ?? misc
            if groups[key] == nil { order.append(key) }
            groups[key, default: []].append((r, title, text))
        }
        let sorted = order.sorted { a, b in (groups[a] ?? []).reduce(0) { $0 + $1.0.pastes } > (groups[b] ?? []).reduce(0) { $0 + $1.0.pastes } }
        for key in sorted {
            let items = (groups[key] ?? []).sorted { $0.0.pastes > $1.0.pastes }
            let name = key == misc ? "CopyClip" : Clip.projectName(key)
            guard let sid = addSet(name), let si = sets.firstIndex(where: { $0.id == sid }) else { continue }
            var n = 0
            for (r, title, text) in items {
                if sets[si].pins.contains(where: { $0.text == text }) { rep.duplicates += 1; continue }
                sets[si].pins.append(ClipPin(title: title, text: text, tool: ClipTool.detect(text), uses: r.pastes))
                n += 1
            }
            rep.pins += n
            rep.sets.append((name, n))
        }
        if withHistory {
            var added: [ClipEntry] = []
            let have = Set(history.map(\.text))
            for r in rows where !r.pinned {
                if added.count + history.count >= limit { break }
                let t = r.text
                if t.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || have.contains(t) || added.contains(where: { $0.text == t }) { continue }
                if Clip.looksSecret(t) { rep.historySecrets += 1; continue }
                added.append(ClipEntry(text: t, at: r.at, app: nil))
            }
            history = (history + added).sorted { $0.at > $1.at }
            rep.history = added.count
        }
        save()
        return rep
    }

    func importFromCopyClip() {
        guard !importing else { return }
        importing = true
        importLine = L("clip.import.busy")
        DispatchQueue.global(qos: .userInitiated).async {
            let (rows, err) = Clip.readCopyClip()
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    self.importing = false
                    if let err { self.importLine = err; return }
                    let rep = self.applyCopyClip(rows)
                    self.importLine = rep.line
                    if let f = self.sets.first, self.currentSet == nil, rep.pins > 0 { self.select(.set(f.id)) }
                }
            }
        }
    }

    // MARK: окно

    var isOpen: Bool { window?.isVisible == true }

    func toggle(atCursor: Bool) { isOpen ? hide(restore: true) : show(atCursor: atCursor) }

    func makeWindow(offscreen: Bool = false) -> ClipPanel {
        // без рамки и заголовка: углы и обводку рисует сам вид
        let p = ClipPanel(contentRect: NSRect(x: 0, y: 0, width: ClipView.size.width, height: ClipView.size.height),
                          styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        p.isOpaque = false; p.backgroundColor = .clear; p.hasShadow = true
        p.isMovableByWindowBackground = true; p.isReleasedWhenClosed = false
        p.hidesOnDeactivate = false; p.becomesKeyOnlyIfNeeded = false
        p.level = isTest ? .normal : .floating
        p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        let host = NSHostingView(rootView: KitRoot { ClipView(c: self) }
            .environmentObject(Kit.shared).environmentObject(Kit.shared.theme).environmentObject(Kit.shared.lang))
        p.contentView = host
        p.setContentSize(ClipView.size)
        if offscreen { p.offscreen = true; p.ignoresMouseEvents = true; p.setFrameOrigin(NSPoint(x: -7000, y: -7000)) }
        return p
    }

    func show(atCursor: Bool) {
        if window == nil {
            let p = makeWindow()
            p.onClose = { [weak self] in self?.hide(restore: true) }
            NotificationCenter.default.addObserver(forName: NSWindow.didResignKeyNotification, object: p, queue: .main) { [weak self] _ in
                // ушли в другое окно — прячемся, как CopyClip (черновик правки остаётся)
                MainActor.assumeIsolated {
                    guard let self, self.isOpen, !self.modalOpen, !self.isTest else { return }
                    self.hide(restore: false)
                }
            }
            window = p
        }
        guard let p = window else { return }
        cursor = 0
        sheet = nil
        focusTick += 1
        if isTest {
            // проверка: окно позади всех, без фокуса, по центру экрана
            p.center()
            p.orderBack(nil)
            return
        }
        previousApp = NSWorkspace.shared.frontmostApplication
        let size = p.frame.size
        let button = (NSApp.delegate as? KitMenuBarOwner)?.menuBar?.item.button
        if !atCursor, let bw = button?.window, (NSApp.delegate as? KitMenuBarOwner)?.menuBar?.item.isVisible == true {
            let f = bw.frame
            let vf = (bw.screen ?? NSScreen.main)?.visibleFrame ?? .zero
            p.setFrameOrigin(NSPoint(x: min(max(f.midX - size.width / 2, vf.minX + 8), vf.maxX - size.width - 8), y: f.minY - size.height - 6))
        } else {
            let m = NSEvent.mouseLocation
            let vf = (NSScreen.screens.first { $0.frame.contains(m) } ?? NSScreen.main)?.visibleFrame ?? .zero
            p.setFrameOrigin(NSPoint(x: min(max(m.x - size.width / 2, vf.minX + 12), vf.maxX - size.width - 12),
                                     y: min(max(m.y - size.height - 14, vf.minY + 12), vf.maxY - size.height - 12)))
        }
        // программу НЕ активируем (панель без активации), поэтому вставка уйдёт туда, где вы были
        p.makeKeyAndOrderFront(nil)
        if monitor == nil {
            monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] e in
                MainActor.assumeIsolated { self?.key(e) ?? e }
            }
        }
    }

    var modalOpen = false

    func hide(restore: Bool) {
        window?.orderOut(nil)
        if let m = monitor { NSEvent.removeMonitor(m); monitor = nil }
        if restore, NSApp.isActive, let a = previousApp, a.bundleIdentifier != Bundle.main.bundleIdentifier { a.activate() }
        query = ""
        save()
    }

    /// Настройки программы — окно основы (окно истории прячется)
    func openSettings() {
        hide(restore: false)
        Kit.shared.showSettings("general")
    }

    /// Выбор папки для новой строки «cd <папка> && <программа>»
    func pickFolder() {
        guard draft != nil else { return }
        let op = NSOpenPanel()
        op.canChooseDirectories = true; op.canChooseFiles = false; op.allowsMultipleSelection = false; op.canCreateDirectories = false
        let cur = Clip.folder(draft?.text ?? "").map { $0.replacingOccurrences(of: "~", with: NSHomeDirectory(), options: .anchored) }
        op.directoryURL = URL(fileURLWithPath: cur ?? d.string(forKey: "clip.lastFolder") ?? NSHomeDirectory())
        op.prompt = L("clip.ed.pick.prompt")
        modalOpen = true
        NSApp.activate(ignoringOtherApps: true)
        let ok = op.runModal() == .OK
        modalOpen = false
        window?.makeKeyAndOrderFront(nil)
        guard ok, let u = op.url else { return }
        d.set(u.deletingLastPathComponent().path, forKey: "clip.lastFolder")
        applyFolder(u.path)
    }

    /// Папка выбрана → «cd <папка>/ && <команда программы>», название — по папке, если пусто
    func applyFolder(_ path: String) {
        guard var dr = draft else { return }
        var p = path.hasPrefix(NSHomeDirectory() + "/") ? "~" + path.dropFirst(NSHomeDirectory().count) : path
        if !p.hasSuffix("/") { p += "/" }
        // пробел в пути — в кавычках, но «~/» снаружи (иначе оболочка не развернёт ~)
        let q = !p.contains(" ") ? p : p.hasPrefix("~/") ? "~/\"" + p.dropFirst(2) + "\"" : "\"" + p + "\""
        let t = dr.tool ?? .claude
        dr.text = "cd \(q) && " + t.command(d)
        dr.tool = t
        if dr.title.trimmingCharacters(in: .whitespaces).isEmpty { dr.title = Clip.autoTitle(dr.text) }
        draft = dr
    }

    // MARK: клавиши в окне

    static let digitKeys = [kVK_ANSI_1, kVK_ANSI_2, kVK_ANSI_3, kVK_ANSI_4, kVK_ANSI_5, kVK_ANSI_6, kVK_ANSI_7, kVK_ANSI_8, kVK_ANSI_9, kVK_ANSI_0]

    func key(_ e: NSEvent) -> NSEvent? {
        guard let w = window, w.isKeyWindow, e.window === w else { return e }
        let code = Int(e.keyCode)
        let cmd = e.modifierFlags.contains(.command)
        if code == kVK_Escape {
            if sheet != nil { sheet = nil } else if draft != nil { draft = nil } else if searching { query = "" } else { hide(restore: true) }
            return nil
        }
        if draft != nil {
            if cmd && (code == kVK_Return || code == kVK_ANSI_KeypadEnter) { saveDraft(); return nil }
            return e
        }
        if sheet != nil { return e }
        let list = rows
        switch code {
        case kVK_DownArrow: cursor = min(cursor + 1, max(list.count - 1, 0)); return nil
        case kVK_UpArrow: cursor = max(cursor - 1, 0); return nil
        case kVK_Return, kVK_ANSI_KeypadEnter:
            if list.indices.contains(cursor) { choose(list[cursor], paste: !cmd) }
            return nil
        default: break
        }
        if cmd, let n = Clip.digitKeys.firstIndex(of: code) {
            if list.indices.contains(n) { choose(list[n], paste: true) }
            return nil
        }
        if cmd && code == kVK_Delete, list.indices.contains(cursor) {
            let r = list[cursor]
            if let p = r.pin { deletePin(p.id) } else if let en = r.entry { deleteEntry(en.id) }
            return nil
        }
        if cmd && code == kVK_ANSI_N { if sets.isEmpty { naming = ""; sheet = .newSet } else { newDraft() }; return nil }
        if cmd && code == kVK_ANSI_Comma { openSettings(); return nil }
        if cmd && code == kVK_ANSI_F { focusTick += 1; return nil }
        return e
    }

    // MARK: состояние для проверок (только числа, без содержимого)

    func state() -> [String: Any] {
        ["clipHistory": history.count, "clipSets": sets.count, "clipPins": sets.reduce(0) { $0 + $1.pins.count },
         "clipLimit": limit, "clipHotkey": hotkey?.combo.display ?? "", "clipHotkeyActive": hotkey?.active ?? false,
         "clipOpen": isOpen, "clipDir": dir, "clipAutoApprove": autoApprove, "clipStatusIcon": showStatusIcon,
         "clipCommands": Dictionary(uniqueKeysWithValues: ClipTool.allCases.map { ($0.rawValue, $0.command(d)) }),
         "clipCopyClipFound": Clip.copyClipFound != nil]
    }
}
