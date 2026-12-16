// Окно DS ClipStack: шапка (поиск, фильтр по программе, настройки), слева «История» и наборы, справа строки / правка строки,
// внизу подсказки клавиш. Цвета — из токенов DStudioKit (лайм на графите, светлая и тёмная тема).
import AppKit
import SwiftUI

/// Нажатие: лёгкий фон, при нажатии темнее
struct PressStyle: ButtonStyle {
    var radius: CGFloat = 8
    var tint: Color = DS.text
    var base: Double = 0.06
    func makeBody(configuration: Configuration) -> some View {
        PressBody(configuration: configuration, radius: radius, tint: tint, base: base)
    }
    struct PressBody: View {
        let configuration: ButtonStyleConfiguration
        let radius: CGFloat
        let tint: Color
        let base: Double
        @State private var hover = false
        var body: some View {
            configuration.label
                .background(RoundedRectangle(cornerRadius: radius, style: .continuous)
                    .fill(tint.opacity(base >= 1 ? (configuration.isPressed ? 0.8 : hover ? 1 : 0.92) : base + (configuration.isPressed ? 0.08 : hover ? 0.05 : 0))))
                .contentShape(Rectangle())
                .onHover { hover = $0 }
                .animation(.easeOut(duration: 0.15), value: hover)
        }
    }
}

/// Строки «чипсов» с переносом
struct FlowLayout: Layout {
    var spacing: CGFloat = 6
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let w = proposal.width ?? 400
        var x: CGFloat = 0, y: CGFloat = 0, row: CGFloat = 0, maxX: CGFloat = 0
        for s in subviews {
            let z = s.sizeThatFits(.unspecified)
            if x > 0 && x + z.width > w { x = 0; y += row + spacing; row = 0 }
            x += z.width + spacing; row = max(row, z.height); maxX = max(maxX, x - spacing)
        }
        return CGSize(width: min(w, maxX), height: y + row)
    }
    func placeSubviews(in b: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = b.minX, y = b.minY, row: CGFloat = 0
        for s in subviews {
            let z = s.sizeThatFits(.unspecified)
            if x > b.minX && x + z.width > b.maxX { x = b.minX; y += row + spacing; row = 0 }
            s.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(z))
            x += z.width + spacing; row = max(row, z.height)
        }
    }
}

struct ToolBadge: View {
    let tool: ClipTool?
    var size: CGFloat = 24
    var body: some View {
        if let t = tool {
            Circle().fill(t.color).frame(width: size, height: size)
                .overlay(Image(systemName: t.symbol).font(.system(size: size * 0.46, weight: .bold)).foregroundStyle(.white))
                .help(t.title)
        } else {
            RoundedRectangle(cornerRadius: 7, style: .continuous).fill(DS.text.opacity(0.08)).frame(width: size, height: size)
                .overlay(Image(systemName: "text.alignleft").font(.system(size: size * 0.42, weight: .semibold)).foregroundStyle(DS.dim))
        }
    }
}

/// Кнопка окна: залитая лаймом (главная), красная (удалить) или спокойная
struct ClipButton: View {
    let title: String
    var icon: String? = nil
    var primary = false
    var danger = false
    var enabled = true
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            HStack(spacing: 5) {
                if let icon { Image(systemName: icon).font(.system(size: 11, weight: .bold)) }
                Text(title).font(.system(size: 12.5, weight: .semibold)).lineLimit(1)
            }
            .padding(.horizontal, 12).frame(height: 30)
            .foregroundStyle(primary ? DS.onAccent : danger ? Color.white : DS.text)
            .fixedSize()
        }
        .buttonStyle(PressStyle(radius: 9, tint: primary ? DS.accent : danger ? DS.red : DS.text, base: primary || danger ? 1 : 0.07))
        .disabled(!enabled).opacity(enabled ? 1 : 0.4)
    }
}

// MARK: - окно

