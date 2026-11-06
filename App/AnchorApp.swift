import SwiftUI
import SwiftData

@main
struct AnchorApp: App {
    let container: ModelContainer

    init() {
        let args = ProcessInfo.processInfo.arguments
        // `-demo` launches with fresh in-memory sample data (handy for screenshots and UI tests).
        let inMemory = args.contains("-demo") || args.contains("-uitesting")
        let config = ModelConfiguration(isStoredInMemoryOnly: inMemory)
        do {
            container = try ModelContainer(for: Schema(AnchorSchema.models), configurations: config)
        } catch {
            fatalError("Could not open the local store: \(error)")
        }
        if args.contains("-demo") {
            SampleData.load(into: container.mainContext)
        }
    }

    var body: some Scene {
        WindowGroup {
            RootView()
        }
        .modelContainer(container)
    }
}

struct RootView: View {
    @Query private var values: [PersonalValue]

    var body: some View {
        if values.isEmpty {
            OnboardingView()
        } else {
            MainTabView()
        }
    }
}

struct MainTabView: View {
    var body: some View {
        TabView {
            WeekView()
                .tabItem { Label("Week", systemImage: "checklist") }
            TasksView()
                .tabItem { Label("Tasks", systemImage: "calendar") }
            ValuesView()
                .tabItem { Label("Values", systemImage: "heart.text.square") }
            CoachView()
                .tabItem { Label("Coach", systemImage: "person.badge.shield.checkmark") }
        }
    }
}

/// In-memory container with sample data, for SwiftUI previews.
@MainActor
enum PreviewStore {
    static let container: ModelContainer = {
        let config = ModelConfiguration(isStoredInMemoryOnly: true)
        // swiftlint:disable:next force_try
        let container = try! ModelContainer(for: Schema(AnchorSchema.models), configurations: config)
        SampleData.load(into: container.mainContext)
        return container
    }()
}

#Preview("App") {
    RootView().modelContainer(PreviewStore.container)
}
