import WidgetKit
import SwiftUI

// MARK: - Timeline

struct WeekEntry: TimelineEntry {
    let date: Date
    let data: SharedWeek.Payload?
}

struct WeekProvider: TimelineProvider {
    func placeholder(in context: Context) -> WeekEntry { WeekEntry(date: .now, data: .sample) }

    func getSnapshot(in context: Context, completion: @escaping (WeekEntry) -> Void) {
        let data = SharedWeek.load()
        completion(WeekEntry(date: .now, data: context.isPreview && (data?.shifts.isEmpty ?? true) ? .sample : data))
    }

    /// One entry now, then one whenever the picture changes: midnight (a new day or week), and each of my shifts starting or ending.
    func getTimeline(in context: Context, completion: @escaping (Timeline<WeekEntry>) -> Void) {
        let data = SharedWeek.load(), now = Date.now, cal = Calendar.current
        var dates: Set<Date> = [now]
        let midnight = cal.startOfDay(for: cal.date(byAdding: .day, value: 1, to: now)!)
        dates.insert(midnight)
        for s in data?.shifts ?? [] {
            for d in [s.startDate, s.endDate] where d > now && d < midnight.addingTimeInterval(86400) { dates.insert(d) }
        }
        let entries = dates.sorted().map { WeekEntry(date: $0, data: data) }
        completion(Timeline(entries: entries, policy: .after(midnight.addingTimeInterval(86400))))
    }
}

// MARK: - Week maths

struct WeekModel {
    let today: Date
    let days: [Date]                 // Monday to Sunday of this week
    let byDay: [String: [SharedWeek.Shift]]
    let lang: String
    let signedIn: Bool
    let next: SharedWeek.Shift?      // the next shift that hasn't ended, from now on

    init(entry: WeekEntry) {
        var cal = Calendar(identifier: .iso8601)
        cal.timeZone = .current
        today = entry.date
        let start = cal.dateInterval(of: .weekOfYear, for: entry.date)?.start ?? cal.startOfDay(for: entry.date)
        days = (0..<7).compactMap { cal.date(byAdding: .day, value: $0, to: start) }
        let shifts = entry.data?.shifts ?? []
        byDay = Dictionary(grouping: shifts, by: \.day)
        lang = entry.data?.lang ?? Words.deviceLang
        signedIn = entry.data?.signedIn ?? false
        next = shifts.filter { $0.endDate > entry.date }.min { $0.start < $1.start }
    }

    func key(_ d: Date) -> String { Fmt.key.string(from: d) }
    func shifts(on d: Date) -> [SharedWeek.Shift] { byDay[key(d)] ?? [] }
    var weekCount: Int { days.reduce(0) { $0 + shifts(on: $1).count } }
    func isToday(_ d: Date) -> Bool { Calendar.current.isDate(d, inSameDayAs: today) }
    func isPast(_ d: Date) -> Bool { !isToday(d) && d < today }
    var w: Words { Words(lang: lang) }
}

// MARK: - Words and formats

struct Words {
    let lang: String
    static var deviceLang: String {
        let c = Locale.current.language.languageCode?.identifier ?? "en"
        return ["pt", "es"].contains(c) ? c : "en"
    }
    var locale: Locale { Locale(identifier: lang == "pt" ? "pt_PT" : lang == "es" ? "es_ES" : "en_GB") }
    private func t(_ en: String, _ es: String, _ pt: String) -> String { lang == "pt" ? pt : lang == "es" ? es : en }
    var myWeek: String { t("My week", "Mi semana", "A minha semana") }
    var next: String { t("Next shift", "Próximo turno", "Próximo turno") }
    var now: String { t("On shift now", "De turno ahora", "De turno agora") }
    var none: String { t("No shifts this week", "Sin turnos esta semana", "Sem turnos esta semana") }
    var noneUpcoming: String { t("No upcoming shifts", "Sin turnos próximos", "Sem turnos próximos") }
    var open: String { t("Open Swapecito to see your shifts", "Abre Swapecito para ver tus turnos", "Abre a Swapecito para ver os teus turnos") }
    var asked: String { t("Swap asked", "Cambio pedido", "Troca pedida") }
    var description: String { t("Your shifts this week.", "Tus turnos de esta semana.", "Os teus turnos desta semana.") }
    func count(_ n: Int) -> String {
        n == 1 ? t("1 shift", "1 turno", "1 turno") : t("\(n) shifts", "\(n) turnos", "\(n) turnos")
    }
    func fmt(_ pattern: String) -> DateFormatter {
        let f = DateFormatter(); f.locale = locale; f.setLocalizedDateFormatFromTemplate(pattern); return f
    }
    func weekday(_ d: Date) -> String { fmt("EEE").string(from: d).replacingOccurrences(of: ".", with: "").capitalized(with: locale) }
    func letter(_ d: Date) -> String { String(weekday(d).prefix(1)) }
    func dayMonth(_ d: Date) -> String { fmt("EEEdMMM").string(from: d).replacingOccurrences(of: ".", with: "") }
    func range(_ a: Date, _ b: Date) -> String {
        let f = DateIntervalFormatter(); f.locale = locale; f.dateTemplate = "dMMM"
        return f.string(from: a, to: b).replacingOccurrences(of: ".", with: "")
    }
    func time(_ d: Date) -> String { fmt("HHmm").string(from: d) }
}

