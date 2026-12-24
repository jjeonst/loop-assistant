import EventKit

/// Calendar events and reminders, through the system instead of the apps' windows.
final class Planner {
    enum Step: Equatable {
        case add(Entry)
        case list(isEvent: Bool, from: Date, to: Date)
        case change(id: String, Entry), done(id: String), delete(id: String)

        /// Changes something that is already there, so the user is asked first.
        var isDelicate: Bool {
            switch self { case .change, .delete: return true; default: return false }
        }
    }

    struct Entry: Equatable {
        var isEvent = true, title = "", list = "", place = ""
        var start: Date?, end: Date?, isAllDay = false
        var every: Every?
    }

    enum Every: String { case daily, weekly, monthly, yearly }

    private let store = EKEventStore()
    /// What Claude has been shown, by the short names it uses.
    private var shown: [String: EKCalendarItem] = [:]

    // MARK: Reading orders

    static func step(from fields: [String: String]) -> Step? {
        guard let action = fields["plan"] else { return nil }
        let id = fields["id"] ?? "", isEvent = fields["kind"] != "reminder"
        var entry = Entry()
        entry.isEvent = isEvent
        entry.title = String((fields["title"] ?? "").trimmingCharacters(in: .whitespacesAndNewlines).prefix(200))
        entry.list = String((fields["list"] ?? "").prefix(60))
        entry.place = String((fields["place"] ?? "").prefix(200))
        entry.every = fields["every"].flatMap(Every.init)
        for (key, path) in [("start", \Entry.start), ("end", \Entry.end)] {
            guard let text = fields[key] else { continue }
            guard let (date, isDay) = date(text) else { return nil }
            entry[keyPath: path] = date
            if key == "start" { entry.isAllDay = isDay }
        }
        switch action {
        case "add": return entry.title.isEmpty || isEvent && entry.start == nil ? nil : .add(entry)
        case "list":
            let from = entry.start ?? Calendar.current.startOfDay(for: Date())
            let last = entry.end ?? from
            let to = Calendar.current.date(byAdding: .day, value: 1, to: Calendar.current.startOfDay(for: last)) ?? last
            guard to > from, to.timeIntervalSince(from) < 400 * 86_400 else { return nil }
            return .list(isEvent: isEvent, from: from, to: to)
        case "change": return id.isEmpty || entry.title.isEmpty && entry.start == nil && entry.end == nil ? nil : .change(id: id, entry)
        case "done": return id.isEmpty ? nil : .done(id: id)
        case "delete": return id.isEmpty ? nil : .delete(id: id)
        default: return nil
        }
    }

    /// `2026-12-26T15:00`, or only the day.
    private static func date(_ text: String) -> (Date, Bool)? {
        let form = DateFormatter()
        form.locale = Locale(identifier: "en_US_POSIX")
        for (format, isDay) in [("yyyy-MM-dd'T'HH:mm", false), ("yyyy-MM-dd'T'HH:mm:ss", false), ("yyyy-MM-dd", true)] {
            form.dateFormat = format
            if let date = form.date(from: text) { return (date, isDay) }
        }
        return nil
    }

    // MARK: Permission

    /// macOS asks the user the first time.
    func open(events: Bool, completion: @escaping (Bool) -> Void) {
        let answer: (Bool, Error?) -> Void = { isAllowed, _ in DispatchQueue.main.async { completion(isAllowed) } }
        if events { store.requestFullAccessToEvents(completion: answer) } else { store.requestFullAccessToReminders(completion: answer) }
    }

    func isEvent(_ step: Step) -> Bool {
        switch step {
        case .add(let entry): return entry.isEvent
        case .list(let isEvent, _, _): return isEvent
        case .change(let id, _), .done(let id), .delete(let id): return id.hasPrefix("e")
        }
    }

    // MARK: Doing it

    func list(isEvent: Bool, from: Date, to: Date, completion: @escaping (String) -> Void) {
        let finish: ([EKCalendarItem]) -> Void = { items in
            var lines: [String] = []
            for item in items.prefix(80) {
                let id = "\(isEvent ? "e" : "r")\(self.shown.count + 1)"
                self.shown[id] = item
                lines.append("\(id) \(Planner.describe(item)) [in the calendar or list named \"\(item.calendar?.title ?? "")\"\(item.calendar?.allowsContentModifications == false ? ", read only" : "")]")
            }
            if items.count > 80 { lines.append("and \(items.count - 80) more") }
            completion(lines.isEmpty ? "Nothing." : lines.joined(separator: "\n"))
        }
        if isEvent {
            let events = store.events(matching: store.predicateForEvents(withStart: from, end: to, calendars: nil))
            return finish(events.sorted { $0.startDate < $1.startDate })
        }
        // Open reminders, whatever their date: something overdue still matters.
        store.fetchReminders(matching: store.predicateForIncompleteReminders(withDueDateStarting: nil, ending: nil, calendars: nil)) { found in
            func due(_ item: EKReminder) -> Date { item.dueDateComponents.flatMap(Calendar.current.date) ?? .distantFuture }
            let sorted = (found ?? []).sorted { due($0) < due($1) }
            DispatchQueue.main.async { finish(sorted) }
        }
    }

    /// What the user reads before something is changed or deleted. Nil if there is no such entry.
    func question(for step: Step) -> String? {
        switch step {
        case .delete(let id):
            guard let item = shown[id] else { return nil }
            return String(format: Strings.text((item as? EKEvent)?.hasRecurrenceRules == true ? "plan.deleteOne" : "plan.delete"), Planner.describe(item))
        case .change(let id, let entry):
            guard let item = shown[id] else { return nil }
            var after = entry
            after.isEvent = item is EKEvent
            if after.title.isEmpty { after.title = item.title ?? "" }
            return String(format: Strings.text("plan.change"), Planner.describe(item), Planner.describe(after))
        default: return nil
        }
    }

