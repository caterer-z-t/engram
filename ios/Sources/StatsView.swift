import Charts
import SwiftUI

/// What the engine's "stats" operation reports.
struct Stats: Decodable {
    struct Today: Decodable { let answers, correct, seconds: Int }
    struct Day: Decodable { let day, learning, review, seconds: Int }
    struct Cards: Decodable { let new, learning, young, mature, paused: Int }
    struct Hour: Decodable { let total, correct: Int }
    struct Range: Decodable {
        let hours: [Hour]
        /// Times each answer button was pressed, from Again to Easy.
        let answers: [Int]
        let remembered, forgotten: Int
    }

    let today: Today
    let streak: Int
    /// Only days with reviews, counted from today, so yesterday is -1.
    let history: [Day]
    /// Cards due on each of the next days, starting with today.
    let due: [Int]
    let cards: Cards
    let month, year, all: Range
    /// The hour a new day starts.
    let rollover: Int
}

/// How studying is going, for everything or for one deck or class.
struct StatsView: View {
    @State var deck: Int
    @EnvironmentObject private var store: Store
    @Environment(\.dismiss) private var dismiss
    @State private var stats: Stats?
    @State private var span = Span.month
    @State private var numbers = false

    enum Span: String, CaseIterable, Identifiable {
        case month = "30 days", year = "Year", all = "All time"
        var id: Self { self }
        var sentence: String {
            switch self {
            case .month: "in the last 30 days"
            case .year: "in the last year"
            case .all: "so far"
            }
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                if let stats {
                    VStack(spacing: 14) {
                        filters
                        content(stats)
                    }
                    .padding(16)
                }
            }
            .themedBackground()
            .navigationTitle("Statistics")
            .inlineTitle()
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
        .sheetSize(760, 700)
        // Loads again when another deck is chosen or a sync brings in reviews.
        .task(id: Loading(deck: deck, synced: store.lastSync)) {
            await store.attempt { stats = try await store.engine.call("stats", ["deck": deck], as: Stats.self) }
        }
        .onChange(of: store.decks) { if deck != 0, store.deck(deck) == nil { deck = 0 } }
    }

    private struct Loading: Equatable {
        let deck: Int
        let synced: Date?
    }

    private var filters: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 16) { deckPicker; spanPicker.frame(width: 260); numbersToggle }
            VStack(alignment: .leading, spacing: 10) {
                HStack { deckPicker; Spacer(); numbersToggle }
                spanPicker
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private var deckPicker: some View {
        Picker("Cards", selection: $deck) {
            Text("All cards").tag(0)
            ForEach(store.decks) { Text($0.place).tag($0.id) }
        }
        .labelsHidden()
        .fixedSize()
    }

    private var spanPicker: some View {
        Picker("Time", selection: $span) { ForEach(Span.allCases) { Text($0.rawValue).tag($0) } }
            .pickerStyle(.segmented)
            .labelsHidden()
    }

    private var numbersToggle: some View {
        Toggle("As numbers", isOn: $numbers).toggleStyle(.button).fixedSize()
    }

    @ViewBuilder
    private func content(_ stats: Stats) -> some View {
        let range = switch span {
        case .month: stats.month
        case .year: stats.year
        case .all: stats.all
        }
        let bars = Bar.history(stats, span)
        let reviews = bars.reduce(0) { $0 + $1.total }
        // Four side by side or two by two, never three and one.
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 14) { todayTiles(stats); streakTiles(stats) }.frame(minWidth: 480)
            VStack(spacing: 14) {
                HStack(spacing: 14) { todayTiles(stats) }
                HStack(spacing: 14) { streakTiles(stats) }
            }
        }
        Panel("Reviews", Self.count(reviews, "answer") + " " + span.sentence) {
            if reviews == 0 { Nothing("Study some cards and they'll show up here.") } else {
                BarChart(bars: bars, series: Series.reviews, numbers: numbers)
            }
        }
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 300), spacing: 14, alignment: .top)], spacing: 14) {
            Panel("Your cards", Self.count(stats.cards.total, "card")) { Stages(cards: stats.cards) }
            Panel("Remembered", "Cards you still knew when they came back, " + span.sentence) {
                Remembered(range: range)
            }
            Panel("Coming up", "Cards due in the next 30 days, not counting new ones") {
                if stats.due.allSatisfy({ $0 == 0 }) { Nothing("Nothing is scheduled yet.") } else {
                    BarChart(bars: Bar.due(stats), series: Series.one("Due"), numbers: numbers)
                }
            }
            Panel("Answers", "How often you pressed each button " + span.sentence) {
                if range.answers.allSatisfy({ $0 == 0 }) { Nothing("No answers yet.") } else {
                    BarChart(bars: Bar.answers(range), series: Series.one("Answers"), numbers: numbers)
                }
            }
        }
        Panel("Time of day", "When you studied, and how often you were right, " + span.sentence) {
            if range.hours.allSatisfy({ $0.total == 0 }) { Nothing("No answers yet.") } else {
                BarChart(bars: Bar.hours(range), series: Series.one("Answers"), numbers: numbers)
            }
        }
    }

    @ViewBuilder
    private func todayTiles(_ stats: Stats) -> some View {
        Tile("Answered today", stats.today.answers.formatted())
        Tile("Time today", Self.time(stats.today.seconds))
    }

    @ViewBuilder
    private func streakTiles(_ stats: Stats) -> some View {
        Tile("Right today", Self.percent(stats.today.correct, of: stats.today.answers))
        Tile("Days in a row", stats.streak.formatted())
    }

    static func time(_ seconds: Int) -> String {
        if seconds > 0, seconds < 60 { return "\(seconds) sec" }
        let minutes = (seconds + 30) / 60
        return minutes < 60 ? "\(minutes) min" : "\(minutes / 60) h \(minutes % 60) min"
    }

    static func percent(_ part: Int, of whole: Int) -> String {
        whole == 0 ? "\u{2013}" : "\(Int((Double(part) / Double(whole) * 100).rounded()))%"
    }

    static func count(_ n: Int, _ thing: String) -> String { "\(n.formatted()) \(thing)\(n == 1 ? "" : "s")" }
}

