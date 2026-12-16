// DS ClipStack («Буфер») — программа строки меню на DStudioKit: история буфера обмена и наборы строк/команд.
// Клик по значку или ⌃⌘V (меняется в «Основное») — окно у курсора. «Универсальный доступ» — чтобы вставить ⌘V за вас
// (без него строка только копируется) — выдаётся в мастере первого запуска.
import AppKit
import Carbon
import SwiftUI

let SYMBOL = "list.clipboard.fill"
let MENU_SYMBOL = "paperclip"
let TAGLINE = "app.tagline"
let FEED = "https://dstudio.com.ua/soft/ds-clipstack/latest.json"

@main
final class AppDelegate: NSObject, NSApplicationDelegate, KitMenuBarOwner {
    var menuBar: MenuBarController?
    var clip: Clip!

    static func main() {
        let app = NSApplication.shared
        let name = Bundle.main.infoDictionary?["CFBundleDisplayName"] as? String ?? L("app.name")
        if MainActor.assumeIsolated({ kitHandleCLI(symbol: SYMBOL, name: name, tagline: TAGLINE) }) { return }
        let d = AppDelegate()
        app.delegate = d
        app.run()
    }

    func applicationDidFinishLaunching(_ n: Notification) {
        var cfg = KitConfig(tagline: TAGLINE, symbol: SYMBOL, updateFeed: FEED)
        cfg.features = [("clock.arrow.circlepath", "feat.history"),
                        ("folder.fill", "feat.sets"),
                        ("lock.shield.fill", "feat.private")]
        cfg.permissions = [.accessibility(why: "perm.ax.why")]
        cfg.generalPane = { [unowned self] in AnyView(ClipSettings(c: self.clip)) }
        cfg.onboardingFinish = { [unowned self] in AnyView(ClipFinish(c: self.clip)) }
        cfg.stateDump = { [unowned self] in self.clip.state() }
        Kit.start(cfg)
        clip = Clip(dir: Kit.shared.supportDir.appendingPathComponent("clipboard").path, defaults: Kit.shared.defaults, isTest: Kit.shared.isTest)
        clip.start()
        let mb = MenuBarController(icon: LogoArt.menuIcon(symbol: MENU_SYMBOL), tooltip: L("menu.tooltip", Kit.shared.name, self.clip.hotkey?.combo.display ?? "⌃⌘V")) { [unowned self] in ClipPanelContent(c: self.clip) }
        // левый клик — сразу окно истории (как CopyClip), правый — меню «Настройки / О программе / Выйти»
        mb.onLeftClick = { [weak self] in self?.clip.toggle(atCursor: false) }
        mb.item.isVisible = clip.showStatusIcon
        menuBar = mb
        clip.onStatusIcon = { [weak self] on in self?.menuBar?.item.isVisible = on }
        installHooks()
    }

    /// Значок спрятан — открыли программу из Finder / Launchpad: показать окно, а не молчать
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        if !Kit.shared.isTest { clip.show(atCursor: true) }
        return false
    }

    func applicationWillTerminate(_ n: Notification) { clip.stop(); HotKeys.shared.unregister(1) }

    /// Свои тестовые хуки (только при DSKIT_TEST=1)
    func installHooks() {
        let h = Kit.shared.hooks
        h.on("clip") { [unowned self] args in clipHook(self.clip, args) }
        h.on("close-all") { [unowned self] _ in self.clip.hide(restore: false) }
        h.on("selftest") { args in
            let out = args.first ?? NSTemporaryDirectory() + "clip-selftest.json"
            ClipSelfTest.run(out: out)
        }
        h.on("hotkey") { [unowned self] args in if args.first == "activate" { self.clip.hotkey?.activate() } }
    }
}

// MARK: панель строки меню (видна только по хуку `show panel`; левый клик открывает окно сразу)

struct ClipPanelContent: View {
    @ObservedObject var c: Clip
    var body: some View {
        VStack(spacing: 8) {
            PanelActionButton(title: L("panel.open"), subtitle: L("panel.open.sub"), symbol: "list.clipboard",
                              trailing: c.hotkey?.combo.display) { (NSApp.delegate as? KitMenuBarOwner)?.menuBar?.hide(); c.show(atCursor: false) }
        }
    }
}

// MARK: «Основное» в настройках

