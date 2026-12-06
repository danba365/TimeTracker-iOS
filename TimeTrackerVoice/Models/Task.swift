import Foundation

// MARK: - Task Models

enum Priority: String, Codable, CaseIterable {
    case low, medium, high
}

enum TaskStatus: String, Codable, CaseIterable {
    case todo
    case inProgress = "in_progress"
    case done
    case missed
}

enum TaskType: String, Codable {
    case task, reminder, idea, social

    // Fall back to .task for any unknown/future type so the whole task
    // list never fails to decode because of one new value.
    init(from decoder: Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = TaskType(rawValue: raw) ?? .task
    }
}

struct TaskItem: Identifiable, Codable {
    let id: String
    var title: String
    var description: String?
    var date: String  // YYYY-MM-DD
    var startTime: String?  // HH:MM
    var endTime: String?
    var priority: Priority
    var status: TaskStatus
    var taskType: TaskType
    var categoryId: String?
    var tags: [String]
    var isRecurring: Bool
    var parentTaskId: String?  // For recurring task instances
    var linkUrl: String?  // Optional web link (Social Plans: a movie, show or place)
    var lifeAreaKey: String?  // tasks.life_area: one of the 6 life areas, or nil
    var durationMinutes: Int?  // tasks.duration_minutes: time it counts toward its area
    var googleEventId: String?  // Google Calendar meeting this task was created from (marked done)
    var createdAt: String
    var updatedAt: String
    
    enum CodingKeys: String, CodingKey {
        case id, title, description, date, priority, status, tags
        case startTime = "start_time"
        case endTime = "end_time"
        case taskType = "task_type"
        case categoryId = "category_id"
        case isRecurring = "is_recurring"
        case parentTaskId = "parent_task_id"
        case linkUrl = "link_url"
        case lifeAreaKey = "life_area"
        case durationMinutes = "duration_minutes"
        case googleEventId = "google_event_id"
        case createdAt = "created_at"
        case updatedAt = "updated_at"
    }

    /// The life area this task counts toward (nil if untagged or an unknown key).
    var lifeArea: SunriseTheme.LifeArea? { SunriseTheme.LifeArea(key: lifeAreaKey) }
    
    /// Returns true if this task should be displayed on a given date
    /// Recurring parent tasks are only shown on their original date, not on instance dates
    var isDisplayableTask: Bool {
        // Non-recurring tasks are always displayable
        if !isRecurring {
            return true
        }
        // Recurring instances (have parent) are displayable
        if parentTaskId != nil {
            return true
        }
        // Recurring parent tasks - we'll filter these in the view
        // to only show on their original creation date
        return true
    }
}

struct Category: Identifiable, Codable {
    let id: String
    var key: String?
    var name: String
    var color: String
    var icon: String?
    var createdAt: String
    var updatedAt: String
    
    enum CodingKeys: String, CodingKey {
        case id, key, name, color, icon
        case createdAt = "created_at"
        case updatedAt = "updated_at"
    }
}

// MARK: - Create/Update Inputs

struct CreateTaskInput: Codable {
    var title: String
    var description: String?
    var date: String
    var startTime: String?
    var endTime: String?
    var priority: Priority = .medium
    var status: TaskStatus = .todo
    var taskType: TaskType = .task
    var categoryId: String?
    var tags: [String] = []
    var isRecurring: Bool = false
    var userId: String?  // Required for Supabase RLS
    var linkUrl: String?
    /// Left out of the request when nil, so creating tasks keeps working
    /// before the life-areas migration has run.
    var lifeAreaKey: String?
    var durationMinutes: Int?
    var googleEventId: String?  // Sent only when set, so plain task saves never depend on the column
    
    enum CodingKeys: String, CodingKey {
        case title, description, date, priority, status, tags
        case startTime = "start_time"
        case endTime = "end_time"
        case taskType = "task_type"
        case categoryId = "category_id"
        case isRecurring = "is_recurring"
        case userId = "user_id"
        case linkUrl = "link_url"
        case lifeAreaKey = "life_area"
        case durationMinutes = "duration_minutes"
        case googleEventId = "google_event_id"
    }
}

