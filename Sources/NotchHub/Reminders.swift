import EventKit
import SwiftUI

struct Todo: Identifiable, Equatable { let id: String, title: String, due: Date?, hasTime: Bool, color: Color }

/// Open reminders, the most urgent first.
@MainActor
@Observable
final class Reminders {
    var access = Agenda.Access.notAsked
    var tasks: [Todo] = []
    @ObservationIgnored private lazy var store = EKEventStore()

    func ask() {
        Task {
            _ = try? await store.requestFullAccessToReminders()
            refresh()
        }
    }

    func refresh() {
        access = Agenda.access(to: .reminder)
        guard access == .allowed else { return }
        let open = store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: nil)
        store.fetchReminders(matching: open) { found in
            let tasks = (found ?? []).map { reminder in
                Todo(id: reminder.calendarItemIdentifier, title: reminder.title ?? "Untitled", due: reminder.dueDateComponents.flatMap { Calendar.current.date(from: $0) },
                      hasTime: reminder.dueDateComponents?.hour != nil, color: reminder.calendar.map { Color(nsColor: $0.color) } ?? .gray)
            }
            .sorted { ($0.due ?? .distantFuture) < ($1.due ?? .distantFuture) }
            .prefix(3)
            DispatchQueue.main.async { MainActor.assumeIsolated { self.tasks = Array(tasks) } }
        }
    }

    func finish(_ task: Todo) {
        guard let reminder = store.calendarItem(withIdentifier: task.id) as? EKReminder else { return }
        reminder.isCompleted = true
        do { try store.save(reminder, commit: true) } catch { NSLog("Reminder: \(error)") }
        refresh()
    }
}
