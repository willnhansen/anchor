import SwiftUI
import SwiftData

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
                    Label("Only tasks go to your calendar. Habits never do, so your calendar keeps showing real commitments.",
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
        for index in offsets { context.delete(list[index]) }
        try? context.save()
    }
}

private struct TaskRow: View {
    @Bindable var task: TaskItem

    var body: some View {
        HStack(spacing: 12) {
            Button {
                task.isDone.toggle()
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

    var body: some View {
        NavigationStack {
            Form {
                TextField("What needs doing?", text: $title)
                DatePicker("Due", selection: $due)
                Toggle("Add to Calendar", isOn: $addToCalendar)
            }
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

    private func save() async {
        saving = true
        let task = TaskItem(title: title.trimmingCharacters(in: .whitespaces), dueDate: due)
        context.insert(task)
        if addToCalendar {
            do {
                task.calendarEventID = try await CalendarService.shared.addEvent(title: task.title, due: due)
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
