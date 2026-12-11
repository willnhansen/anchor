import SwiftUI
import SwiftData
import EventKit
import Combine

/// One-off tasks with due dates. These, and only these, can go to the user's calendar.
struct TasksView: View {
    @Environment(\.modelContext) private var context
    @Query(sort: \TaskItem.dueDate) private var tasks: [TaskItem]
    @Environment(\.scenePhase) private var scenePhase
    @State private var addingTask = false
    @State private var editing: TaskItem?

    private var open: [TaskItem] { tasks.filter { !$0.isDone } }
    private var done: [TaskItem] { tasks.filter(\.isDone) }

    var body: some View {
        NavigationStack {
            List {
                Group {
                    if tasks.isEmpty {
                        ContentUnavailableView(
                            "No tasks",
                            systemImage: "calendar.badge.plus",
                            description: Text("Add deadlines and one-off to-dos here. Habits live on the Week tab.")
                        )
                    }
                    if !open.isEmpty {
                        Section("Upcoming") {
                            ForEach(open) { task in TaskRow(task: task) { editing = task } }
                                .onDelete { delete(open, at: $0) }
                        }
                    }
                    if !done.isEmpty {
                        Section("Done") {
                            ForEach(done) { task in TaskRow(task: task) { editing = task } }
                                .onDelete { delete(done, at: $0) }
                        }
                    }
                }
                .themedRows()
            }
            .themedList()
            .navigationTitle("Tasks")
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button { addingTask = true } label: { Label("Add task", systemImage: "plus") }
                }
            }
            .sheet(isPresented: $addingTask) { TaskEditorView(task: nil) }
            .sheet(item: $editing) { TaskEditorView(task: $0) }
            // Edits made in the Calendar app come back here.
            .onAppear(perform: pullCalendarChanges)
            .onReceive(NotificationCenter.default.publisher(for: .EKEventStoreChanged)) { _ in pullCalendarChanges() }
            .onChange(of: scenePhase) { _, phase in if phase == .active { pullCalendarChanges() } }
        }
    }

    private func pullCalendarChanges() {
        if CalendarService.shared.pullChanges(into: tasks) { try? context.save() }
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
    var edit: () -> Void

    var body: some View {
        HStack(spacing: 12) {
            Button {
                task.isDone.toggle()
                CalendarService.shared.update(task, doneChanged: true)
            } label: {
                Image(systemName: task.isDone ? "checkmark.circle.fill" : "circle")
                    .font(.title)
                    .foregroundStyle(task.isDone ? Theme.accent : Color.secondary)
            }
            .buttonStyle(.plain)
            .sensoryFeedback(.impact(weight: .light), trigger: task.isDone)

            // Tap the text to edit; the circle stays a one-tap check-off.
            Button(action: edit) {
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(task.title)
                            .brandFont(.body, weight: 600)
                            .strikethrough(task.isDone)
                            .foregroundStyle(task.isDone ? .secondary : .primary)
                        HStack(spacing: 4) {
                            Text(task.dueDate, format: .relative(presentation: .named))
                            Text("·")
                            Text(task.dueDate, format: .dateTime.weekday().month().day().hour().minute())
                        }
                        .font(.footnote)
                        .foregroundStyle(isOverdue ? .red : .secondary)
                    }
                    Spacer()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityIdentifier("editTask-\(task.title)")

            if task.calendarEventID != nil {
                Image(systemName: "calendar")
                    .foregroundStyle(.secondary)
                    .accessibilityLabel("In calendar")
            }
        }
    }

    private var isOverdue: Bool { !task.isDone && task.dueDate < .now }
}

#Preview {
    TasksView().modelContainer(PreviewStore.container)
}