struct ClipView: View {
    static let size = NSSize(width: 800, height: 580)
    @ObservedObject var c: Clip
    @ObservedObject var perms: PermissionCenter = Kit.shared.permissions
    @FocusState private var searchFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            header
            Rectangle().fill(DS.line).frame(height: 1)
            HStack(spacing: 0) {
                ClipSidebar(c: c).frame(width: 206).background(DS.sidebar)
                Rectangle().fill(DS.line).frame(width: 1)
                Group {
                    if c.draft != nil { ClipEditor(c: c) } else { ClipList(c: c) }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .overlay(alignment: .bottom) { toast }
            }
            Rectangle().fill(DS.line).frame(height: 1)
            footer
        }
        .background(DS.bg)
        .overlay { if c.sheet != nil { ClipSheetView(c: c) } }
        .frame(width: ClipView.size.width, height: ClipView.size.height)
        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(DS.text.opacity(0.12), lineWidth: 1))
        .onAppear { searchFocused = true }
        .onChange(of: c.focusTick) { _, _ in searchFocused = true }
        .animation(.easeOut(duration: 0.18), value: c.toast)
        .animation(.easeOut(duration: 0.18), value: c.sheet)
    }

    var header: some View {
        HStack(spacing: 10) {
            AppBadge(symbol: SYMBOL, size: 30)
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass").font(.system(size: 12, weight: .semibold)).foregroundStyle(DS.dim)
                TextField(L("clip.search"), text: $c.query).textFieldStyle(.plain).font(.system(size: 13.5)).focused($searchFocused)
                if c.searching {
                    Button { c.query = "" } label: { Image(systemName: "xmark.circle.fill").foregroundStyle(DS.faint) }
                        .buttonStyle(.plain).help(L("clip.search.clear"))
                }
            }
            .padding(.horizontal, 10).frame(height: 32)
            .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(DS.card))
            .overlay(RoundedRectangle(cornerRadius: 9, style: .continuous).strokeBorder(DS.line, lineWidth: 1))
            toolFilter
            Button { c.openSettings() } label: {
                Image(systemName: "gearshape.fill").font(.system(size: 13, weight: .semibold)).frame(width: 32, height: 32)
            }
            .buttonStyle(PressStyle(radius: 9, base: 0.06)).foregroundStyle(DS.dim).help(L("clip.settings.help"))
        }
        .padding(.horizontal, 14).padding(.top, 12).padding(.bottom, 10)
    }

    var toolFilter: some View {
        HStack(spacing: 2) {
            chip(nil, L("clip.filter.all"))
            ForEach(ClipTool.allCases) { tool in chip(tool, tool.title) }
        }
        .padding(2)
        .background(RoundedRectangle(cornerRadius: 9, style: .continuous).fill(DS.text.opacity(0.06)))
        .help(L("clip.filter.help"))
        .fixedSize()
    }

    func chip(_ tool: ClipTool?, _ title: String) -> some View {
        let on = c.tool == tool
        return Button { c.tool = tool } label: {
            HStack(spacing: 4) {
                if let tool { Circle().fill(tool.color).frame(width: 7, height: 7) }
                Text(title).font(.system(size: 11.5, weight: on ? .bold : .medium)).lineLimit(1)
            }
            .padding(.horizontal, 9).frame(height: 28)
            .foregroundStyle(on ? DS.onAccent : DS.text)
            .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(on ? DS.accent : Color.clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    var footer: some View {
        HStack(spacing: 14) {
            hint("↩", L("clip.hint.paste"))
            hint("⌘↩", L("clip.hint.copy"))
            hint("⌘1–0", L("clip.hint.quick"))
            hint("esc", L("clip.hint.close"))
            Spacer(minLength: 6)
            if !perms.isGranted("accessibility") {
                Button { c.hide(restore: false); Kit.shared.showSettings("permissions") } label: {
                    Label(L("clip.noax.short"), systemImage: "exclamationmark.triangle.fill").font(.system(size: 11, weight: .semibold)).lineLimit(1)
                }
                .buttonStyle(.plain).foregroundStyle(DS.orange).help(L("clip.noax.help"))
            } else {
                Text(L("clip.history.count", "\(c.history.count)", "\(c.limit)")).font(.system(size: 11)).foregroundStyle(DS.dim).lineLimit(1)
            }
        }
        .padding(.horizontal, 14).frame(height: 30)
    }

    func hint(_ keys: String, _ text: String) -> some View {
        HStack(spacing: 4) {
            Text(keys).font(.system(size: 10.5, weight: .bold, design: .rounded))
            Text(text).font(.system(size: 11)).lineLimit(1)
        }
        .foregroundStyle(DS.dim)
        .fixedSize()
    }

    @ViewBuilder var toast: some View {
        if let toast = c.toast {
            HStack(spacing: 12) {
                Image(systemName: "checkmark.circle.fill").foregroundStyle(DS.lime)
                Text(toast.text).font(.system(size: 12.5, weight: .medium)).foregroundStyle(.white).lineLimit(1)
                if let a = toast.action {
                    Button(a) { c.runToastAction() }.buttonStyle(.plain)
                        .font(.system(size: 12.5, weight: .bold)).foregroundStyle(DS.lime)
                }
            }
            .padding(.horizontal, 16).frame(height: 38)
            .background(Capsule().fill(Color(red: 0.13, green: 0.14, blue: 0.16)))
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.1), lineWidth: 0.5))
            .shadow(color: .black.opacity(0.25), radius: 12, y: 4)
            .padding(.bottom, 14).padding(.horizontal, 16)
            .transition(.move(edge: .bottom).combined(with: .opacity))
        }
    }
}