extension Stats.Cards {
    var total: Int { new + learning + young + mature + paused }
}

// MARK: Charts

/// Colors that people with any kind of color vision can tell apart, for each mode.
private struct Series: Identifiable {
    let name: String
    let light, dark: String
    var id: String { name }

    func color(_ scheme: ColorScheme) -> Color { Color(hex: scheme == .dark ? dark : light)! }

    static func one(_ name: String) -> [Series] { [Series(name: name, light: "#257de0", dark: "#338ced")] }
    static let reviews = one("Reviewing") + [Series(name: "Learning", light: "#f47230", dark: "#e76624")]
    /// From new to well known, one color that gets stronger.
    static let stages = [
        Series(name: "New", light: "#84b9f3", dark: "#1757ac"), Series(name: "Learning", light: "#338ced", dark: "#257de0"),
        Series(name: "Young", light: "#1b64be", dark: "#6aabf1"), Series(name: "Mature", light: "#0e3d7e", dark: "#b6d5f8"),
        Series(name: "Paused", light: "#8a8a8a", dark: "#7c7c7c"),
    ]
}

/// One bar: a day, a week, an hour or a button.
private struct Bar: Identifiable {
    let id: Int
    /// Said in full when the bar is pointed at, such as "Mon, Dec 28".
    let name: String
    /// Under the axis, for the bars that get a label there.
    var tick: String?
    var parts: [Int]
    var more = ""
    var total: Int { parts.reduce(0, +) }

    /// The date some days from today. A day can start after midnight, as in Anki.
    private static func date(_ day: Int, _ stats: Stats) -> Date {
        let calendar = Calendar.current
        let now = calendar.date(byAdding: .hour, value: -stats.rollover, to: .now) ?? .now
        return calendar.date(byAdding: .day, value: day, to: calendar.startOfDay(for: now)) ?? now
    }

