import SwiftUI
import SwiftData

/// First run: explain the "why", then pick up to five values (or skip). Finishing inserts the
/// values, or marks values as skipped, which flips `RootView` over to the main tabs.
struct OnboardingView: View {
    @Environment(\.modelContext) private var context
    @AppStorage("coachOnly") private var coachOnly = false
    @AppStorage("skippedValues") private var skippedValues = false

    private enum Step { case welcome, values }
    @State private var step: Step = .welcome
    @State private var selected: [SuggestedValue] = []
    /// Values made with "Add your own". They count as chosen; tapping one removes it.
    @State private var custom: [ValueDraft] = []
    @State private var editor: ValueEditorTarget?

    private let maxValues = 5
    private var chosenCount: Int { selected.count + custom.count }

    var body: some View {
        Group {
            switch step {
            case .welcome: welcome
            case .values: valuesPicker
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Theme.page.ignoresSafeArea())
    }

    private var welcome: some View {
        VStack(spacing: 24) {
            Spacer()
            AnchorMark(color: Theme.accent)
                .frame(width: 84, height: 84)
                .accessibilityHidden(true)
            VStack(spacing: 12) {
                Text("Habits that mean something")
                    .brandFont(.largeTitle)
                    .foregroundStyle(Theme.ink)
                    .multilineTextAlignment(.center)
                Text("Tie each habit to something you care about, and let someone you trust see how it's going.")
                    .font(.body)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            Spacer()
            VStack(spacing: 12) {
                Button {
                    withAnimation { step = .values }
                } label: {
                    Text("Choose my values").brandFont(.headline).frame(maxWidth: .infinity)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)

                Button("Explore with sample data") {
                    SampleData.load(into: context)
                }
                .accessibilityIdentifier("loadSampleData")

                if Backend.isConfigured {
                    Button("I'm here to coach someone") { coachOnly = true }
                        .font(.subheadline)
                        .accessibilityIdentifier("coachOnly")
                }
            }
        }
        .padding(24)
    }

    private var valuesPicker: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                Text("What matters to you?")
                    .brandFont(.title1)
                    .foregroundStyle(Theme.ink)
                Text("Pick up to \(maxValues). Every habit you add will serve one of these.")
                    .foregroundStyle(.secondary)
            }

            ScrollView {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 10) {
                    ForEach(SuggestedValue.all) { value in
                        chip(value)
                    }
                    ForEach(custom) { draft in
                        customChip(draft)
                    }
                    addOwnChip
                }
                .padding(.vertical, 2)
            }
            .scrollIndicators(.hidden)

            Button(action: finish) {
                Text(chosenCount == 0 ? "Skip for now" : "Continue with \(chosenCount)")
                    .brandFont(.headline)
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
        }
        .padding(.horizontal, 20)
        .padding(.vertical, 24)
        .sheet(item: $editor) { target in
            ValueEditorView(target: target)
        }
    }

    /// Colours not taken by a custom value, handed out to suggestions in the order they're picked.
    private var freeColors: [Int] {
        let taken = Set(custom.map(\.colorIndex))
        return ValuePalette.colors.indices.filter { !taken.contains($0) }
    }

    private func chip(_ value: SuggestedValue) -> some View {
        let index = selected.firstIndex(of: value)
        let color = index.map { ValuePalette.color(freeColors[$0 % freeColors.count]) }
        return Button {
            if let index {
                selected.remove(at: index)
            } else if chosenCount < maxValues {
                selected.append(value)
            }
        } label: {
            chipLabel(value.label, symbol: value.symbol, fill: color)
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.selection, trigger: index != nil)
        .accessibilityAddTraits(index != nil ? .isSelected : [])
    }

    private func customChip(_ draft: ValueDraft) -> some View {
        Button {
            custom.removeAll { $0.id == draft.id }
        } label: {
            chipLabel(draft.label, symbol: draft.symbol, fill: ValuePalette.color(draft.colorIndex))
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(.isSelected)
        .accessibilityHint("Remove")
    }

    private var addOwnChip: some View {
        Button {
            editor = .draft(colorIndex: freeColors.dropFirst(selected.count).first ?? 0) { draft in
                custom.append(draft)
            }
        } label: {
            Label("Add your own", systemImage: "plus")
                .font(.headline)
                .foregroundStyle(Theme.accent)
                .frame(maxWidth: .infinity, minHeight: 48)
                .background(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .strokeBorder(Theme.accent.opacity(0.5), style: StrokeStyle(lineWidth: 1.5, dash: [5, 4]))
                )
        }
        .buttonStyle(.plain)
        .disabled(chosenCount >= maxValues)
        .opacity(chosenCount >= maxValues ? 0.4 : 1)
        .accessibilityIdentifier("addOwnValue")
    }

    /// Unpicked chips are cards on the cream page; picked ones fill with their value's colour.
    private func chipLabel(_ label: String, symbol: String, fill: Color?) -> some View {
        Label(label, systemImage: symbol)
            .font(.headline)
            .lineLimit(1)
            .minimumScaleFactor(0.8)
            .frame(maxWidth: .infinity, minHeight: 48)
            .padding(.horizontal, 8)
            .foregroundStyle(fill == nil ? Theme.ink : .white)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(fill ?? Theme.card)
                    .shadow(color: Theme.ink.opacity(fill == nil ? 0.05 : 0), radius: 4, y: 1)
            )
    }

    private func finish() {
        guard chosenCount > 0 else {
            skippedValues = true
            return
        }
        for (index, draft) in custom.enumerated() {
            let value = PersonalValue(label: draft.label, symbol: draft.symbol, colorIndex: draft.colorIndex, sortOrder: index)
            value.why = draft.why
            context.insert(value)
        }
        let colors = freeColors
        for (offset, value) in selected.enumerated() {
            context.insert(PersonalValue(label: value.label, symbol: value.symbol,
                                         colorIndex: colors[offset % colors.count], sortOrder: custom.count + offset))
        }
        try? context.save()
    }
}

#Preview {
    OnboardingView().modelContainer(for: AnchorSchema.models, inMemory: true)
}