// MARK: левая колонка

struct ClipSidebar: View {
    @ObservedObject var c: Clip
    var body: some View {
        VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 2) {
                    row(icon: "clock.arrow.circlepath", name: L("clip.history"), count: c.history.count, on: !c.searching && c.section == .history) { c.select(.history) }
                    HStack {
                        Text(L("clip.sets").uppercased()).font(.system(size: 10.5, weight: .bold)).foregroundStyle(DS.faint).tracking(0.6).lineLimit(1)
                        Spacer()
                        Text("\(c.sets.count)").font(.system(size: 10.5, weight: .semibold)).foregroundStyle(DS.faint)
                    }
                    .padding(.horizontal, 10).padding(.top, 14).padding(.bottom, 4)
                    if c.sets.isEmpty {
                        Text(L("clip.sets.empty"))
                            .font(.system(size: 11.5)).foregroundStyle(DS.dim).padding(.horizontal, 10).fixedSize(horizontal: false, vertical: true)
                    }
                    ForEach(c.sets) { s in
                        row(icon: "folder.fill", name: s.name, count: s.pins.count, on: !c.searching && c.section == .set(s.id)) { c.select(.set(s.id)) }
                            .contextMenu {
                                Button(L("clip.set.newline")) { c.select(.set(s.id)); c.newDraft() }
                                Button(L("clip.set.rename")) { c.naming = s.name; c.sheet = .renameSet(s.id) }
                                Divider()
                                Button(L("clip.up")) { c.moveSet(s.id, by: -1) }.disabled(c.sets.first?.id == s.id)
                                Button(L("clip.down")) { c.moveSet(s.id, by: 1) }.disabled(c.sets.last?.id == s.id)
                                Divider()
                                Button(L("clip.set.delete"), role: .destructive) { c.sheet = .deleteSet(s.id) }
                            }
                    }
                }
                .padding(8)
            }
            Button { c.naming = ""; c.sheet = .newSet } label: {
                HStack(spacing: 6) {
                    Image(systemName: "folder.badge.plus").font(.system(size: 12, weight: .semibold))
                    Text(L("clip.set.new")).font(.system(size: 12.5, weight: .semibold)).lineLimit(1)
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 10).frame(height: 32).foregroundStyle(DS.accentInk)
            }
            .buttonStyle(PressStyle(radius: 9, base: 0.05))
            .padding(8)
        }
    }

    func row(icon: String, name: String, count: Int, on: Bool, _ act: @escaping () -> Void) -> some View {
        Button(action: act) {
            HStack(spacing: 8) {
                Image(systemName: icon).font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(on ? DS.onAccent : DS.dim).frame(width: 18)
                Text(name).font(.system(size: 13, weight: on ? .bold : .medium)).lineLimit(1)
                    .foregroundStyle(on ? DS.onAccent : DS.text)
                Spacer(minLength: 4)
                Text("\(count)").font(.system(size: 11, weight: .semibold, design: .rounded))
                    .foregroundStyle(on ? DS.onAccent.opacity(0.7) : DS.dim)
            }
            .padding(.horizontal, 10).frame(height: 30)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(on ? DS.accent : Color.clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

// MARK: правая часть: список

struct ClipList: View {
    @ObservedObject var c: Clip
    var body: some View {
        let rows = c.rows
        VStack(spacing: 0) {
            top(rows.count)
            if rows.isEmpty {
                empty
            } else {
                ScrollViewReader { proxy in
                    ScrollView {
                        LazyVStack(spacing: 3) {
                            ForEach(rows) { r in ClipRowView(c: c, r: r, on: r.index == c.cursor).id(r.id) }
                        }
                        .padding(.horizontal, 10).padding(.bottom, 10)
                    }
                    .onChange(of: c.cursor) { _, n in if rows.indices.contains(n) { proxy.scrollTo(rows[n].id) } }
                }
            }
        }
    }

    func top(_ n: Int) -> some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text(c.searching ? L("clip.search.title") : c.currentSet?.name ?? L("clip.history")).font(.system(size: 15, weight: .bold)).lineLimit(1)
                Text(subtitle(n)).font(.system(size: 11)).foregroundStyle(DS.dim).lineLimit(1)
            }
            Spacer()
            if let s = c.currentSet, !c.searching {
                ClipButton(title: L("clip.line.new"), icon: "plus", primary: true) { c.newDraft() }.help(L("clip.line.new.help", s.name))
            } else if !c.searching && !c.history.isEmpty {
                ClipButton(title: L("clip.clear"), icon: "trash") { c.sheet = .clearHistory }.help(L("clip.clear.help"))
            }
        }
        .padding(.horizontal, 16).padding(.top, 12).padding(.bottom, 8)
    }

    func subtitle(_ n: Int) -> String {
        let f = c.tool.map { " · " + L("clip.only", $0.title) } ?? ""
        if c.searching { return L("clip.found", "\(n)") + f }
        if c.currentSet != nil { return L("clip.lines", "\(n)") + f + " · " + L("clip.click.paste") }
        return L("clip.history.sub") + f + " · " + L("clip.click.paste")
    }

    var empty: some View {
        VStack(spacing: 10) {
            Spacer()
            Image(systemName: c.searching ? "magnifyingglass" : c.currentSet != nil ? "folder" : "doc.on.clipboard")
                .font(.system(size: 30, weight: .light)).foregroundStyle(DS.faint)
            Text(emptyText).font(.system(size: 13)).foregroundStyle(DS.dim).multilineTextAlignment(.center).frame(maxWidth: 360)
                .fixedSize(horizontal: false, vertical: true)
            if c.tool != nil && !c.searching {
                ClipButton(title: L("clip.filter.showall")) { c.tool = nil }
            } else if c.currentSet != nil && !c.searching {
                ClipButton(title: L("clip.line.add"), icon: "plus", primary: true) { c.newDraft() }
            } else if !c.searching && c.history.isEmpty && Clip.copyClipFound != nil && !c.isTest {
                ClipButton(title: L("clip.import.button"), icon: "square.and.arrow.down") { c.openSettings() }
            }
            Spacer()
        }
        .frame(maxWidth: .infinity)
        .padding(.horizontal, 20)
    }

    var emptyText: String {
        if c.searching { return L("clip.empty.search") }
        if let tl = c.tool { return L("clip.empty.tool", tl.title) }
        if c.currentSet != nil { return L("clip.empty.set") }
        return L("clip.empty.history")
    }
}