    /// Days, weeks or months, so that there are never too many bars to read.
    static func history(_ stats: Stats, _ span: StatsView.Span) -> [Bar] {
        let calendar = Calendar.current
        let day = Date.FormatStyle().month(.abbreviated).day()
        var bars: [Bar]
        let place: (Int) -> Int
        switch span {
        case .month:
            bars = (0..<30).map { i in
                let date = date(i - 29, stats)
                return Bar(
                    id: i, name: i == 29 ? "Today" : date.formatted(day.weekday(.abbreviated)),
                    tick: (29 - i) % 7 == 0 ? (i == 29 ? "Today" : date.formatted(day)) : nil, parts: [0, 0])
            }
            place = { $0 + 29 }
        case .year:
            bars = (0..<52).map { i in
                let first = date((i - 51) * 7 - 6, stats)
                let last = date((i - 51) * 7, stats)
                let starts = calendar.component(.day, from: last) <= 7 && calendar.component(.month, from: last) % 2 == 1
                return Bar(
                    id: i, name: "\(first.formatted(day)) to \(last.formatted(day))",
                    tick: starts && i > 1 && i < 50 ? last.formatted(.dateTime.month(.abbreviated)) : nil, parts: [0, 0])
            }
            place = { $0 <= -364 ? -1 : 51 - (-$0) / 7 }
        case .all:
            let month = { (d: Date) in calendar.component(.year, from: d) * 12 + calendar.component(.month, from: d) }
            let last = month(date(0, stats))
            // At least a year, so that a few months don't turn into slabs.
            let count = max(12, last - month(date(stats.history.first?.day ?? 0, stats)) + 1)
            let step = max(1, Int((Double(count) / 5).rounded(.up)))
            bars = (0..<count).map { i in
                let date = calendar.date(byAdding: .month, value: i - count + 1, to: date(0, stats)) ?? .now
                return Bar(
                    id: i, name: date.formatted(.dateTime.month(.wide).year()),
                    tick: (count - 1 - i) % step == step / 2 && i > 0 && i < count - 1 ? date.formatted(.dateTime.month(.abbreviated).year()) : nil,
                    parts: [0, 0])
            }
            place = { month(date($0, stats)) - last + count - 1 }
        }
        var seconds = [Int](repeating: 0, count: bars.count)
        for entry in stats.history {
            let i = place(entry.day)
            guard bars.indices.contains(i) else { continue }
            bars[i].parts[0] += entry.review
            bars[i].parts[1] += entry.learning
            seconds[i] += entry.seconds
        }
        for i in bars.indices where seconds[i] > 0 { bars[i].more = StatsView.time(seconds[i]) }
        return bars
    }

    static func due(_ stats: Stats) -> [Bar] {
        stats.due.enumerated().map { i, n in
            let date = date(i, stats)
            let day = Date.FormatStyle().month(.abbreviated).day()
            return Bar(
                id: i, name: i == 0 ? "Today" : date.formatted(day.weekday(.abbreviated)),
                tick: i % 7 == 0 && i < 28 ? (i == 0 ? "Today" : date.formatted(day)) : nil, parts: [n])
        }
    }

    static func answers(_ range: Stats.Range) -> [Bar] {
        let all = range.answers.reduce(0, +)
        return zip(["Again", "Hard", "Good", "Easy"], range.answers).enumerated().map { i, answer in
            Bar(id: i, name: answer.0, tick: answer.0, parts: [answer.1], more: StatsView.percent(answer.1, of: all))
        }
    }

    static func hours(_ range: Stats.Range) -> [Bar] {
        range.hours.enumerated().map { i, hour in
            let date = Calendar.current.date(bySettingHour: i, minute: 0, second: 0, of: .now) ?? .now
            let name = date.formatted(.dateTime.hour())
            return Bar(
                id: i, name: name, tick: i % 6 == 0 ? name : nil, parts: [hour.total],
                more: hour.total == 0 ? "" : StatsView.percent(hour.correct, of: hour.total) + " right")
        }
    }
}

