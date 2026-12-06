// Счётчик трафика: сколько сейчас идёт через интернет весь Mac — браузер, загрузки, обновления, iCloud, терминал.
// (код взят из модуля «Трафик» Помощника DStudio, 14.11.2026, и доработан для отдельной программы)
//
// Ничего не скачиваем и не меряем «тестом скорости»: macOS сама считает байты на каждом сетевом интерфейсе.
// Раз в секунду берём эти счётчики (sysctl NET_RT_IFLIST2, 64-битные) и смотрим разницу ПО КАЖДОМУ интерфейсу:
// интерфейс, который только что появился (вставили телефон, включили Wi-Fi), в эту секунду не считается —
// иначе его прошлые байты попали бы в расход разом. Считаем только настоящие выходы в сеть: en* (Wi-Fi, кабель,
// телефон по USB и Bluetooth) и pdp_ip* (сотовый модем). lo0, utun (VPN — тот же трафик ещё раз), awdl/llw (AirDrop),
// bridge — нет, чтобы не считать дважды.
//
// Итоги: за сегодня, за месяц и (новое в программе) прошлые месяцы — первого числа итог месяца уходит в историю,
// а не пропадает. Всё хранится только в настройках программы на этом Mac.
import AppKit
import Network
import SwiftUI

struct IfSample: Equatable { var rx: UInt64; var tx: UInt64 }

/// Счётчики интерфейсов, которые сейчас включены (только en*, pdp_ip*)
func readInterfaces() -> [String: IfSample] {
    var mib: [Int32] = [CTL_NET, PF_ROUTE, 0, 0, NET_RT_IFLIST2, 0]
    var len = 0
    guard sysctl(&mib, 6, nil, &len, nil, 0) == 0, len > 0 else { return [:] }
    var buf = [UInt8](repeating: 0, count: len)
    guard sysctl(&mib, 6, &buf, &len, nil, 0) == 0 else { return [:] }
    var out: [String: IfSample] = [:]
    var off = 0
    buf.withUnsafeBytes { raw in
        while off + MemoryLayout<if_msghdr>.size <= len {
            let base = raw.baseAddress!.advanced(by: off)
            let hdr = base.load(as: if_msghdr.self)
            let msglen = Int(hdr.ifm_msglen)
            if msglen <= 0 { break }
            if Int32(hdr.ifm_type) == RTM_IFINFO2 {
                let h2 = base.load(as: if_msghdr2.self)
                var name = [CChar](repeating: 0, count: Int(IFNAMSIZ))
                if if_indextoname(UInt32(h2.ifm_index), &name) != nil {
                    let n = String(cString: name)
                    let up = (h2.ifm_flags & IFF_UP) != 0 && (h2.ifm_flags & IFF_LOOPBACK) == 0
                    if up && (n.hasPrefix("en") || n.hasPrefix("pdp_ip")) {
                        out[n] = IfSample(rx: h2.ifm_data.ifi_ibytes, tx: h2.ifm_data.ifi_obytes)
                    }
                }
            }
            off += msglen
        }
    }
    return out
}

/// Разница между двумя замерами: только интерфейсы, которые были в обоих; счётчик пошёл назад — 0 (интерфейс перезапустился)
func delta(_ a: [String: IfSample], _ b: [String: IfSample]) -> (rx: Double, tx: Double) {
    var rx = 0.0, tx = 0.0
    for (n, s) in b {
        guard let p = a[n] else { continue }
        if s.rx >= p.rx { rx += Double(s.rx - p.rx) }
        if s.tx >= p.tx { tx += Double(s.tx - p.tx) }
    }
    return (rx, tx)
}

// MARK: тип подключения

enum NetKind: String {
    case none, wifi, phoneUSB, phoneWiFi, phoneBT, cable, vpn