struct ClipRowView: View {
    @ObservedObject var c: Clip
    let r: ClipRow
    let on: Bool
    @State private var hover = false

    var body: some View {
        HStack(spacing: 10) {
            Text(r.index < 10 ? "⌘\((r.index + 1) % 10)" : "")
                .font(.system(size: 10.5, weight: .semibold, design: .rounded)).foregroundStyle(DS.faint).frame(width: 26, alignment: .leading)
            ToolBadge(tool: r.pin?.tool ?? (r.entry.flatMap { ClipTool.detect($0.text) }))
            VStack(alignment: .leading, spacing: 2) {
                if let p = r.pin {
                    HStack(spacing: 6) {
                        Text(p.title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                        if c.searching, let s = r.set {
                            Text(s.name).font(.system(size: 10, weight: .semibold)).padding(.horizontal, 6).frame(height: 16)
                                .background(Capsule().fill(DS.text.opacity(0.08))).foregroundStyle(DS.dim)
                        }
                    }
                    Text(oneLine(p.text)).font(.system(size: 11, design: .monospaced)).foregroundStyle(DS.dim).lineLimit(1).truncationMode(.middle)
                } else if let e = r.entry {
                    Text(oneLine(e.text)).font(.system(size: 12.5)).lineLimit(2)
                    Text(meta(e)).font(.system(size: 10.5)).foregroundStyle(DS.faint).lineLimit(1)
                }
            }
            Spacer(minLength: 6)
            if hover || on { actions }
        }
        .padding(.horizontal, 10).padding(.vertical, 7).frame(minHeight: 48)
        .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(on ? DS.accentSoft : hover ? DS.text.opacity(0.04) : Color.clear))
        .overlay(alignment: .leading) {
            if on { RoundedRectangle(cornerRadius: 2).fill(DS.accentInk).frame(width: 3, height: 22).padding(.leading, 1) }
        }
        .contentShape(Rectangle())
        .onTapGesture { c.choose(r, paste: true) }
        .onHover { h in hover = h; if h { c.cursor = r.index } }
        .help(r.text.count > 600 ? String(r.text.prefix(600)) + "…" : r.text)
        .contextMenu { menu }
        .animation(.easeOut(duration: 0.15), value: hover)
    }