struct ClipSettings: View {
    @ObservedObject var c: Clip
    @ObservedObject var perms: PermissionCenter = Kit.shared.permissions
    @State private var cmds: [ClipTool: String] = [:]

    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            SettingsGroup(L("set.group")) {
                SettingsRow("keyboard", L("set.hotkey"), detail: L("set.hotkey.detail")) {
                    if let h = c.hotkey { HotKeyRecorder(setting: h) }
                }
                SettingsRow("menubar.rectangle", L("set.icon"), detail: L("set.icon.detail")) {
                    KitToggle(isOn: Binding(get: { c.showStatusIcon }, set: { c.setStatusIcon($0) }))
                }
                SettingsRow("clock.arrow.circlepath", L("set.limit"), detail: L("set.limit.detail"), divider: !perms.isGranted("accessibility")) {
                    ChoiceButtons(options: Clip.limits.map { ($0, "\($0)", "") }, selection: Binding(get: { c.limit }, set: { c.setLimit($0) }))
                }
                if !perms.isGranted("accessibility") {
                    SettingsRow("accessibility", L("set.noax"), detail: L("set.noax.detail"), divider: false) {
                        SecondaryButton(title: L("set.noax.button"), symbol: "lock.open.fill") { Kit.shared.showSettings("permissions") }
                    }
                }
            }
            SettingsGroup(L("set.sec"), footer: L("set.sec.footer")) {
                SettingsRow("key.fill", L("set.secrets"), detail: L("set.secrets.detail")) {
                    KitToggle(isOn: Binding(get: { c.skipSecrets }, set: { c.setSkipSecrets($0) }))
                }
                SettingsRow("hand.raised.fill", L("set.excluded"), detail: L("set.excluded.detail"), divider: false) { EmptyView() }
                excludedApps.padding(.horizontal, 14).padding(.bottom, 12).padding(.leading, 42)
            }
            SettingsGroup(L("set.cmds"), footer: L("set.cmds.footer")) {
                ForEach(ClipTool.allCases) { tl in cmdRow(tl) }
                SettingsRow("exclamationmark.shield.fill", L("set.auto"), detail: L("set.auto.detail"), divider: false) {
                    KitToggle(isOn: Binding(get: { c.autoApprove }, set: { c.setAutoApprove($0); cmds = [:] }))
                }
                if c.autoApprove {
                    Notice(text: L("set.auto.warn"), symbol: "exclamationmark.triangle.fill", color: DS.orange)
                        .padding(.horizontal, 14).padding(.bottom, 12)
                }
            }
            if Clip.copyClipFound != nil {
                SettingsGroup(L("set.import")) {
                    SettingsRow("square.and.arrow.down", L("set.import.title"),
                                detail: c.importLine.isEmpty ? L("set.import.detail") : c.importLine, divider: false) {
                        PrimaryButton(title: L("set.import.button"), symbol: "square.and.arrow.down", busy: c.importing) { c.importFromCopyClip() }
                    }
                }
            }
        }
    }

    func cmdRow(_ tl: ClipTool) -> some View {
        let cur = cmds[tl] ?? tl.command(c.d)
        return HStack(spacing: 10) {
            ToolBadge(tool: tl, size: 26)
            Text(tl.title).font(.system(size: 13, weight: .semibold)).frame(width: 64, alignment: .leading)
            TextField(tl.defaultCommand(c.d), text: Binding(get: { cmds[tl] ?? tl.command(c.d) }, set: { cmds[tl] = $0 }))
                .textFieldStyle(.plain).font(.system(size: 12, design: .monospaced))
                .padding(.horizontal, 9).frame(height: 28)
                .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(DS.bg))
                .overlay(RoundedRectangle(cornerRadius: 7, style: .continuous).strokeBorder(DS.line, lineWidth: 1))
                .onSubmit { save(tl) }
                .onChange(of: cmds[tl]) { _, _ in save(tl) }
            if cur.trimmingCharacters(in: .whitespaces) != tl.defaultCommand(c.d) {
                LinkText(title: L("set.cmd.reset")) { cmds[tl] = nil; c.setCommand(tl, "") }
            }
        }
        .padding(.horizontal, 14).padding(.vertical, 9)
        .overlay(alignment: .bottom) { Rectangle().fill(DS.line).frame(height: 1).padding(.leading, 50) }
    }

    func save(_ tl: ClipTool) { if let v = cmds[tl] { c.setCommand(tl, v) } }

    var excludedApps: some View {
        FlowLayout(spacing: 6) {
            ForEach(c.excluded.filter(installed), id: \.self) { b in
                HStack(spacing: 5) {
                    Text(appName(b)).font(.system(size: 11.5, weight: .medium)).lineLimit(1)
                    Button { c.setExcluded(c.excluded.filter { $0 != b }) } label: {
                        Image(systemName: "xmark").font(.system(size: 8.5, weight: .bold))
                    }
                    .buttonStyle(.plain).foregroundStyle(DS.dim).help(L("set.excluded.remove"))
                }
                .padding(.horizontal, 9).frame(height: 24)
                .background(Capsule().fill(DS.text.opacity(0.07)))
            }
            Menu {
                if runningApps.isEmpty { Text(L("set.excluded.none")) }
                ForEach(runningApps, id: \.0) { a in Button(a.1) { c.setExcluded(c.excluded + [a.0]) } }
            } label: {
                Label(L("set.excluded.add"), systemImage: "plus").font(.system(size: 11.5, weight: .semibold))
            }
            .menuStyle(.borderlessButton).fixedSize()
        }
    }

    func installed(_ bundle: String) -> Bool { NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle) != nil || bundle == "com.apple.SecurityAgent" }

    func appName(_ bundle: String) -> String {
        if bundle == "com.apple.SecurityAgent" { return L("set.excluded.macos") }
        if let u = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle) {
            return FileManager.default.displayName(atPath: u.path).replacingOccurrences(of: ".app", with: "")
        }
        return bundle
    }

    var runningApps: [(String, String)] {
        NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && $0.bundleIdentifier != nil && !c.excluded.contains($0.bundleIdentifier!) && $0.bundleIdentifier != Bundle.main.bundleIdentifier }
            .map { ($0.bundleIdentifier!, $0.localizedName ?? $0.bundleIdentifier!) }
            .sorted { $0.1.localizedCaseInsensitiveCompare($1.1) == .orderedAscending }
    }
}

struct ClipFinish: View {
    @ObservedObject var c: Clip
    var body: some View {
        VStack(spacing: 14) {
            HStack(spacing: 10) {
                Text(L("finish.press")).font(.system(size: 15)).foregroundStyle(DS.dim)
                KeyCaps(text: c.hotkey?.combo.display ?? "⌃⌘V")
                Text(L("finish.open")).font(.system(size: 15)).foregroundStyle(DS.dim)
            }
            Text(L("finish.hint"))
                .font(DS.small).foregroundStyle(DS.faint).multilineTextAlignment(.center).fixedSize(horizontal: false, vertical: true)
        }
    }
}
