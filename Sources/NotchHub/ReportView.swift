import NotchCore
import SwiftUI

/// The last week or month, a row for each thing and a column for each day.
struct ReportView: View {
    let wellness: Wellness
    @ViewState private var count = 7
    @ViewState private var back = 0
    @ViewState private var pointed: String?

    private struct Row {
        let name: String, symbol: String, color: Color
        /// What a full bar stands for, unless a day has more.
        var goal: Double = 0
        let value: (DayLog) -> Double?
        let words: (Double) -> String
    }

    private var rows: [Row] {
        func number(_ value: Double) -> String { Int(value.rounded()).formatted() }
        let goals = wellness.goals, moods = WellnessView.moods
        return [
            Row(name: "Mood", symbol: "face.smiling", color: .yellow, goal: 5, value: { $0.mood.map { Double($0 + 1) } }, words: { let mood = moods[min(4, max(0, Int($0.rounded()) - 1))]; return "\(mood.0) \(mood.1)" }),
            Row(name: "Water", symbol: "drop.fill", color: .cyan, goal: Double(wellness.glasses), value: { $0.water > 0 ? Double($0.water) : nil }, words: { "\($0.formatted(.number.precision(.fractionLength(0...1)))) of \(wellness.glasses)" }),
            Row(name: "Steps", symbol: "figure.walk", color: .orange, value: { $0.health?.steps }, words: number),
            Row(name: "Move", symbol: "flame.fill", color: WellnessView.red, goal: Double(goals.move), value: { $0.health?.move }, words: { number($0) + " kcal" }),
            Row(name: "Exercise", symbol: "figure.run", color: WellnessView.green, goal: Double(goals.exercise), value: { $0.health?.exercise }, words: { number($0) + " min" }),
            Row(name: "Stand", symbol: "figure.stand", color: WellnessView.blue, goal: Double(goals.stand), value: { $0.health?.stand }, words: { number($0) + " h" }),
        ]
    }

    private func isWritten(_ day: DayLog?) -> Bool { day?.journal?.contains { !$0.isWhitespace } == true }

    var body: some View {
        let dates = Report.days(count, back: back), keys = dates.map { DayLog.key($0) }, days = keys.map { wellness.days[$0] }, rows = rows
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                SideButton(title: "Week", isOn: count == 7) { count = 7; back = 0 }
                SideButton(title: "Month", isOn: count == 30) { count = 30; back = 0 }
                Spacer(minLength: 0)
                SideButton(title: "Back", symbol: "chevron.left", isOn: false) { wellness.page = .today }
            }
            .frame(width: 84)
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 4) {
                    Text("\(dates[0].formatted(.dateTime.month().day())) – \(dates[count - 1].formatted(.dateTime.month().day()))").font(.system(size: 13, weight: .semibold))
                    IconButton("chevron.left", "Earlier", size: 10) { back += 1 }.frame(height: 16)
                    IconButton("chevron.right", "Later", size: 10, isOn: back > 0) { back = max(0, back - 1) }.frame(height: 16)
                    Spacer(minLength: 0)
                    Text(pointed.flatMap { DayLog.date($0) }.map { $0.formatted(.dateTime.weekday(.abbreviated).month().day()) } ?? "Average per day").font(.system(size: 11)).foregroundStyle(.secondary)
                }
                .frame(height: 17)
                HStack(alignment: .top, spacing: 8) {
                    VStack(alignment: .leading, spacing: 2) {
                        ForEach(rows, id: \.name) { row in label(row.name, row.symbol, row.color) }
                        label("Journal", "book.fill", .white)
                    }
                    .frame(width: 74, alignment: .leading)
                    HStack(spacing: 0) {
                        ForEach(Array(keys.enumerated()), id: \.element) { index, key in column(key, dates[index], days, rows) }
                    }
                    VStack(alignment: .trailing, spacing: 2) {
                        let shown = pointed.flatMap { key in keys.firstIndex(of: key) }
                        ForEach(rows, id: \.name) { row in
                            let value = shown.map { days[$0].flatMap(row.value) } ?? Report.average(days.map { $0.flatMap(row.value) })
                            Text(value.map(row.words) ?? "–").frame(height: Self.height)
                        }
                        Text(shown.map { isWritten(days[$0]) ? "Written" : "–" } ?? "\(days.count { isWritten($0) }) of \(count) days").frame(height: Self.height)
                    }
                    .font(.system(size: 11, weight: .semibold).monospacedDigit()).lineLimit(1).frame(width: 78, alignment: .trailing)
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .onChange(of: [count, back]) { pointed = nil }
    }

    private static let height: CGFloat = 18

    private func label(_ name: String, _ symbol: String, _ color: Color) -> some View {
        HStack(spacing: 5) {
            Image(systemName: symbol).font(.system(size: 10)).foregroundStyle(color).frame(width: 13)
            Text(name).font(.system(size: 11))
        }
        .frame(height: Self.height).accessibilityHidden(true)
    }

    private func column(_ key: String, _ date: Date, _ days: [DayLog?], _ rows: [Row]) -> some View {
        let day = wellness.days[key], canOpen = wellness.kept.contains(key)
        let number = Calendar.current.component(.day, from: date)
        return Button { if canOpen { wellness.picked = key; wellness.page = .history } } label: {
            VStack(spacing: 2) {
                ForEach(rows, id: \.name) { row in
                    let value = day.flatMap(row.value), top = max(row.goal, days.compactMap { $0.flatMap(row.value) }.max() ?? 0)
                    ZStack(alignment: .bottom) {
                        if row.name == "Mood", count == 7, let value { Text(row.words(value).prefix(1)).font(.system(size: 13)) }
                        else if let value, top > 0 {
                            UnevenRoundedRectangle(topLeadingRadius: 2, topTrailingRadius: 2, style: .continuous).fill(row.color).frame(height: max(2, value / top * (Self.height - 2)))
                        } else { Rectangle().fill(.white.opacity(0.16)).frame(height: 1) }
                    }
                    .frame(width: count == 7 ? 18 : 6, height: Self.height, alignment: .bottom)
                }
                Circle().fill(.white.opacity(isWritten(day) ? 0.95 : 0.16)).frame(width: isWritten(day) ? 6 : 3).frame(height: Self.height)
                Text(count == 7 ? date.formatted(.dateTime.weekday(.abbreviated)) : number == 1 || number % 5 == 0 ? "\(number)" : " ").font(.system(size: 9)).foregroundStyle(.secondary).fixedSize().frame(width: 6, height: 11)
            }
            .frame(maxWidth: .infinity)
            .background(.white.opacity(pointed == key ? 0.12 : 0), in: .rect(cornerRadius: 4, style: .continuous))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .onPointer { if $0 { pointed = key } else if pointed == key { pointed = nil } }
        .accessibilityLabel(([date.formatted(.dateTime.weekday(.wide).month(.wide).day())] + rows.compactMap { row in day.flatMap(row.value).map { "\(row.name) \(row.words($0))" } } + (isWritten(day) ? ["Journal written"] : [])).joined(separator: ", "))
    }
}