    func oneLine(_ s: String) -> String {
        s.trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "\\s*\\n\\s*", with: " ⏎ ", options: .regularExpression)
    }

    func meta(_ e: ClipEntry) -> String {
        let s = Date().timeIntervalSince(e.at)
        let when: String
        if s < 60 { when = L("clip.justnow") }
        else if s < 86400 * 6 {
            let f = RelativeDateTimeFormatter(); f.locale = currentLanguage.locale; f.unitsStyle = .short
            when = f.localizedString(for: e.at, relativeTo: Date())
        } else {
            when = e.at.formatted(Date.FormatStyle(date: .abbreviated, time: .shortened).locale(currentLanguage.locale))
        }
        let n = e.text.count > 160 ? " · " + L("clip.chars", "\(e.text.count)") : ""
        return [e.app, when].compactMap { $0 }.joined(separator: " · ") + n
    }

    @ViewBuilder var actions: some View {
        HStack(spacing: 4) {
            if let p = r.pin, let s = r.set {
                ForEach(c.missingTools(p, in: s)) { tl in
                    Button { c.makeVariation(p, tool: tl) } label: {
                        HStack(spacing: 3) {
                            Image(systemName: "plus").font(.system(size: 9, weight: .heavy))
                            Text(tl.title).font(.system(size: 11, weight: .semibold))
                        }
                        .padding(.horizontal, 7).frame(height: 24).foregroundStyle(tl.color)
                    }
                    .buttonStyle(PressStyle(radius: 7, tint: tl.color, base: 0.12))
                    .help(L("clip.var.help", tl.title, tl.command(c.d)))
                }
                icon("pencil", L("clip.edit")) { c.editDraft(p) }
                icon("trash", L("clip.pin.delete.help")) { c.deletePin(p.id) }
            } else if let e = r.entry {
                Menu {
                    if c.sets.isEmpty { Text(L("clip.sets.none")) }
                    ForEach(pinTargets) { s in Button(s.name) { c.pinEntry(e, to: s.id) } }
                    Divider()
                    Button(L("clip.set.new.dots")) { c.naming = ""; c.sheet = .newSet }
                    Button(L("clip.pin.titled")) { c.newDraft(text: e.text, title: Clip.autoTitle(e.text)) }
                } label: {
                    Image(systemName: "pin.fill").font(.system(size: 11, weight: .semibold))
                }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize().frame(width: 28, height: 26)
                .help(L("clip.pin.help"))
                icon("xmark", L("clip.entry.delete.help")) { c.deleteEntry(e.id) }
            }
        }
    }

    /// Сначала последний набор, куда закрепляли
    var pinTargets: [ClipSet] {
        guard let last = c.lastSetID, let s = c.sets.first(where: { $0.id == last }) else { return c.sets }
        return [s] + c.sets.filter { $0.id != last }
    }

    func icon(_ sym: String, _ tip: String, _ act: @escaping () -> Void) -> some View {
        Button(action: act) { Image(systemName: sym).font(.system(size: 11, weight: .semibold)).frame(width: 26, height: 26) }
            .buttonStyle(PressStyle(radius: 7, base: 0.06)).foregroundStyle(DS.dim).help(tip)
    }

    @ViewBuilder var menu: some View {
        Button(L("clip.menu.paste")) { c.choose(r, paste: true) }
        Button(L("clip.menu.copy")) { c.choose(r, paste: false) }
        Divider()
        if let p = r.pin, let s = r.set {
            ForEach(c.missingTools(p, in: s)) { tl in Button(L("clip.menu.makefor", tl.title)) { c.makeVariation(p, tool: tl) } }
            Button(L("clip.edit.dots")) { c.editDraft(p) }
            Menu(L("clip.menu.move")) {
                ForEach(c.sets.filter { $0.id != s.id }) { other in
                    Button(other.name) {
                        c.draft = ClipDraft(pinID: p.id, setID: other.id, title: p.title, text: p.text, tool: p.tool, toolTouched: true)
                        c.saveDraft()
                    }
                }
            }
            Button(L("clip.up")) { c.movePin(p.id, by: -1) }.disabled(s.pins.first?.id == p.id || c.searching)
            Button(L("clip.down")) { c.movePin(p.id, by: 1) }.disabled(s.pins.last?.id == p.id || c.searching)
            Divider()
            Button(L("clip.delete"), role: .destructive) { c.deletePin(p.id) }
        } else if let e = r.entry {
            Menu(L("clip.pin.help")) { ForEach(pinTargets) { s in Button(s.name) { c.pinEntry(e, to: s.id) } } }
            Button(L("clip.pin.titled")) { c.newDraft(text: e.text, title: Clip.autoTitle(e.text)) }
            Divider()
            Button(L("clip.entry.delete"), role: .destructive) { c.deleteEntry(e.id) }
        }
    }
}

