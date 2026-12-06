// «Трафик» — программа строки меню на DStudioKit: сколько сейчас идёт через интернет весь Mac, сколько ушло за день,
// за месяц и в прошлые месяцы, пик дня, чем подключены (телефон по USB / Wi-Fi / Bluetooth, Wi-Fi, кабель, VPN)
// и график за последнюю минуту. Главная аудитория — кто раздаёт интернет с телефона на Mac (см. ROADMAP.md).
// Разрешения macOS не нужны, сеть не нужна (кроме проверки обновлений).
import AppKit
import SwiftUI

let SYMBOL = "arrow.up.arrow.down"
let TAGLINE = "app.tagline"
let FEED = "https://dstudio.com.ua/soft/ds-bytecontrol/latest.json"

@main
final class AppDelegate: NSObject, NSApplicationDelegate, KitMenuBarOwner {
    var menuBar: MenuBarController?
    var meter: TrafficMeter!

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
        cfg.features = [("iphone.gen3", "feat.phone"),
                        ("chart.xyaxis.line", "feat.speed"),
                        ("calendar", "feat.totals")]
        meter = TrafficMeter()
        cfg.generalPane = { [meter] in AnyView(TrafficSettings(m: meter!)) }
        cfg.onboardingFinish = { AnyView(Text(L("finish.hint"))
            .font(.system(size: 14)).foregroundStyle(DS.dim).multilineTextAlignment(.center).frame(maxWidth: 460)) }
        cfg.stateDump = { [meter] in meter!.state() }
        Kit.start(cfg)
        menuBar = MenuBarController(icon: LogoArt.menuIcon(symbol: SYMBOL), tooltip: self.meter.tooltip) { [meter] in TrafficPanel(m: meter!) }
        meter.onTick = { [weak self] in guard let self, let mb = self.menuBar else { return }; self.meter.renderBar(mb.item) }
        NotificationCenter.default.addObserver(forName: .kitLanguageChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.meter.onTick() }
        }
        meter.start()
        meter.onTick()
        let h = Kit.shared.hooks
        h.on("demo") { [meter] a in meter!.setDemo(a.first ?? "phone") }
        h.on("bar") { [meter] a in if let m = BarMode(rawValue: a.first ?? "") { meter!.barMode = m } }
        h.on("selftest") { [meter] a in meter!.selfTest(out: a.first ?? NSTemporaryDirectory() + "traffic-selftest.json") }
    }

    func applicationWillTerminate(_ n: Notification) { meter?.stop() }
}

// MARK: панель под значком

