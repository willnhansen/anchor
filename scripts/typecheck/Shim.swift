// Minimal stand-in for SwiftData's API surface, used only by scripts/typecheck-app.sh
// to typecheck the app when Xcode (and its SwiftData macro plugins) isn't installed.
import SwiftUI
import Observation

protocol PersistentModel: AnyObject, Hashable, Identifiable, Observable {}
extension PersistentModel {
    static func == (l: Self, r: Self) -> Bool { l === r }
    func hash(into h: inout Hasher) { h.combine(ObjectIdentifier(self)) }
}
extension PersonalValue: PersistentModel {}
extension Habit: PersistentModel {}
extension CheckIn: PersistentModel {}
extension TaskItem: PersistentModel {}
extension CoachLink: PersistentModel {}

struct ShimPredicate<T> { let test: (T) -> Bool }
enum Shim { static func predicate<T>(_: T.Type, _ body: @escaping (T) -> Bool) -> ShimPredicate<T> { .init(test: body) } }

final class ModelContext {
    func insert<T: PersistentModel>(_ m: T) {}
    func delete<T: PersistentModel>(_ m: T) {}
    func delete<T: PersistentModel>(model: T.Type) throws {}
    func save() throws {}
}
struct Schema { init(_ models: [any PersistentModel.Type]) {} }
struct ModelConfiguration { init(isStoredInMemoryOnly: Bool = false) {} }
final class ModelContainer {
    init(for schema: Schema, configurations: ModelConfiguration...) throws {}
    @MainActor var mainContext: ModelContext { ModelContext() }
}
@propertyWrapper struct Query<Element: PersistentModel>: DynamicProperty {
    var wrappedValue: [Element] { [] }
    init() {}
    init(filter: ShimPredicate<Element>? = nil) {}
    init<V: Comparable>(filter: ShimPredicate<Element>? = nil, sort: KeyPath<Element, V>, order: SortOrder = .forward) {}
}
extension EnvironmentValues { var modelContext: ModelContext { ModelContext() } }
extension View {
    func modelContainer(_ c: ModelContainer) -> some View { self }
    func modelContainer(for models: [any PersistentModel.Type], inMemory: Bool = false) -> some View { self }
}
extension Scene { func modelContainer(_ c: ModelContainer) -> some Scene { self } }