// MARK: правка строки

struct ClipEditor: View {
    @ObservedObject var c: Clip
    @FocusState private var titleFocused: Bool

    var body: some View {
        if let dr = c.draft {
          VStack(spacing: 0) {
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    HStack {
                        Text(dr.pinID == nil ? L("clip.ed.new") : L("clip.ed.edit")).font(.system(size: 15, weight: .bold))
                        Spacer()
                        Text(L("clip.ed.keys")).font(.system(size: 11)).foregroundStyle(DS.faint).lineLimit(1)
                    }
                    field(1, L("clip.ed.set"), L("clip.ed.set.help")) {
                        Menu {
                            ForEach(c.sets) { s in Button(s.name) { c.draft?.setID = s.id } }
                        } label: {
                            HStack(spacing: 6) {
                                Image(systemName: "folder.fill").foregroundStyle(DS.accentInk)
                                Text(c.sets.first { $0.id == dr.setID }?.name ?? L("clip.ed.set.choose")).font(.system(size: 13, weight: .semibold))
                            }
                        }
                        .menuStyle(.borderlessButton).fixedSize()
                        .padding(.horizontal, 10).frame(height: 30)
                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(DS.card))
                        .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(dr.setID == nil ? DS.orange : DS.line, lineWidth: 1))
                    }
                    field(2, L("clip.ed.tool"), L("clip.ed.tool.help")) {
                        HStack(spacing: 6) {
                            toolChip(nil, dr)
                            ForEach(ClipTool.allCases) { tl in toolChip(tl, dr) }
                        }
                    }
                    field(3, L("clip.ed.text"), L("clip.ed.text.help")) {
                        VStack(alignment: .leading, spacing: 6) {
                            TextEditor(text: Binding(get: { c.draft?.text ?? "" }, set: { v in
                                c.draft?.text = v
                                if c.draft?.toolTouched == false { c.draft?.tool = ClipTool.detect(v) }
                            }))
                            .font(.system(size: 12, design: .monospaced)).scrollContentBackground(.hidden)
                            .padding(6).frame(height: 52)
                            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(DS.card))
                            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(DS.line, lineWidth: 1))
                            HStack(spacing: 8) {
                                Button { c.pickFolder() } label: {
                                    Label(L("clip.ed.pick"), systemImage: "folder.badge.plus").font(.system(size: 11.5, weight: .semibold))
                                }
                                .buttonStyle(.plain).foregroundStyle(DS.accentInk)
                                .help(L("clip.ed.pick.help", (dr.tool ?? .claude).command(c.d)))
                                Spacer()
                                folderState(dr)
                            }
                        }
                    }
                    field(4, L("clip.ed.title"), L("clip.ed.title.help")) {
                        TextField(L("clip.ed.title.ph"), text: Binding(get: { c.draft?.title ?? "" }, set: { c.draft?.title = $0 }))
                            .textFieldStyle(.plain).font(.system(size: 13)).focused($titleFocused)
                            .padding(.horizontal, 10).frame(height: 30)
                            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(DS.card))
                            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(DS.line, lineWidth: 1))
                    }
                    preview(dr)
                }
                .padding(16)
            }
            Rectangle().fill(DS.line).frame(height: 1)
            HStack(spacing: 8) {
                if !dr.valid {
                    Label(missing(dr), systemImage: "exclamationmark.circle.fill").font(.system(size: 11.5)).foregroundStyle(DS.orange).lineLimit(1)
                }
                Spacer()
                ClipButton(title: L("common.cancel")) { c.draft = nil }
                ClipButton(title: L("clip.save"), icon: "checkmark", primary: true, enabled: dr.valid) { c.saveDraft() }
            }
            .padding(.horizontal, 16).frame(height: 52)
          }
        }
    }

    func missing(_ dr: ClipDraft) -> String {
        if dr.setID == nil { return L("clip.ed.need.set") }
        if dr.text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty { return L("clip.ed.need.text") }
        return L("clip.ed.need.title")
    }

    func field<V: View>(_ n: Int, _ title: String, _ help: String, @ViewBuilder _ content: () -> V) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text("\(n)").font(.system(size: 10.5, weight: .heavy)).foregroundStyle(DS.onAccent)
                    .frame(width: 17, height: 17).background(Circle().fill(DS.accent))
                Text(title).font(.system(size: 12.5, weight: .semibold)).lineLimit(1).fixedSize()
                Text(help).font(.system(size: 11)).foregroundStyle(DS.faint).lineLimit(1)
            }
            content()
        }
    }

    func toolChip(_ tl: ClipTool?, _ dr: ClipDraft) -> some View {
        let on = dr.tool == tl
        return Button {
            c.draft?.tool = tl
            c.draft?.toolTouched = true
            // команда «cd папка && …» — хвост меняем на команду выбранной программы
            if let tl, let text = c.draft?.text, Clip.folder(text) != nil {
                c.draft?.text = Clip.variantText(text, tl, c.d)
                if let ti = c.draft?.title, !ti.isEmpty { c.draft?.title = Clip.variantTitle(ti, tl) }
            }
        } label: {
            HStack(spacing: 6) {
                if let tl { ToolBadge(tool: tl, size: 18) } else { Image(systemName: "text.alignleft").font(.system(size: 11, weight: .semibold)) }
                Text(tl?.title ?? L("clip.ed.plaintext")).font(.system(size: 12, weight: on ? .bold : .medium)).lineLimit(1)
            }
            .padding(.horizontal, 10).frame(height: 32)
            .foregroundStyle(on ? DS.onAccent : DS.text)
            .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(on ? DS.accent : DS.card))
            .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(on ? Color.clear : DS.line, lineWidth: 1))
            .contentShape(Rectangle())
            .fixedSize()
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder func folderState(_ dr: ClipDraft) -> some View {
        // при снимках папки примеров (~/Projects/shop…) на Маке нет — отметку не показываем
        if let f = Clip.folder(dr.text), !c.isTest {
            let path = f.replacingOccurrences(of: "~", with: NSHomeDirectory(), options: .anchored)
            let ok: Bool = {
                var isDir: ObjCBool = false
                return FileManager.default.fileExists(atPath: path, isDirectory: &isDir) && isDir.boolValue
            }()
            Label(ok ? L("clip.ed.folder.ok") : L("clip.ed.folder.no"), systemImage: ok ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                .font(.system(size: 11, weight: .medium)).foregroundStyle(ok ? DS.green : DS.orange).lineLimit(1)
        }
    }

    func preview(_ dr: ClipDraft) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(L("clip.ed.preview")).font(.system(size: 11, weight: .semibold)).foregroundStyle(DS.dim)
            HStack(spacing: 10) {
                ToolBadge(tool: dr.tool)
                VStack(alignment: .leading, spacing: 2) {
                    Text(dr.title.isEmpty ? L("clip.ed.title") : dr.title).font(.system(size: 13, weight: .semibold)).lineLimit(1)
                        .foregroundStyle(dr.title.isEmpty ? DS.dim : DS.text)
                    Text(dr.text.isEmpty ? L("clip.ed.text.ph") : dr.text.replacingOccurrences(of: "\n", with: " ⏎ "))
                        .font(.system(size: 11, design: .monospaced)).foregroundStyle(DS.dim).lineLimit(1).truncationMode(.middle)
                }
                Spacer()
                if let s = c.sets.first(where: { $0.id == dr.setID }) {
                    Text(s.name).font(.system(size: 10.5, weight: .semibold)).padding(.horizontal, 7).frame(height: 18)
                        .background(Capsule().fill(DS.text.opacity(0.08))).foregroundStyle(DS.dim)
                }
            }
            .padding(10)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(DS.card))
            .overlay(RoundedRectangle(cornerRadius: 10, style: .continuous).strokeBorder(DS.line, lineWidth: 1))
        }
    }
}