    var isPhone: Bool { self == .phoneUSB || self == .phoneWiFi || self == .phoneBT }
    var title: String { let k = "kind." + rawValue; return L(k) }
    var symbol: String {
        switch self {
        case .none: return "wifi.slash"
        case .wifi: return "wifi"
        case .phoneUSB: return "iphone.gen3"
        case .phoneWiFi: return "personalhotspot"
        case .phoneBT: return "iphone.radiowaves.left.and.right"
        case .cable: return "cable.connector"
        case .vpn: return "lock.shield"
        }
    }

    /// Чем Mac выходит в интернет — по интерфейсу основного маршрута.
    /// port — имя порта из «networksetup -listallhardwareports» («Wi-Fi», «iPhone USB», «Bluetooth PAN», «Thunderbolt Ethernet»…);
    /// expensive — macOS сама помечает так сотовую связь и точку доступа телефона; 172.20.10.x — сеть точки доступа iPhone.
    static func classify(iface: String?, port: String, expensive: Bool, ipv4: String?) -> NetKind {
        guard let i = iface, !i.isEmpty else { return .none }
        if i.hasPrefix("utun") || i.hasPrefix("ipsec") || i.hasPrefix("ppp") { return .vpn }
        if i.hasPrefix("pdp_ip") { return .phoneUSB }
        let p = port.lowercased()
        if p.contains("iphone") || p.contains("ipad") || p.contains("android") || p.contains("rndis") { return .phoneUSB }
        if p.contains("bluetooth") { return .phoneBT }
        if p == "wi-fi" || p == "airport" {
            return expensive || (ipv4?.hasPrefix("172.20.10.") ?? false) ? .phoneWiFi : .wifi
        }
        if expensive { return .phoneUSB }   // неизвестный адаптер, но macOS считает его мобильным
        return .cable
    }
}

/// Интерфейс основного маршрута (как «route -n get default»)
func defaultInterface() -> String? {
    let (_, r) = run("/sbin/route", ["-n", "get", "default"], timeout: 2)
    return r.split(separator: "\n").first(where: { $0.contains("interface:") })?.split(separator: ":").last?
        .trimmingCharacters(in: .whitespaces)
}

/// Имя порта для интерфейса: en0 → «Wi-Fi», en5 → «iPhone USB»
func hardwarePort(_ iface: String) -> String {
    let (_, hw) = run("/usr/sbin/networksetup", ["-listallhardwareports"], timeout: 3)
    var port = ""
    for l in hw.split(separator: "\n") {
        if l.hasPrefix("Hardware Port:") { port = l.replacingOccurrences(of: "Hardware Port: ", with: "") }
        if l == "Device: \(iface)" { return port }
    }
    return ""
}

/// IPv4-адрес интерфейса
func ipv4(of iface: String) -> String? {
    var list: UnsafeMutablePointer<ifaddrs>?
    guard getifaddrs(&list) == 0, let first = list else { return nil }
    defer { freeifaddrs(list) }
    var p: UnsafeMutablePointer<ifaddrs>? = first
    while let a = p {
        if String(cString: a.pointee.ifa_name) == iface, let sa = a.pointee.ifa_addr, sa.pointee.sa_family == UInt8(AF_INET) {
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            if getnameinfo(sa, socklen_t(sa.pointee.sa_len), &host, socklen_t(host.count), nil, 0, NI_NUMERICHOST) == 0 {
                return String(cString: host)
            }
        }
        p = a.pointee.ifa_next
    }
    return nil
}

// MARK: итоги

struct MonthTotal: Equatable {
    let key: String          // «2026-11»
    var down: Double
    var up: Double
    var total: Double { down + up }

    var date: Date? {
        let p = key.split(separator: "-").compactMap { Int($0) }
        guard p.count == 2 else { return nil }
        return Calendar(identifier: .gregorian).date(from: DateComponents(year: p[0], month: p[1], day: 1))
    }
    /// «Ноябрь» / «Ноябрь 2025» на языке программы
    func title(now: Date = Date()) -> String {
        guard let d = date else { return key }
        let f = DateFormatter()
        f.locale = currentLanguage.locale
        let sameYear = Calendar(identifier: .gregorian).component(.year, from: d) == Calendar(identifier: .gregorian).component(.year, from: now)
        f.setLocalizedDateFormatFromTemplate(sameYear ? "LLLL" : "LLLL yyyy")
        let s = f.string(from: d)
        return s.prefix(1).uppercased() + s.dropFirst()
    }
}