enum Fmt {
    static let key: DateFormatter = {
        let f = DateFormatter(); f.calendar = Calendar(identifier: .gregorian); f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = .current; f.dateFormat = "yyyy-MM-dd"; return f
    }()
}

extension Color {
    static let swTeal = Color(red: 0x2f / 255, green: 0x8f / 255, blue: 0xa3 / 255)
    static let swOrange = Color(red: 0xe0 / 255, green: 0x84 / 255, blue: 0x3a / 255)
}

// MARK: - Views

struct WeekWidgetView: View {
    @Environment(\.widgetFamily) var family
    let entry: WeekEntry

    var body: some View {
        let m = WeekModel(entry: entry)
        Group {
            if !m.signedIn {
                SignedOutView(m: m)
            } else {
                switch family {
                case .systemSmall: SmallView(m: m)
                case .systemLarge: LargeView(m: m)
                case .accessoryRectangular: RectangularView(m: m)
                case .accessoryInline: InlineView(m: m)
                default: MediumView(m: m)
                }
            }
        }
        .containerBackground(for: .widget) { Color(.systemBackground) }
    }
}

struct SignedOutView: View {
    let m: WeekModel
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Label(m.w.myWeek, systemImage: "calendar").font(.caption.bold()).foregroundStyle(Color.swTeal)
            Text(m.w.open).font(.footnote).foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
}

struct Header: View {
    let m: WeekModel
    var body: some View {
        HStack {
            Label(m.w.myWeek, systemImage: "calendar").font(.caption.bold()).foregroundStyle(Color.swTeal)
            Spacer()
            Text(m.w.range(m.days.first!, m.days.last!)).font(.caption2).foregroundStyle(.secondary)
        }
    }
}

struct NextShift: View {
    let m: WeekModel
    var body: some View {
        if let s = m.next {
            let on = s.startDate <= m.today
            VStack(alignment: .leading, spacing: 2) {
                Text(on ? m.w.now : m.w.next).font(.caption2).foregroundStyle(.secondary)
                Text(m.w.dayMonth(s.startDate)).font(.headline).lineLimit(1).minimumScaleFactor(0.7)
                Text("\(s.icon) \(s.room)").font(.caption).lineLimit(1)
                Text("\(m.w.time(s.startDate))–\(m.w.time(s.endDate))").font(.caption2).foregroundStyle(.secondary)
                if s.req { Text(m.w.asked).font(.caption2.bold()).foregroundStyle(Color.swOrange) }
            }
        } else {
            Text(m.w.noneUpcoming).font(.footnote).foregroundStyle(.secondary)
        }
    }
}

struct SmallView: View {
    let m: WeekModel
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: "calendar").foregroundStyle(Color.swTeal)
                Text(m.w.count(m.weekCount)).font(.caption.bold())
            }
            NextShift(m: m)
            Spacer(minLength: 0)
            HStack(spacing: 3) {
                ForEach(m.days, id: \.self) { d in
                    Circle().fill(dot(d)).frame(width: 8, height: 8)
                        .overlay(Circle().stroke(Color.swTeal, lineWidth: m.isToday(d) ? 1.5 : 0).padding(-2))
                }
            }
        }.frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
    func dot(_ d: Date) -> Color {
        let s = m.shifts(on: d)
        if s.isEmpty { return Color.secondary.opacity(0.2) }
        return (s.contains { $0.req } ? Color.swOrange : Color.swTeal).opacity(m.isPast(d) ? 0.4 : 1)
    }
}

struct DayColumn: View {
    let m: WeekModel
    let d: Date
    var body: some View {
        let s = m.shifts(on: d), today = m.isToday(d)
        VStack(spacing: 4) {
            Text(m.w.letter(d)).font(.caption2).foregroundStyle(.secondary)
            Text(Calendar.current.component(.day, from: d), format: .number)
                .font(.callout.weight(today ? .bold : .regular))
                .foregroundStyle(today ? Color.white : Color.primary)
                .frame(width: 26, height: 26)
                .background(Circle().fill(today ? Color.swTeal : Color.clear))
            ZStack {
                if let f = s.first {
                    RoundedRectangle(cornerRadius: 6).fill((f.req ? Color.swOrange : Color.swTeal).opacity(0.18))
                    Text(f.icon.isEmpty ? "•" : f.icon).font(.callout)
                    if s.count > 1 {
                        Text("+\(s.count - 1)").font(.system(size: 9).bold()).foregroundStyle(Color.swTeal)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing).padding(2)
                    }
                } else {
                    RoundedRectangle(cornerRadius: 6).strokeBorder(Color.secondary.opacity(0.2), style: StrokeStyle(lineWidth: 1, dash: [2, 2]))
                }
            }.frame(height: 30)
        }
        .opacity(m.isPast(d) ? 0.45 : 1)
        .frame(maxWidth: .infinity)
    }
}

