import EventKit
import NotchCore
import SwiftUI

struct Meeting: Identifiable {
    let id: String, title: String, start: Date, end: Date, isAllDay: Bool, color: Color, link: URL?
}

/// The next events from the Mac's calendar.
@MainActor
@Observable
final class Agenda {
    enum Access { case notAsked, denied, allowed }
    var access = Access.notAsked
    var meetings: [Meeting] = []
    @ObservationIgnored private lazy var store = EKEventStore()

    static func access(to kind: EKEntityType) -> Access {
        switch EKEventStore.authorizationStatus(for: kind) {
        case .fullAccess: .allowed
        case .notDetermined: .notAsked
        default: .denied
        }
    }

    func ask() {
        Task {
            _ = try? await store.requestFullAccessToEvents()
            refresh()
        }
    }

    func refresh() {
        access = Self.access(to: .event)
        guard access == .allowed else { return }
        let days = store.predicateForEvents(withStart: .now, end: .now + 7 * 86400, calendars: nil)
        meetings = store.events(matching: days).filter { $0.endDate > .now && $0.status != .canceled }
            .sorted { ($0.isAllDay ? 1 : 0, $0.startDate) < ($1.isAllDay ? 1 : 0, $1.startDate) }
            .prefix(3).map {
                Meeting(id: "\($0.eventIdentifier ?? "")\($0.startDate.timeIntervalSince1970)", title: $0.title ?? "Untitled", start: $0.startDate,
                        end: $0.endDate, isAllDay: $0.isAllDay, color: $0.calendar.map { Color(nsColor: $0.color) } ?? .gray,
                        link: joinLink(in: [$0.url?.absoluteString, $0.location, $0.notes]))
            }
    }
}