// MARK: - Meetings marked done

extension CreateTaskInput {
    /// The done task created when a timed meeting is marked done (same rules as the web app).
    /// A snapshot: later changes in Google don't touch it. A meeting that ends after midnight keeps
    /// its start; its end is capped at 23:59. A missing or non-http(s) link is dropped.
    init(meeting: CalendarEvent, userId: String?) {
        var end = meeting.endTime
        if let start = meeting.startTime, let e = end, e < start { end = "23:59" }
        let scheme = meeting.link.flatMap { URL(string: $0)?.scheme?.lowercased() }
        let location = meeting.location?.trimmingCharacters(in: .whitespacesAndNewlines)
        self.init(
            title: meeting.title,
            description: (location?.isEmpty ?? true) ? nil : meeting.location,
            date: meeting.date,
            startTime: meeting.startTime,
            endTime: end,
            priority: .medium,
            status: .done,
            taskType: .task,
            categoryId: nil,
            userId: userId,
            linkUrl: (scheme == "http" || scheme == "https") ? meeting.link : nil,
            googleEventId: meeting.id
        )
    }
}

extension TaskItem {
    /// True when the owner added something to a meeting's done task that deleting it would lose:
    /// a category, attachments, or notes other than the meeting's copied location.
    func hasAddedDetails(meetingLocation: String?, hasAttachments: Bool) -> Bool {
        if categoryId != nil || hasAttachments { return true }
        let notes = description?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        let location = meetingLocation?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return !notes.isEmpty && notes != location
    }

    /// Whether undoing a meeting's done task must ask before deleting it. Decides from the server's
    /// current copy of the task and its file count (details are added on the web, so the phone's copy
    /// can be stale). nil means that read failed: ask rather than risk deleting what was added.
    static func undoNeedsConfirmation(current: TaskItem?, attachmentCount: Int?, meetingLocation: String?) -> Bool {
        guard let current, let attachmentCount else { return true }
        return current.hasAddedDetails(meetingLocation: meetingLocation, hasAttachments: attachmentCount > 0)
    }
}

struct UpdateTaskInput: Codable {
    var title: String?
    var description: String?
    var date: String?
    var startTime: String?
    var endTime: String?
    var priority: Priority?
    var status: TaskStatus?
    var taskType: TaskType?
    /// nil leaves the link alone; .some(nil) clears it (sent as JSON null).
    var linkUrl: String?? = nil
    /// Same nil / .some(nil) rule as linkUrl.
    var lifeAreaKey: String?? = nil
    var durationMinutes: Int?? = nil
    
    enum CodingKeys: String, CodingKey {
        case title, description, date, priority, status
        case startTime = "start_time"
        case endTime = "end_time"
        case taskType = "task_type"
        case linkUrl = "link_url"
        case lifeAreaKey = "life_area"
        case durationMinutes = "duration_minutes"
    }
}

// MARK: - User

struct User: Codable {
    let id: String
    let email: String
    let createdAt: String?
    
    enum CodingKeys: String, CodingKey {
        case id, email
        case createdAt = "created_at"
    }
}

// MARK: - Links

enum TaskLink {
    /// Accepts "imdb.com/..." or a full http(s) URL. Returns nil for anything else.
    static func normalize(_ raw: String) -> URL? {
        let text = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        let withScheme = text.range(of: "^[a-zA-Z][a-zA-Z0-9+.-]*:", options: .regularExpression) != nil
            ? text : "https://\(text)"
        guard let url = URL(string: withScheme),
              let scheme = url.scheme?.lowercased(), scheme == "http" || scheme == "https",
              let host = url.host, host.contains(".") else { return nil }
        return url
    }

    /// Short label for a link, e.g. "imdb.com".
    static func label(for url: URL) -> String {
        guard let host = url.host else { return url.absoluteString }
        return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
    }
}