enum BarMode: String, CaseIterable { case always, active, icon }

@MainActor
final class TrafficMeter: ObservableObject {
    /// байт/с
    @Published private(set) var down: Double = 0
    @Published private(set) var up: Double = 0
    /// последние 60 секунд (байт/с: загрузка, отдача) — график в панели
    @Published private(set) var history: [(Double, Double)] = []
    @Published private(set) var kind: NetKind = .none
    @Published private(set) var portName = ""
    /// демонстрация для снимков: настоящие счётчики не читаются
    @Published private(set) var demo: String?
    var onTick: () -> Void = {}

    private var last: [String: IfSample]?
    private var lastAt = Date()
    private var timer: Timer?
    private var kindAt = Date.distantPast
    private var expensive = false
    private let monitor = NWPathMonitor()
    var clock: () -> Date = { Date() }

    var d: UserDefaults { Kit.shared.defaults }

    // MARK: настройки и итоги (в настройках программы)
    var barMode: BarMode {
        get { BarMode(rawValue: d.string(forKey: "traffic.bar") ?? "") ?? .always }
        set { d.set(newValue.rawValue, forKey: "traffic.bar"); objectWillChange.send(); onTick() }
    }
    var todayDown: Double { isToday ? d.double(forKey: "traffic.todayDown") : 0 }
    var todayUp: Double { isToday ? d.double(forKey: "traffic.todayUp") : 0 }
    /// самая высокая скорость загрузки за сегодня, байт/с
    var todayPeak: Double { isToday ? d.double(forKey: "traffic.todayPeak") : 0 }
    var monthDown: Double { isMonth ? d.double(forKey: "traffic.monthDown") : 0 }
    var monthUp: Double { isMonth ? d.double(forKey: "traffic.monthUp") : 0 }
    var currentMonth: MonthTotal { MonthTotal(key: monthKey(clock()), down: monthDown, up: monthUp) }

    /// прошлые месяцы, новые сверху (до 36)
    var pastMonths: [MonthTotal] {
        let raw = d.array(forKey: "traffic.months") as? [[String: Any]] ?? []
        return raw.compactMap { r in
            guard let k = r["m"] as? String else { return nil }
            return MonthTotal(key: k, down: r["d"] as? Double ?? 0, up: r["u"] as? Double ?? 0)
        }.sorted { $0.key > $1.key }
    }
    private func savePast(_ m: [MonthTotal]) {
        d.set(m.sorted { $0.key > $1.key }.prefix(36).map { ["m": $0.key, "d": $0.down, "u": $0.up] }, forKey: "traffic.months")
    }
    func clearHistory() { d.removeObject(forKey: "traffic.months"); objectWillChange.send() }

    private var isToday: Bool { d.string(forKey: "traffic.day") == dayKey(clock()) }
    private var isMonth: Bool { d.string(forKey: "traffic.month") == monthKey(clock()) }
    func dayKey(_ t: Date) -> String { let c = Calendar.current.dateComponents([.year, .month, .day], from: t); return String(format: "%04d-%02d-%02d", c.year!, c.month!, c.day!) }
    func monthKey(_ t: Date) -> String { let c = Calendar.current.dateComponents([.year, .month], from: t); return String(format: "%04d-%02d", c.year!, c.month!) }

    // MARK: работа

