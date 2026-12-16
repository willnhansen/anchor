import SwiftUI
import SwiftData

@main
struct AnchorApp: App {
    let container: ModelContainer
    @State private var account: AccountStore
    @State private var sync: SyncService

    init() {
        let args = ProcessInfo.processInfo.arguments
        // `-demo` launches with fresh in-memory sample data (handy for screenshots and UI tests).
        let inMemory = args.contains("-demo") || args.contains("-uitesting")
        if args.contains("-uitesting") {
            // Each UI test launch starts like a fresh install (the Keychain session aside).
            for key in ["coachOnly", "skippedValues", "userDisplayName", "syncAccountID", CalendarService.calendarKey] {
                UserDefaults.standard.removeObject(forKey: key)
            }
        }
        let config = ModelConfiguration(isStoredInMemoryOnly: inMemory)
        do {
            container = try ModelContainer(for: Schema(AnchorSchema.models), configurations: config)
        } catch {
            fatalError("Could not open the local store: \(error)")
        }
        if args.contains("-demo") {
            SampleData.load(into: container.mainContext)
        }
        // Navy titles (near-white in dark mode), to go with the harbour-green accent.
        let ink = UIColor(named: "Ink") ?? .label
        // A taller line gives the big title more room under the toolbar buttons.
        let largeTitle = BrandFont.uiFont(size: 40, style: .largeTitle)
        let titleLine = NSMutableParagraphStyle()
        titleLine.minimumLineHeight = largeTitle.lineHeight + 14
        UINavigationBar.appearance().largeTitleTextAttributes = [
            .foregroundColor: ink, .font: largeTitle, .paragraphStyle: titleLine
        ]
        UINavigationBar.appearance().titleTextAttributes = [
            .foregroundColor: ink, .font: BrandFont.uiFont(size: 17, style: .headline)
        ]
        _account = State(initialValue: AccountStore())
        _sync = State(initialValue: SyncService(container: container))
    }

    var body: some Scene {
        WindowGroup {
            RootView()
                .tint(Theme.accent)
                .environment(account)
                .environment(sync)
        }
        .modelContainer(container)
    }
}

struct RootView: View {
    @Environment(AccountStore.self) private var account
    @Environment(SyncService.self) private var sync
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.modelContext) private var modelContext
    @Query private var values: [PersonalValue]
    @AppStorage("coachOnly") private var coachOnly = false
    /// Set when onboarding is finished with no values; they can be added later from the Values tab.
    @AppStorage("skippedValues") private var skippedValues = false

    var body: some View {
        Group {
            if !values.isEmpty || skippedValues {
                MainTabView()
            } else if coachOnly {
                CoachOnlyHomeView()
            } else {
                OnboardingView()
            }
        }
        .onChange(of: account.userID, initial: true) { _, id in sync.accountChanged(to: id) }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active {
                sync.schedule(after: .zero)
                ReminderScheduler.shared.reschedule(in: modelContext)
            }
        }
    }
}

struct MainTabView: View {
    /// Tasks are hidden for now; flip this to bring the tab back.
    static let showsTasks = false

    var body: some View {
        TabView {
            WeekView()
                .tabItem { Label("Week", systemImage: "checklist") }
            if Self.showsTasks {
                TasksView()
                    .tabItem { Label("Tasks", systemImage: "calendar") }
            }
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
    RootView()
        .modelContainer(PreviewStore.container)
        .environment(AccountStore())
        .environment(SyncService(container: PreviewStore.container))
}