private struct BarChart: View {
    let bars: [Bar]
    let series: [Series]
    /// Show the values as a list instead.
    let numbers: Bool
    @Environment(\.colorScheme) private var scheme
    @State private var pointed: Int?
    @State private var width: CGFloat = 300

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if numbers { list } else {
                // Takes the same room whether or not a bar is pointed at.
                HStack(spacing: 14) {
                    if let bar { Text(describe(bar)).lineLimit(1).minimumScaleFactor(0.7) } else if series.count > 1 {
                        ForEach(series) { Key(series: $0) }
                    } else { Text(hint) }
                }
                .font(.footnote)
                .foregroundStyle(.secondary)
                chart
            }
        }
    }

    private var bar: Bar? { pointed.flatMap { i in bars.first { $0.id == i } } }

    private var hint: String {
        guard let top = bars.max(by: { $0.total < $1.total }) else { return "" }
        return "\(top.name) has the most: \(value(top))"
    }

    private func describe(_ bar: Bar) -> String { "\(bar.name): \(value(bar))" }

    private func value(_ bar: Bar) -> String {
        var parts = [bar.total.formatted()]
        if series.count > 1, bar.total > 0 {
            parts = zip(series, bar.parts).filter { $0.1 > 0 }.map { "\($0.1.formatted()) \($0.0.name.lowercased())" }
        }
        if !bar.more.isEmpty { parts.append(bar.more) }
        return parts.joined(separator: ", ")
    }

    private var chart: some View {
        Chart(bars) { bar in
            ForEach(Array(series.enumerated()), id: \.offset) { i, one in
                let below = bar.parts[..<i].reduce(0, +)
                if bar.parts[i] > 0 {
                    BarMark(
                        x: .value("When", bar.id), yStart: .value("From", below), yEnd: .value("Count", below + bar.parts[i]),
                        width: .fixed(thickness))
                    .foregroundStyle(one.color(scheme))
                    .opacity(pointed == nil || pointed == bar.id ? 1 : 0.45)
                    .clipShape(UnevenRoundedRectangle(
                        topLeadingRadius: isTop(i, bar) ? corner : 0, topTrailingRadius: isTop(i, bar) ? corner : 0))
                    // Keeps touching parts apart.
                    if below > 0 {
                        BarMark(x: .value("When", bar.id), yStart: .value("From", below), yEnd: .value("Count", below), width: .fixed(thickness))
                            .annotation(position: .overlay, spacing: 0) {
                                Rectangle().fill(Color(hex: scheme == .dark ? "#191919" : "#ffffff")!).frame(width: thickness + 1, height: 2)
                            }
                            .accessibilityHidden(true)
                    }
                }
            }
            .accessibilityLabel(bar.name)
            .accessibilityValue(describe(bar))
        }
        .chartYScale(domain: 0...max(4, Double(bars.map(\.total).max() ?? 0) * 1.05))
        .chartXScale(domain: -0.5...(Double(bars.count) - 0.5))
        .chartXSelection(value: $pointed)
        .chartXAxis {
            AxisMarks(values: bars.filter { $0.tick != nil }.map(\.id)) { mark in
                AxisValueLabel(centered: false, anchor: anchor(mark.as(Int.self) ?? 0)) {
                    Text(mark.as(Int.self).flatMap { i in bars.first { $0.id == i }?.tick } ?? "").fixedSize()
                }
            }
        }
        .chartYAxis {
            AxisMarks(position: .leading, values: .automatic(desiredCount: 3)) { mark in
                if let n = mark.as(Double.self), n == n.rounded() {
                    AxisGridLine(stroke: StrokeStyle(lineWidth: 1)).foregroundStyle(Color.primary.opacity(0.1))
                    AxisValueLabel { Text(Int(n).formatted(.number.notation(.compactName))) }
                }
            }
        }
        .frame(height: 150)
        .background {
            GeometryReader { box in
                Color.clear.onAppear { width = box.size.width }.onChange(of: box.size.width) { width = box.size.width }
            }
        }
    }

    /// Labels at the ends lean inwards, so they aren't cut off.
    private func anchor(_ i: Int) -> UnitPoint {
        if bars.count < 8 { return .top }
        return i == 0 ? .topLeading : i == bars.count - 1 ? .topTrailing : .top
    }

    private var thickness: CGFloat { min(24, max(2, (width - 40) / CGFloat(bars.count) * 0.78)) }
    private var corner: CGFloat { min(4, thickness / 2) }
    private func isTop(_ i: Int, _ bar: Bar) -> Bool { bar.parts[(i + 1)...].allSatisfy { $0 == 0 } }

    private var list: some View {
        VStack(spacing: 6) {
            ForEach(bars.filter { $0.total > 0 || bars.count < 8 }.reversed(ifDates: series.count > 1)) { bar in
                ViewThatFits(in: .horizontal) {
                    HStack {
                        Text(bar.name)
                        Spacer()
                        Text(value(bar)).foregroundStyle(.secondary).monospacedDigit()
                    }
                    .lineLimit(1)
                    VStack(alignment: .leading) {
                        Text(bar.name)
                        Text(value(bar)).foregroundStyle(.secondary).monospacedDigit()
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .font(.callout)
                .accessibilityElement(children: .combine)
            }
        }
    }
}

private extension Array {
    /// The latest day first.
    func reversed(ifDates: Bool) -> [Element] { ifDates ? reversed() : self }
}

private struct Key: View {
    let series: Series
    @Environment(\.colorScheme) private var scheme

    var body: some View {
        HStack(spacing: 5) {
            RoundedRectangle(cornerRadius: 2).fill(series.color(scheme)).frame(width: 10, height: 10)
            Text(series.name)
        }
    }
}

/// How far along the cards are: one bar in parts, and what each part means.
private struct Stages: View {
    let cards: Stats.Cards
    @Environment(\.colorScheme) private var scheme

    private var rows: [(series: Series, count: Int, note: String)] {
        let counts = [cards.new, cards.learning, cards.young, cards.mature, cards.paused]
        let notes = ["not studied yet", "just started", "back within 3 weeks", "3 weeks or longer", "suspended or put off"]
        return zip(Series.stages, zip(counts, notes)).map { ($0, $1.0, $1.1) }
            .filter { $0.count > 0 || $0.series.name != "Paused" }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 9) {
            if cards.total > 0 {
                GeometryReader { box in
                    let shown = rows.filter { $0.count > 0 }
                    let room = box.size.width - CGFloat(shown.count - 1) * 2
                    HStack(spacing: 2) {
                        ForEach(shown, id: \.series.id) { row in
                            RoundedRectangle(cornerRadius: 3).fill(row.series.color(scheme))
                                .frame(width: max(2, room * CGFloat(row.count) / CGFloat(cards.total)))
                        }
                    }
                }
                .frame(height: 12)
                .clipped()
                .accessibilityHidden(true)
            }
            ForEach(rows, id: \.series.id) { row in
                HStack(spacing: 6) {
                    Key(series: row.series)
                    Text(row.note).foregroundStyle(.secondary).font(.footnote)
                    Spacer()
                    Text(row.count.formatted()).monospacedDigit()
                }
                .font(.callout)
                .accessibilityElement(children: .combine)
            }
        }
    }
}