    /// Returns the entry as it is now, or nil if that failed.
    func perform(_ step: Step) -> String? {
        do {
            switch step {
            case .add(let entry): return try add(entry)
            case .change(let id, let entry):
                guard let item = shown[id] else { return nil }
                try change(item, entry)
                return Planner.describe(item)
            case .done(let id):
                guard let item = shown[id] as? EKReminder else { return nil }
                item.isCompleted = true
                try store.save(item, commit: true)
                return item.title
            case .delete(let id):
                guard let item = shown[id] else { return nil }
                let text = Planner.describe(item)
                if let event = item as? EKEvent { try store.remove(event, span: .thisEvent, commit: true) }
                else if let reminder = item as? EKReminder { try store.remove(reminder, commit: true) }
                shown[id] = nil
                return text
            case .list: return nil
            }
        } catch { return nil }
    }

    private func add(_ entry: Entry) throws -> String? {
        let item: EKCalendarItem
        if entry.isEvent {
            let event = EKEvent(eventStore: store)
            event.calendar = calendar(named: entry.list, for: .event) ?? store.defaultCalendarForNewEvents
            event.isAllDay = entry.isAllDay
            event.startDate = entry.start
            event.endDate = entry.end ?? entry.start.map { entry.isAllDay ? $0 : $0 + 3600 }
            item = event
        } else {
            let reminder = EKReminder(eventStore: store)
            reminder.calendar = try calendar(named: entry.list, for: .reminder) ?? newList(entry.list) ?? store.defaultCalendarForNewReminders()
            if let start = entry.start { setDue(reminder, start, isDay: entry.isAllDay) }
            item = reminder
        }
        guard item.calendar != nil else { return nil }
        item.title = entry.title
        if !entry.place.isEmpty { item.location = entry.place }
        if let every = entry.every {
            let kinds: [Every: EKRecurrenceFrequency] = [.daily: .daily, .weekly: .weekly, .monthly: .monthly, .yearly: .yearly]
            item.addRecurrenceRule(EKRecurrenceRule(recurrenceWith: kinds[every]!, interval: 1, end: nil))
        }
        try save(item)
        return Planner.describe(item)
    }

    private func change(_ item: EKCalendarItem, _ entry: Entry) throws {
        if !entry.title.isEmpty { item.title = entry.title }
        if let event = item as? EKEvent {
            let length = event.endDate.timeIntervalSince(event.startDate)
            if let start = entry.start {
                event.startDate = start
                event.isAllDay = entry.isAllDay
                event.endDate = entry.end ?? start + (entry.isAllDay ? 0 : length)
            } else if let end = entry.end { event.endDate = end }
        } else if let reminder = item as? EKReminder, let start = entry.start { setDue(reminder, start, isDay: entry.isAllDay) }
        try save(item)
    }

    private func save(_ item: EKCalendarItem) throws {
        if let event = item as? EKEvent { try store.save(event, span: .thisEvent, commit: true) }
        else if let reminder = item as? EKReminder { try store.save(reminder, commit: true) }
    }

    private func setDue(_ reminder: EKReminder, _ date: Date, isDay: Bool) {
        let parts: Set<Calendar.Component> = isDay ? [.year, .month, .day] : [.year, .month, .day, .hour, .minute]
        reminder.dueDateComponents = Calendar.current.dateComponents(parts, from: date)
        (reminder.alarms ?? []).forEach(reminder.removeAlarm)
        if !isDay { reminder.addAlarm(EKAlarm(absoluteDate: date)) }
    }

    private func calendar(named name: String, for kind: EKEntityType) -> EKCalendar? {
        let wanted = name.lowercased()
        return wanted.isEmpty ? nil : store.calendars(for: kind).first { $0.title.lowercased() == wanted && $0.allowsContentModifications }
    }

    private func newList(_ name: String) throws -> EKCalendar? {
        guard !name.isEmpty, let source = store.defaultCalendarForNewReminders()?.source else { return nil }
        let list = EKCalendar(for: .reminder, eventStore: store)
        list.title = name
        list.source = source
        try store.saveCalendar(list, commit: true)
        return list
    }

    // MARK: Words

    private static func describe(_ item: EKCalendarItem) -> String {
        var entry = Entry()
        entry.title = item.title ?? ""
        entry.place = item.location ?? ""
        if let event = item as? EKEvent {
            (entry.start, entry.end, entry.isAllDay) = (event.startDate, event.endDate, event.isAllDay)
        } else if let due = (item as? EKReminder)?.dueDateComponents {
            entry.isEvent = false
            (entry.start, entry.isAllDay) = (Calendar.current.date(from: due), due.hour == nil)
        }
        return describe(entry) + (item.hasRecurrenceRules ? " \u{21BB}" : "")
    }

    private static func describe(_ entry: Entry) -> String {
        guard let start = entry.start else { return entry.title }
        let day = Date.FormatStyle.dateTime.month().day().weekday().locale(.preferred)
        var text = start.formatted(entry.isAllDay ? day : day.hour().minute())
        if entry.isEvent, let end = entry.end {
            let isSameDay = Calendar.current.isDate(start, inSameDayAs: end)
            if !isSameDay { text += " - " + end.formatted(entry.isAllDay ? day : day.hour().minute()) }
            else if !entry.isAllDay { text += " - " + end.formatted(Date.FormatStyle.dateTime.hour().minute().locale(.preferred)) }
        }
        return "\(entry.title) (\(text))" + (entry.place.isEmpty ? "" : ", \(entry.place.components(separatedBy: "\n")[0])")
    }
}

private extension Locale {
    static let preferred = Locale(identifier: Strings.text("plan.locale"))
}