struct MediumView: View {
    let m: WeekModel
    var body: some View {
        VStack(spacing: 8) {
            Header(m: m)
            HStack(spacing: 4) { ForEach(m.days, id: \.self) { DayColumn(m: m, d: $0) } }
            HStack {
                if let s = m.next {
                    Text("\(s.startDate <= m.today ? m.w.now : m.w.next): \(m.w.dayMonth(s.startDate)) · \(s.icon) \(s.room)")
                        .lineLimit(1)
                } else {
                    Text(m.weekCount == 0 ? m.w.none : m.w.noneUpcoming)
                }
                Spacer(minLength: 0)
            }.font(.caption2).foregroundStyle(.secondary)
        }
    }
}

struct LargeView: View {
    let m: WeekModel
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Header(m: m)
            Text(m.w.count(m.weekCount)).font(.title3.bold())
            Divider()
            ForEach(m.days, id: \.self) { d in
                let s = m.shifts(on: d), today = m.isToday(d)
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(m.w.weekday(d)).font(.caption.bold()).frame(width: 34, alignment: .leading)
                    Text(Calendar.current.component(.day, from: d), format: .number)
                        .font(.caption.weight(today ? .bold : .regular))
                        .foregroundStyle(today ? Color.white : Color.primary)
                        .frame(width: 22, height: 22).background(Circle().fill(today ? Color.swTeal : Color.clear))
                    if s.isEmpty {
                        Text("—").font(.caption).foregroundStyle(.tertiary)
                    } else {
                        VStack(alignment: .leading, spacing: 1) {
                            ForEach(s, id: \.self) { x in
                                HStack(spacing: 4) {
                                    Text("\(x.icon) \(x.room)").lineLimit(1)
                                    Text(m.w.time(x.startDate)).foregroundStyle(.secondary)
                                    if x.req { Text(m.w.asked).foregroundStyle(Color.swOrange).bold() }
                                }.font(.caption)
                            }
                        }
                    }
                    Spacer(minLength: 0)
                }
                .opacity(m.isPast(d) ? 0.45 : 1)
                .frame(maxHeight: .infinity)
            }
        }
    }
}

struct RectangularView: View {
    let m: WeekModel
    var body: some View {
        VStack(alignment: .leading, spacing: 1) {
            if let s = m.next {
                Text(s.startDate <= m.today ? m.w.now : m.w.next).font(.caption2).widgetAccentable()
                Text("\(m.w.dayMonth(s.startDate)) · \(m.w.time(s.startDate))").font(.headline).lineLimit(1)
                Text("\(s.icon) \(s.room)").font(.caption).lineLimit(1)
            } else {
                Text(m.w.myWeek).font(.caption2).widgetAccentable()
                Text(m.w.noneUpcoming).font(.caption)
            }
        }.frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct InlineView: View {
    let m: WeekModel
    var body: some View {
        if let s = m.next {
            Text("\(s.icon) \(m.w.weekday(s.startDate)) \(m.w.time(s.startDate))")
        } else {
            Text(m.w.noneUpcoming)
        }
    }
}

// MARK: - Widget

struct WeekWidget: Widget {
    let kind = "SwapecitoWeek"
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: kind, provider: WeekProvider()) { WeekWidgetView(entry: $0) }
            .configurationDisplayName(Words(lang: Words.deviceLang).myWeek)
            .description(Words(lang: Words.deviceLang).description)
            .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryRectangular, .accessoryInline])
    }
}

@main
struct SwapecitoWidgetBundle: WidgetBundle {
    var body: some Widget { WeekWidget() }
}

// MARK: - Sample for the widget gallery

extension SharedWeek.Payload {
    static var sample: SharedWeek.Payload {
        var cal = Calendar(identifier: .iso8601); cal.timeZone = .current
        let monday = cal.dateInterval(of: .weekOfYear, for: .now)?.start ?? .now
        let shifts = [1, 3, 5].map { off -> SharedWeek.Shift in
            let day = cal.date(byAdding: .day, value: off, to: monday)!
            let start = cal.date(byAdding: .hour, value: 8, to: day)!
            return SharedWeek.Shift(day: Fmt.key.string(from: day), start: start.timeIntervalSince1970 * 1000,
                                    end: start.addingTimeInterval(86400).timeIntervalSince1970 * 1000,
                                    room: "Emergency Medicine", icon: "🏥", req: off == 5)
        }
        return SharedWeek.Payload(v: 1, lang: Words.deviceLang, signedIn: true, shifts: shifts, updated: nil)
    }
}