struct TrafficPanel: View {
    @ObservedObject var m: TrafficMeter
    @EnvironmentObject var kit: Kit

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            now
            graph
            HStack(spacing: 8) {
                total(L("p.today"), m.todayDown, m.todayUp, extra: m.todayPeak > 0 ? L("p.peak", TrafficMeter.mbit(m.todayPeak)) : nil)
                total(m.currentMonth.title(), m.monthDown, m.monthUp, extra: L("p.month.since", monthStart))
            }
            if !m.pastMonths.isEmpty { past }
            Text(L("p.note")).font(DS.caption).foregroundStyle(DS.faint).fixedSize(horizontal: false, vertical: true)
        }
    }

    var monthStart: String {
        let f = DateFormatter(); f.locale = currentLanguage.locale; f.setLocalizedDateFormatFromTemplate("dMMMM")
        return f.string(from: m.currentMonth.date ?? Date())
    }

    /// сейчас: скорость загрузки/отдачи и подключение
    var now: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                Image(systemName: m.kind.symbol).font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(m.kind == .none ? DS.red : m.kind.isPhone ? DS.accentInk : DS.dim)
                Text(m.kind.title).font(.system(size: 12, weight: .semibold)).lineLimit(1).minimumScaleFactor(0.85)
                Spacer(minLength: 0)
            }
            if m.kind.isPhone {
                Text(L("p.mobile")).font(DS.caption).foregroundStyle(DS.orange).fixedSize(horizontal: false, vertical: true)
                    .padding(.top, -6)
            }
            if m.kind == .none {
                Notice(text: L("p.offline"), symbol: "wifi.slash", color: DS.red)
            } else {
                HStack(alignment: .top, spacing: 8) {
                    speed(L("p.down"), m.down, "arrow.down.circle.fill", Graph.down)
                    Rectangle().fill(DS.line).frame(width: 1, height: 52)
                    speed(L("p.up"), m.up, "arrow.up.circle.fill", Graph.up)
                }
            }
        }
        .card(padding: 12, selected: false)
    }

    func speed(_ title: String, _ bps: Double, _ symbol: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 4) {
                Image(systemName: symbol).font(.system(size: 11, weight: .bold)).foregroundStyle(color)
                Text(title).font(DS.caption).foregroundStyle(DS.dim).lineLimit(1)
            }
            let mb = bps * 8 / 1e6
            HStack(alignment: .firstTextBaseline, spacing: 3) {
                Text(bps * 8 < 100_000 ? "\(Int((bps * 8 / 1000).rounded()))" : TrafficMeter.num(mb))
                    .font(.system(size: 24, weight: .bold).monospacedDigit())
                Text(bps * 8 < 100_000 ? L("unit.kbps.short") : L("unit.mbps.short")).font(DS.caption).foregroundStyle(DS.dim).lineLimit(1)
            }
            Text(TrafficMeter.mbyte(bps)).font(DS.caption).foregroundStyle(DS.faint).lineLimit(1)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    var graph: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 10) {
                Text(L("p.lastmin")).font(.system(size: 10, weight: .semibold)).tracking(0.6).foregroundStyle(DS.faint).lineLimit(1)
                Spacer(minLength: 4)
                legend(L("p.legend.down"), Graph.down)
                legend(L("p.legend.up"), Graph.up)
            }
            SpeedGraph(points: m.history).frame(height: 58)
            HStack {
                Text(L("p.scale", TrafficMeter.mbit(max(m.history.map { max($0.0, $0.1) }.max() ?? 0, 125_000))))
                Spacer()
                Text(L("p.now"))
            }
            .font(.system(size: 10)).foregroundStyle(DS.faint)
        }
    }

    func legend(_ t: String, _ c: Color) -> some View {
        HStack(spacing: 4) {
            Capsule().fill(c).frame(width: 10, height: 3)
            Text(t).font(.system(size: 10, weight: .medium)).foregroundStyle(DS.dim).lineLimit(1)
        }
    }

    func total(_ title: String, _ dn: Double, _ upv: Double, extra: String?) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(title).font(DS.caption).foregroundStyle(DS.dim).lineLimit(1)
            Text(TrafficMeter.amount(dn + upv)).font(.system(size: 18, weight: .bold).monospacedDigit()).lineLimit(1).minimumScaleFactor(0.7)
            Text(L("p.split", TrafficMeter.amount(dn), TrafficMeter.amount(upv))).font(.system(size: 10.5)).foregroundStyle(DS.dim).lineLimit(1).minimumScaleFactor(0.8)
            if let e = extra { Text(e).font(.system(size: 10.5)).foregroundStyle(DS.faint).lineLimit(2).fixedSize(horizontal: false, vertical: true) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .card(padding: 10)
    }

    var past: some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                Text(L("p.past")).font(.system(size: 10, weight: .semibold)).tracking(0.6).foregroundStyle(DS.faint)
                Spacer()
                Button { (NSApp.delegate as? KitMenuBarOwner)?.menuBar?.hide(); kit.showSettings("general") } label: {
                    Text(L("p.past.all")).font(.system(size: 11, weight: .medium)).foregroundStyle(DS.accentInk)
                }.buttonStyle(.plain).pointerOnHover()
            }
            ForEach(Array(m.pastMonths.prefix(3).enumerated()), id: \.offset) { _, p in
                HStack {
                    Text(p.title()).font(DS.small).lineLimit(1)
                    Spacer()
                    Text(TrafficMeter.amount(p.total)).font(.system(size: 12, weight: .semibold).monospacedDigit())
                }
            }
        }
        .padding(.horizontal, 2)
    }
}

