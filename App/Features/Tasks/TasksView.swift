import SwiftUI
import SwiftData
import EventKit

/// One-off tasks with due dates. These, and only these, can go to the user's calendar.
struct TasksView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \TaskItem.dueDate) private var tasks: [TaskItem]
    @State private var addingTask = false

    private var open: [TaskItem] { tasks.filter { !$0.isDone } }
    private var done: [TaskItem] { tasks.filter(\.isDone) }

    var body: some View {
        NavigationStack {
            List {
                if tasks.isEmpty {
                    ContentUnavailableView(
                        "No tasks",
                        systemImage: "calendar.badge.plus",
                        description: Text("Add deadlines and one-off to-dos here. Habits live on the Week tab.")
                    )
                }
                if !open.isEmpty {
                    Section("Upcoming") {
                        ForEach(open) { TaskRow(task: $0) }
                            .onDelete { delete(open, at: $0) }
                    }
                }
                if !done.isEmpty {
                    Section("Done") {
                        ForEach(done) { TaskRow(task: $0) }
                            .onDelete { delete(done, at: $0) }
                    }
                }
                Section {
                } footer: {
                    Label("Only tasks go to your calendar, and they stay in step: done tasks are ticked there, deleted ones removed. "
                          + "Habits never go to the calendar, so it keeps showing real commitments.",
                          systemImage: "info.circle")
                }
            }
            .navigationTitle("Tasks")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button { addingTask = true } label: { Label("Add task", systemImage: "plus") }
                }
            }
            .sheet(isPresented: $addingTask) { TaskEditorView() }
        }
    }

    private func delete(_ list: [TaskItem], at offsets: IndexSet) {
        for index in offsets {
            CalendarService.shared.removeEvent(for: list[index])
            context.delete(list[index])
        }
        try? context.save()
    }
}

private struct TaskRow: View {
    @Bindable var task: TaskItem

    var body: some View {
        HStack(spacing: 12) {
            Button {
                task.isDone.toggle()
                CalendarService.shared.update(task)
            } label: {
                Image(systemName: task.isDone ? "checkmark.circle.fill" : "circle")
                    .font(.title2)
                    .foregroundStyle(task.isDone ? Color.accentColor : Color.secondary)
            }
            .buttonStyle(.plain)
            .sensoryFeedback(.impact(weight: .light), trigger: task.isDone)

            VStack(alignment: .leading, spacing: 2) {
                Text(task.title)
                    .strikethrough(task.isDone)
                    .foregroundStyle(task.isDone ? .secondary : .primary)
                HStack(spacing: 4) {
                    Text(task.dueDate, format: .relative(presentation: .named))
                    Text("·")
                    Text(task.dueDate, format: .dateTime.weekday().month().day().hour().minute())
                }
                .font(.caption)
                .foregroundStyle(isOverdue ? .red : .secondary)
            }
            Spacer()
            if task.calendarEventID != nil {
                Image(systemName: "calendar")
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("In calendar")
            }
        }
    }

    private var isOverdue: Bool { !task.isDone && task.dueDate < .now }
}

private struct TaskEditorView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss

    @State private var title = ""
    @State private var due = Calendar.current.date(byAdding: .day, value: 1, to: .now) ?? .now
    @State private var addToCalendar = true
    @State private var saving = false
    @State private var errorMessage: String?
    @AppStorage(CalendarService.calendarKey) private var calendarID = ""
    @State private var calendars: [(account: String, calendars: [EKCalendar])] = []

    var body: some View {
        NavigationStack {
            Form {
                TextField("What needs doing?", text: $title)
                DatePicker("Due", selection: $due)
                Section {
                    Toggle("Add to Calendar", isOn: $addToCalendar)
                    if addToCalendar { calendarChoice }
                } footer: {
                    if addToCalendar {
                        Text("Any calendar on this iPhone works, including Google and Outlook ones added in "
                             + "Settings › Apps › Calendar › Calendar Accounts.")
                    }
                }
            }
            .onAppear(perform: loadCalendars)
            .navigationTitle("New task")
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

    private func loadCalendars() {
        calendars = CalendarService.shared.writableCalendars()
        // A calendar that's gone (account removed) falls back to the default.
        let ids = calendars.flatMap(\.calendars).map(\.calendarIdentifier)
        if !calendarID.isEmpty, !calendars.isEmpty, !ids.contains(calendarID) { calendarID = "" }
    }

    private func save() async {
        saving = true
        let task = TaskItem(title: title.trimmingCharacters(in: .whitespaces), dueDate: due)
        context.insert(task)
        if addToCalendar {
            do {
                task.calendarEventID = try await CalendarService.shared.addEvent(for: task)
            } catch {
                try? context.save()
                errorMessage = error.localizedDescription
                return
            }
        }
        try? context.save()
        dismiss()
    }
}

#Preview {
    TasksView().modelContainer(PreviewStore.container)
}