    func start() {
        last = readInterfaces(); lastAt = clock()
        monitor.pathUpdateHandler = { [weak self] path in
            let exp = path.isExpensive
            DispatchQueue.main.async { MainActor.assumeIsolated { self?.expensive = exp; self?.kindAt = .distantPast } }
        }
        monitor.start(queue: .global(qos: .utility))
        timer = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } }
        RunLoop.main.add(timer!, forMode: .common)
    }

    func stop() { timer?.invalidate(); monitor.cancel() }

    func tick() {
        if demo != nil { return }
        let now = clock(), c = readInterfaces()
        ingest(c, at: now)
        if now.timeIntervalSince(kindAt) > 30 {   // подключение меняется редко — раз в 30 с или сразу, когда macOS сказала, что сеть сменилась
            kindAt = now
            let exp = expensive
            DispatchQueue.global().async {
                let i = defaultInterface()
                let port = i.map(hardwarePort) ?? ""
                let k = NetKind.classify(iface: i, port: port, expensive: exp, ipv4: i.flatMap(ipv4(of:)))
                DispatchQueue.main.async { MainActor.assumeIsolated { if self.demo == nil { self.kind = k; self.portName = port; self.onTick() } } }
            }
        }
        onTick()
    }

    /// Новый замер счётчиков: скорость, график, итоги дня и месяца
    func ingest(_ c: [String: IfSample], at now: Date) {
        let dt = now.timeIntervalSince(lastAt)
        if let l = last, dt > 0.2 {
            let (dr, dtx) = delta(l, c)
            down = dr / dt; up = dtx / dt
            history.append((down, up)); if history.count > 60 { history.removeFirst(history.count - 60) }
            add(dr, dtx, peak: down, at: now)
        }
        last = c; lastAt = now
    }

    /// Прибавить к итогам; новый день — итог дня с нуля; новый месяц — прошлый месяц уходит в историю
    func add(_ dr: Double, _ dtx: Double, peak: Double, at now: Date) {
        let dk = dayKey(now), mk = monthKey(now)
        if d.string(forKey: "traffic.day") != dk {
            d.set(dk, forKey: "traffic.day"); for k in ["todayDown", "todayUp", "todayPeak"] { d.set(0.0, forKey: "traffic." + k) }
        }
        if d.string(forKey: "traffic.month") != mk {
            if let old = d.string(forKey: "traffic.month") {
                let od = d.double(forKey: "traffic.monthDown"), ou = d.double(forKey: "traffic.monthUp")
                if od + ou > 0 {
                    var past = pastMonths.filter { $0.key != old }
                    past.append(MonthTotal(key: old, down: od, up: ou))
                    savePast(past)
                }
            }
            d.set(mk, forKey: "traffic.month"); d.set(0.0, forKey: "traffic.monthDown"); d.set(0.0, forKey: "traffic.monthUp")
        }
        d.set(d.double(forKey: "traffic.todayDown") + dr, forKey: "traffic.todayDown")
        d.set(d.double(forKey: "traffic.todayUp") + dtx, forKey: "traffic.todayUp")
        d.set(d.double(forKey: "traffic.monthDown") + dr, forKey: "traffic.monthDown")
        d.set(d.double(forKey: "traffic.monthUp") + dtx, forKey: "traffic.monthUp")
        if peak > d.double(forKey: "traffic.todayPeak") { d.set(peak, forKey: "traffic.todayPeak") }
    }

    /// «сейчас что-то качается» — от 1 Мбит/с в любую сторону
    var active: Bool { down * 8 >= 1_000_000 || up * 8 >= 1_000_000 }
    var showNumbers: Bool { barMode == .always || (barMode == .active && active) }

    // MARK: числа на языке программы

    private static var nf: (String, NumberFormatter)?
    static func num(_ v: Double) -> String {
        let code = currentLanguage.code
        if nf?.0 != code {
            let f = NumberFormatter(); f.locale = currentLanguage.locale; f.numberStyle = .decimal; f.usesGroupingSeparator = false
            nf = (code, f)
        }
        let f = nf!.1
        f.maximumFractionDigits = v < 10 ? 1 : 0; f.minimumFractionDigits = v < 10 ? 1 : 0
        return f.string(from: NSNumber(value: v)) ?? "\(v)"
    }
    /// «85 Мбит/с» (на входе байт/с); совсем мало — Кбит/с
    static func mbit(_ bps: Double) -> String {
        bps * 8 < 100_000 ? L("unit.kbps", "\(Int((bps * 8 / 1000).rounded()))") : L("unit.mbps", num(bps * 8 / 1e6))
    }
    /// «10,6 МБ/с»
    static func mbyte(_ bps: Double) -> String {
        bps < 100_000 ? L("unit.kbs", "\(Int((bps / 1000).rounded()))") : L("unit.mbs", num(bps / 1e6))
    }
    static func amount(_ bytes: Double) -> String { fmtBytes(Int64(bytes)) }

    var tooltip: String {
        if kind == .none && demo == nil && down == 0 && up == 0 { return L("tip.offline") }
        return L("tip.speed", Self.mbit(down), Self.mbit(up), kind.title)
    }

    // MARK: строка меню

    private let numFont = NSFont.monospacedDigitSystemFont(ofSize: 12.5, weight: .bold)

    /// Скорость в строке меню одной строкой: цветные стрелки ↓ ↑ и жирные числа (Мбит/с), добивка «цифровыми» пробелами
    /// до 4 знаков — «2,4» и «13» занимают одинаковое место, ничего не дёргается.
    func barTitle(_ dn: Double, _ upv: Double) -> NSAttributedString {
        let out = NSMutableAttributedString()
        func pair(_ bps: Double, _ symbol: String, _ color: NSColor) {
            if let img = NSImage(systemSymbolName: symbol, accessibilityDescription: nil)?
                .withSymbolConfiguration(.init(pointSize: 12, weight: .black).applying(.init(paletteColors: [.white, color]))) {
                let a = NSTextAttachment(); a.image = img
                a.bounds = CGRect(x: 0, y: -2, width: img.size.width, height: img.size.height)
                out.append(NSAttributedString(attachment: a))
            }
            let t = Self.num(bps * 8 / 1e6)
            out.append(NSAttributedString(string: "\u{200A}" + t, attributes: [.font: numFont, .baselineOffset: 0.5]))
            out.append(NSAttributedString(string: String(repeating: "\u{2007}", count: max(0, 4 - t.count)), attributes: [.font: numFont]))
        }
        pair(dn, "arrow.down.circle.fill", .systemTeal)
        out.append(NSAttributedString(string: "\u{2002}", attributes: [.font: numFont]))
        pair(upv, "arrow.up.circle.fill", .systemPurple)
        return out
    }

    /// обновить значок строки меню
    func renderBar(_ item: NSStatusItem) {
        guard let b = item.button else { return }
        if showNumbers {
            b.image = nil
            b.attributedTitle = barTitle(down, up)
            item.length = ceil(barTitle(124_875_000, 124_875_000).size().width) + 8   // ширина под самое длинное — не дёргается
        } else {
            b.attributedTitle = NSAttributedString(string: "")
            b.image = LogoArt.menuIcon(symbol: kind == .none && demo == nil ? "wifi.slash" : "arrow.up.arrow.down")
            item.length = NSStatusItem.variableLength
        }
        b.toolTip = tooltip
    }

    // MARK: демонстрация (снимки) и проверки

    /// `demo phone|wifi|offline|idle|fresh|live` — подставить правдоподобные данные (без сети), `live` — снова настоящие счётчики
    func setDemo(_ s: String) {
        if s == "live" { demo = nil; last = readInterfaces(); lastAt = clock(); kindAt = .distantPast; history = []; onTick(); return }
        demo = s
        let now = clock()
        let cal = Calendar.current
        func past(_ months: Int, _ gb: Double, _ upShare: Double) -> MonthTotal {
            let t = cal.date(byAdding: .month, value: -months, to: now)!
            return MonthTotal(key: monthKey(t), down: gb * 1e9 * (1 - upShare), up: gb * 1e9 * upShare)
        }
        if s == "fresh" { d.removeObject(forKey: "traffic.months") }   // первый месяц работы: истории ещё нет
        else { savePast([past(1, 38.4, 0.12), past(2, 41.7, 0.1), past(3, 29.3, 0.15), past(4, 33.0, 0.11)]) }
        d.set(dayKey(now), forKey: "traffic.day"); d.set(monthKey(now), forKey: "traffic.month")
        var dn = 0.0, upv = 0.0
        switch s {
        case "wifi":
            kind = .wifi; portName = "Wi-Fi"; dn = 6_100_000; upv = 410_000
            set(today: (2.9e9, 0.31e9, 11_800_000), month: (21.6e9, 2.4e9))
        case "offline":
            kind = .none; portName = ""
            set(today: (0.42e9, 0.05e9, 3_100_000), month: (9.8e9, 1.1e9))
        case "idle", "fresh":
            kind = .phoneUSB; portName = "iPhone USB"; dn = 3_000; upv = 1_200
            set(today: (0.18e9, 0.02e9, 1_900_000), month: (4.2e9, 0.5e9))
        default:   // phone: раздача с телефона по USB, идёт видеозвонок и фоновое обновление
            kind = .phoneUSB; portName = "iPhone USB"; dn = 1_560_000; upv = 285_000
            set(today: (1.27e9, 0.19e9, 5_900_000), month: (14.8e9, 1.9e9))
        }
        down = dn; up = upv
        history = (0..<60).map { i in
            if dn == 0 { return (0, 0) }
            let x = Double(i)
            let wave = 0.55 + 0.35 * sin(x / 6.5) + 0.18 * sin(x / 2.1) + (i > 40 && i < 52 ? 0.6 : 0)
            return (max(0, dn * wave), max(0, upv * (0.7 + 0.3 * cos(x / 4.0))))
        }
        if let l = history.last { history[history.count - 1] = (dn, upv); _ = l }
        objectWillChange.send(); onTick()
    }
    private func set(today: (Double, Double, Double), month: (Double, Double)) {
        d.set(today.0, forKey: "traffic.todayDown"); d.set(today.1, forKey: "traffic.todayUp"); d.set(today.2, forKey: "traffic.todayPeak")
        d.set(month.0, forKey: "traffic.monthDown"); d.set(month.1, forKey: "traffic.monthUp")
    }

    func state() -> [String: Any] {
        ["down": down, "up": up, "kind": kind.rawValue, "port": portName, "todayDown": todayDown, "todayUp": todayUp, "todayPeak": todayPeak,
         "monthDown": monthDown, "monthUp": monthUp, "pastMonths": pastMonths.map { [$0.key, $0.total] }, "barMode": barMode.rawValue,
         "showNumbers": showNumbers, "history": history.count, "demo": demo ?? ""]
    }

    // MARK: самопроверка (без сети и без настоящих итогов: всё на временном домене настроек)

    func selfTest(out: String) {
        var r: [String: Any] = [:]
        var ok = true
        func check(_ n: String, _ v: Bool, _ note: String = "") { r[n] = v ? "ok" : "FAIL \(note)"; if !v { ok = false } }
        // 1. настоящие счётчики macOS читаются (только чтение)
        let real = readInterfaces()
        check("real_counters", !real.isEmpty, "нет интерфейсов en*/pdp_ip*")  // i18n-ignore: отчёт проверки
        r["real_interfaces"] = real.keys.sorted().joined(separator: " ")
        let i = defaultInterface()
        r["real_kind"] = NetKind.classify(iface: i, port: i.map(hardwarePort) ?? "", expensive: expensive, ipv4: i.flatMap(ipv4(of:))).rawValue
        // 2. разница по интерфейсам: новый интерфейс не считается, счётчик назад — 0
        let a = ["en0": IfSample(rx: 1000, tx: 500)]
        let b = ["en0": IfSample(rx: 3000, tx: 900), "en7": IfSample(rx: 9_000_000_000, tx: 1)]
        let dl = delta(a, b)
        check("delta_new_iface_ignored", dl.rx == 2000 && dl.tx == 400, "\(dl)")
        let dz = delta(["en0": IfSample(rx: 5000, tx: 5000)], ["en0": IfSample(rx: 10, tx: 20)])
        check("delta_counter_reset", dz.rx == 0 && dz.tx == 0, "\(dz)")
        // 3. тип подключения
        check("kind_iphone_usb", NetKind.classify(iface: "en8", port: "iPhone USB", expensive: false, ipv4: "172.20.10.3") == .phoneUSB)
        check("kind_hotspot_wifi", NetKind.classify(iface: "en0", port: "Wi-Fi", expensive: false, ipv4: "172.20.10.4") == .phoneWiFi)
        check("kind_expensive_wifi", NetKind.classify(iface: "en0", port: "Wi-Fi", expensive: true, ipv4: "192.168.43.10") == .phoneWiFi)
        check("kind_home_wifi", NetKind.classify(iface: "en0", port: "Wi-Fi", expensive: false, ipv4: "192.168.1.5") == .wifi)
        check("kind_bt", NetKind.classify(iface: "en9", port: "Bluetooth PAN", expensive: true, ipv4: nil) == .phoneBT)
        check("kind_cable", NetKind.classify(iface: "en5", port: "Thunderbolt Ethernet", expensive: false, ipv4: "10.0.0.2") == .cable)
        check("kind_vpn", NetKind.classify(iface: "utun4", port: "", expensive: false, ipv4: nil) == .vpn)
        check("kind_none", NetKind.classify(iface: nil, port: "", expensive: false, ipv4: nil) == .none)
        // 4. итоги, смена дня и месяца — на копии настроек: сохраняем и возвращаем всё
        let keys = ["traffic.day", "traffic.month", "traffic.todayDown", "traffic.todayUp", "traffic.todayPeak", "traffic.monthDown", "traffic.monthUp", "traffic.months"]
        let saved = keys.map { d.object(forKey: $0) }
        let savedDemo = demo, savedLast = last, savedAt = lastAt, savedHist = history
        demo = "selftest"
        defer {
            for (k, v) in zip(keys, saved) { if let v { d.set(v, forKey: k) } else { d.removeObject(forKey: k) } }
            demo = savedDemo; last = savedLast; lastAt = savedAt; history = savedHist; clock = { Date() }
        }
        for k in keys { d.removeObject(forKey: k) }
        let cal = Calendar.current
        let t0 = cal.date(from: DateComponents(year: 2026, month: 11, day: 30, hour: 23, minute: 59, second: 50))!
        clock = { t0 }
        last = ["en0": IfSample(rx: 0, tx: 0)]; lastAt = t0
        ingest(["en0": IfSample(rx: 10_000_000, tx: 1_000_000)], at: t0.addingTimeInterval(1))
        check("speed", abs(down - 10_000_000) < 1 && abs(up - 1_000_000) < 1, "\(down) \(up)")
        check("today_total", todayDown == 10_000_000 && todayUp == 1_000_000)
        check("peak", todayPeak == 10_000_000)
        ingest(["en0": IfSample(rx: 12_000_000, tx: 1_500_000)], at: t0.addingTimeInterval(2))
        check("peak_keeps_max", todayPeak == 10_000_000 && todayDown == 12_000_000)
        check("month_total", monthDown == 12_000_000 && monthUp == 1_500_000)
        // новый день и новый месяц (1 декабря): день и месяц с нуля, ноябрь — в истории
        let t1 = t0.addingTimeInterval(20)
        clock = { t1 }
        ingest(["en0": IfSample(rx: 13_000_000, tx: 1_600_000)], at: t1)
        check("new_day_resets", todayDown == 1_000_000 && todayUp == 100_000, "\(todayDown)")
        check("new_month_resets", monthDown == 1_000_000 && monthUp == 100_000, "\(monthDown)")
        let pm = pastMonths
        check("past_month_kept", pm.count == 1 && pm[0].key == "2026-11" && pm[0].down == 12_000_000 && pm[0].up == 1_500_000, "\(pm)")
        // программа не работала весь январь: в феврале декабрь тоже в истории, пустой январь не пишется
        let t2 = cal.date(from: DateComponents(year: 2027, month: 2, day: 3, hour: 10))!
        clock = { t2 }
        ingest(["en0": IfSample(rx: 14_000_000, tx: 1_700_000)], at: t2)
        let pm2 = pastMonths
        check("gap_months", pm2.map(\.key) == ["2026-12", "2026-11"], "\(pm2.map(\.key))")
        check("month_title_year", pm2[1].title(now: t2).contains("2026"), pm2[1].title(now: t2))
        // история не растёт бесконечно
        savePast((0..<50).map { MonthTotal(key: String(format: "20%02d-01", $0), down: 1, up: 1) })
        check("history_capped", pastMonths.count == 36)
        // 5. график — не больше 60 точек
        for k in 0..<70 { ingest(["en0": IfSample(rx: 14_000_000 + UInt64(k) * 1000, tx: 1_700_000)], at: t2.addingTimeInterval(Double(k + 1))) }
        check("graph_60", history.count == 60)
        // 6. числа на языке программы
        check("num_format", !Self.num(2.5).isEmpty && Self.num(12.4) == "12", Self.num(12.4))
        r["ALL"] = ok ? "ok" : "FAIL"
        if let data = try? JSONSerialization.data(withJSONObject: r, options: [.prettyPrinted, .sortedKeys]) { try? data.write(to: URL(fileURLWithPath: out)) }
    }
}