// MARK: «Основное» — свои настройки

struct TrafficSettings: View {
    @ObservedObject var m: TrafficMeter
    var body: some View {
        VStack(alignment: .leading, spacing: DS.s6) {
            SettingsGroup(L("set.bar"), footer: L("set.bar.footer")) {
                VStack(alignment: .leading, spacing: 10) {
                    ChoiceButtons(options: [(BarMode.always, L("set.bar.always"), "speedometer"),
                                            (BarMode.active, L("set.bar.active"), "arrow.down.circle"),
                                            (BarMode.icon, L("set.bar.icon"), "arrow.up.arrow.down")],
                                  selection: Binding(get: { m.barMode }, set: { m.barMode = $0 }), fill: true)
                    Text(L("set.bar.\(m.barMode.rawValue).detail")).font(DS.small).foregroundStyle(DS.dim).fixedSize(horizontal: false, vertical: true)
                }
                .padding(14)
            }
            SettingsGroup(L("set.history"), footer: L("set.history.footer")) {
                VStack(alignment: .leading, spacing: 0) {
                    row(m.currentMonth, current: true)
                    if m.pastMonths.isEmpty {
                        HStack(spacing: 10) {
                            Image(systemName: "calendar.badge.clock").font(.system(size: 16)).foregroundStyle(DS.faint)
                            Text(L("set.history.empty")).font(DS.small).foregroundStyle(DS.dim).fixedSize(horizontal: false, vertical: true)
                            Spacer(minLength: 0)
                        }
                        .padding(14)
                    } else {
                        ForEach(Array(m.pastMonths.enumerated()), id: \.offset) { _, p in row(p, current: false) }
                        HStack {
                            Spacer()
                            SecondaryButton(title: L("set.history.clear"), symbol: "trash", destructive: true) { confirmClear() }
                        }
                        .padding(12)
                    }
                }
            }
        }
    }

    func row(_ p: MonthTotal, current: Bool) -> some View {
        VStack(spacing: 0) {
            HStack(spacing: 10) {
                Image(systemName: current ? "calendar.circle.fill" : "calendar").font(.system(size: 15))
                    .foregroundStyle(current ? DS.accentInk : DS.faint).frame(width: 22)
                VStack(alignment: .leading, spacing: 1) {
                    Text(p.title()).font(.system(size: 13, weight: .semibold))
                    Text(L("p.split", TrafficMeter.amount(p.down), TrafficMeter.amount(p.up))).font(DS.caption).foregroundStyle(DS.faint)
                }
                Spacer()
                if current { StatusPill(text: L("set.history.now"), symbol: "clock", kind: .ok) }
                Text(TrafficMeter.amount(p.total)).font(.system(size: 14, weight: .bold).monospacedDigit()).frame(minWidth: 70, alignment: .trailing)
            }
            .padding(.horizontal, 14).padding(.vertical, 10)
            Rectangle().fill(DS.line).frame(height: 1).padding(.leading, 46)
        }
    }

    func confirmClear() {
        if Kit.shared.isTest { m.clearHistory(); return }
        let a = NSAlert()
        a.messageText = L("set.history.clear.ask")
        a.informativeText = L("set.history.clear.text")
        a.alertStyle = .warning
        a.addButton(withTitle: L("set.history.clear"))
        a.addButton(withTitle: L("common.cancel"))
        a.buttons.first?.hasDestructiveAction = true
        if a.runModal() == .alertFirstButtonReturn { m.clearHistory() }
    }
}