// MARK: окна поверх: набор, удаление, очистка

struct ClipSheetView: View {
    @ObservedObject var c: Clip
    @FocusState private var nameFocused: Bool

    var body: some View {
        ZStack {
            Color.black.opacity(0.32).onTapGesture { c.sheet = nil }
            Group {
                switch c.sheet {
                case .newSet: nameCard(title: L("clip.set.new"), id: nil)
                case .renameSet(let id): nameCard(title: L("clip.set.rename.title"), id: id)
                case .deleteSet(let id): deleteCard(id)
                case .clearHistory: clearCard
                case nil: EmptyView()
                }
            }
            .padding(18)
            .background(RoundedRectangle(cornerRadius: 14, style: .continuous).fill(DS.panel))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(DS.line, lineWidth: 1))
            .shadow(color: .black.opacity(0.25), radius: 24, y: 8)
        }
        .transition(.opacity)
    }

    func nameCard(title: String, id: UUID?) -> some View {
        let name = c.naming.trimmingCharacters(in: .whitespacesAndNewlines)
        let taken = c.nameTaken(name, except: id)
        let ok = !name.isEmpty && !taken
        func done() {
            guard ok else { return }
            if let id { c.renameSet(id, name) } else if let nid = c.addSet(name) { c.select(.set(nid)) }
            c.sheet = nil
        }
        return VStack(alignment: .leading, spacing: 12) {
            Text(title).font(.system(size: 15, weight: .bold))
            Text(L("clip.set.new.help")).font(.system(size: 11.5)).foregroundStyle(DS.dim).fixedSize(horizontal: false, vertical: true)
            TextField(L("clip.set.name.ph"), text: $c.naming).textFieldStyle(.plain).font(.system(size: 14)).focused($nameFocused)
                .padding(.horizontal, 10).frame(height: 34)
                .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(DS.card))
                .overlay(RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(taken ? DS.orange : DS.line, lineWidth: 1))
                .onSubmit { done() }
            if taken { Text(L("clip.set.taken")).font(.system(size: 11.5)).foregroundStyle(DS.orange) }
            HStack {
                Spacer()
                ClipButton(title: L("common.cancel")) { c.sheet = nil }
                ClipButton(title: id == nil ? L("clip.create") : L("clip.save"), primary: true, enabled: ok) { done() }
            }
        }
        .frame(width: 360)
        .onAppear { nameFocused = true }
    }

    func deleteCard(_ id: UUID) -> some View {
        let s = c.sets.first { $0.id == id }
        let n = s?.pins.count ?? 0
        return VStack(alignment: .leading, spacing: 12) {
            Label(L("clip.set.delete.ask", s?.name ?? ""), systemImage: "trash.fill").font(.system(size: 15, weight: .bold)).foregroundStyle(DS.red)
            Text(n == 0 ? L("clip.set.delete.empty") : L("clip.set.delete.text", "\(n)"))
                .font(.system(size: 12)).foregroundStyle(DS.dim).fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                ClipButton(title: L("common.cancel")) { c.sheet = nil }
                ClipButton(title: L("common.remove"), danger: true) { c.sheet = nil; c.deleteSet(id) }
            }
        }
        .frame(width: 360)
    }

    var clearCard: some View {
        VStack(alignment: .leading, spacing: 12) {
            Label(L("clip.clear.ask"), systemImage: "trash.fill").font(.system(size: 15, weight: .bold)).foregroundStyle(DS.red)
            Text(L("clip.clear.text", "\(c.history.count)"))
                .font(.system(size: 12)).foregroundStyle(DS.dim).fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                ClipButton(title: L("common.cancel")) { c.sheet = nil }
                ClipButton(title: L("clip.clear.do"), danger: true) { c.sheet = nil; c.clearHistory() }
            }
        }
        .frame(width: 360)
    }
}