// MARK: график за последнюю минуту (SpeedGraph из Помощника, в цветах темы)

struct SpeedGraph: View {
    let points: [(Double, Double)]
    var body: some View {
        GeometryReader { g in
            let maxV = max(points.map { max($0.0, $0.1) }.max() ?? 0, 125_000)   // шкала не меньше 1 Мбит/с — тишина выглядит тишиной
            let n = max(points.count - 1, 1)
            let x = { (i: Int) in g.size.width * CGFloat(i + 60 - points.count) / 59 }
            let y = { (v: Double) in 2 + (g.size.height - 4) * (1 - CGFloat(v / maxV)) }
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous).fill(DS.text.opacity(0.04))
                // сетка: половина шкалы
                Path { p in p.move(to: CGPoint(x: 0, y: g.size.height / 2)); p.addLine(to: CGPoint(x: g.size.width, y: g.size.height / 2)) }
                    .stroke(DS.line, style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
                if points.count > 1 {
                    Path { p in
                        p.move(to: CGPoint(x: x(0), y: g.size.height))
                        for (i, v) in points.enumerated() { p.addLine(to: CGPoint(x: x(i), y: y(v.0))) }
                        p.addLine(to: CGPoint(x: x(n), y: g.size.height)); p.closeSubpath()
                    }.fill(LinearGradient(colors: [Graph.down.opacity(0.55), Graph.down.opacity(0.06)], startPoint: .top, endPoint: .bottom))
                    Path { p in
                        for (i, v) in points.enumerated() { i == 0 ? p.move(to: CGPoint(x: x(i), y: y(v.0))) : p.addLine(to: CGPoint(x: x(i), y: y(v.0))) }
                    }.stroke(Graph.down, lineWidth: 1.4)
                    Path { p in
                        for (i, v) in points.enumerated() { i == 0 ? p.move(to: CGPoint(x: x(i), y: y(v.1))) : p.addLine(to: CGPoint(x: x(i), y: y(v.1))) }
                    }.stroke(Graph.up, lineWidth: 1.4)
                }
            }
            .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
        }
    }
}

/// цвета загрузки и отдачи — те же, что у стрелок в строке меню
enum Graph {
    static let down = Color(nsColor: .systemTeal)
    static let up = Color(nsColor: .systemPurple)
}