private struct Remembered: View {
    let range: Stats.Range

    var body: some View {
        let all = range.remembered + range.forgotten
        if all == 0 { Nothing("This needs cards that have come back after a day or more.") } else {
            VStack(alignment: .leading, spacing: 4) {
                Text(StatsView.percent(range.remembered, of: all)).font(.system(size: 48, weight: .semibold))
                Text("\(range.remembered.formatted()) of \(StatsView.count(all, "review"))").foregroundStyle(.secondary)
                Text("Anki's schedule aims for about 90%.").font(.footnote).foregroundStyle(.secondary).padding(.top, 4)
            }
            .accessibilityElement(children: .combine)
        }
    }
}

// MARK: Pieces

private struct Panel<Content: View>: View {
    let title: String
    let detail: String
    let content: Content

    init(_ title: String, _ detail: String, @ViewBuilder content: () -> Content) {
        self.title = title
        self.detail = detail
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline).accessibilityAddTraits(.isHeader)
                Text(detail).font(.footnote).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            content
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .surface()
    }
}

private struct Tile: View {
    let label: String
    let value: String

    init(_ label: String, _ value: String) {
        self.label = label
        self.value = value
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(label).font(.footnote).foregroundStyle(.secondary)
            Text(value).font(.title2.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .surface()
        .accessibilityElement(children: .combine)
    }
}

private struct Nothing: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View { Text(text).font(.callout).foregroundStyle(.secondary).padding(.vertical, 8) }
}

private struct Surface: ViewModifier {
    @Environment(\.colorScheme) private var scheme

    func body(content: Content) -> some View {
        content
            .padding(14)
            .background(Color(hex: scheme == .dark ? "#191919" : "#ffffff")!, in: RoundedRectangle(cornerRadius: 12))
            .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(.primary.opacity(0.1)))
    }
}

private extension View {
    func surface() -> some View { modifier(Surface()) }
}
