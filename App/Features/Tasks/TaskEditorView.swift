import SwiftUI
import SwiftData
import EventKit

/// Create or edit a task. Calendar changes follow: renaming or moving the due time updates the
/// event, switching "Add to Calendar" off removes it, and picking another calendar moves it there.
struct TaskEditorView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    /// nil = new task.
    let task: TaskItem?

    @State private var title = ""
    @State private var due = Calendar.current.date(byAdding: .day, value: 1, to: .now) ?? .now
    @State private var addToCalendar = true
    @State private var calendarID = ""
    @State private var saving = false
    @State private var errorMessage: String?
    @State private var confirmingDelete = false
    /// The calendar new tasks go to; set from the last choice.
    @AppStorage(CalendarService.calendarKey) private var savedCalendarID = ""
    @State private var calendars: [(account: String, calendars: [EKCalendar])] = []

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    TextField("What needs doing?", text: $title)
                        .accessibilityIdentifier("taskTitle")
                    DatePicker("Due", selection: $due)
                    Section {
                        Toggle("Add to Calendar", isOn: $addToCalendar)
                            .accessibilityIdentifier("addToCalendar")
                        if addToCalendar { calendarChoice }
                    } footer: {
                        if addToCalendar {
                            Text("Any calendar on this iPhone works, including Google and Outlook ones added in "
                                 + "Settings › Apps › Calendar › Calendar Accounts. Edits you make there come back here.")
                        }
                    }
                    if task != nil {
                        Section {
                            Button("Delete task", role: .destructive) { confirmingDelete = true }
                        }
                    }
                }
                .themedRows()
            }
            .themedList()
            .onAppear(perform: load)
            .navigationTitle(task == nil ? "New task" : "Edit task")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { Task { await save() } }
                        .disabled(title.trimmingCharacters(in: .whitespaces).isEmpty || saving)
                }
            }
            .alert("Saved without calendar", isPresented: Binding(
                get: { errorMessage != nil },
                set: { if !$0 { errorMessage = nil } }
            )) {
                Button("OK") { errorMessage = nil; dismiss() }
            } message: {
                Text(errorMessage ?? "")
            }
            .confirmationDialog("Delete this task?", isPresented: $confirmingDelete, titleVisibility: .visible) {
                Button("Delete", role: .destructive) {
                    if let task {
                        CalendarService.shared.removeEvent(for: task)
                        context.delete(task)
                        try? context.save()
                    }
                    dismiss()
                }
            } message: {
                if task?.calendarEventID != nil { Text("Its calendar event is removed too.") }
            }
        }
    }

    @ViewBuilder
    private var calendarChoice: some View {
        if calendars.isEmpty {
            Button("Choose calendar…") {
                Task {
                    if await CalendarService.shared.requestAccess() { loadCalendars() }
                }
            }
            .accessibilityIdentifier("chooseCalendar")
        } else {
            Picker("Calendar", selection: $calendarID) {
                Text("Phone's default calendar").tag("")
                ForEach(calendars, id: \.account) { group in
                    Section(group.account) {
                        ForEach(group.calendars, id: \.calendarIdentifier) { calendar in
                            Label {
                                Text(calendar.title)
                            } icon: {
                                Image(systemName: "circle.fill").foregroundStyle(Color(cgColor: calendar.cgColor))
                            }
                            .tag(calendar.calendarIdentifier)
                        }
                    }
                }
            }
            .accessibilityIdentifier("calendarPicker")
        }
    }

    private func load() {
        if let task {
            title = task.title
            due = task.dueDate
            addToCalendar = task.calendarEventID != nil
            calendarID = CalendarService.shared.calendarID(of: task) ?? savedCalendarID
        } else {
            calendarID = savedCalendarID
        }
        loadCalendars()
    }

    private func loadCalendars() {
        calendars = CalendarService.shared.writableCalendars()
        // A calendar that's gone (account removed) falls back to the default.
        let ids = calendars.flatMap(\.calendars).map(\.calendarIdentifier)
        if !calendarID.isEmpty, !calendars.isEmpty, !ids.contains(calendarID) { calendarID = "" }
    }

    private func save() async {
        saving = true
        let trimmed = title.trimmingCharacters(in: .whitespaces)
        let target = task ?? TaskItem(title: trimmed, dueDate: due)
        if task == nil { context.insert(target) }
        target.title = trimmed
        target.dueDate = due
        if addToCalendar { savedCalendarID = calendarID }

        switch (addToCalendar, target.calendarEventID != nil) {
        case (true, true):
            CalendarService.shared.update(target, moveTo: calendarID)
        case (true, false):
            do {
                target.calendarEventID = try await CalendarService.shared.addEvent(for: target, in: calendarID)
            } catch {
                try? context.save()
                errorMessage = error.localizedDescription
                return
            }
        case (false, true):
            CalendarService.shared.removeEvent(for: target)
        case (false, false):
            break
        }
        try? context.save()
        dismiss()
    }
}
