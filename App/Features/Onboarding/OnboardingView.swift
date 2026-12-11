import SwiftUI
import SwiftData

/// First run: explain the "why", then pick 3–5 values. Finishing inserts the values, which
/// flips `RootView` over to the main tabs.
struct OnboardingView: View {
    @Environment(\.modelContext) private var context
    @AppStorage("coachOnly") private var coachOnly = false

    private enum Step { case welcome, values }
    @State private var step: Step = .welcome
    @State private var selected: [SuggestedValue] = []
    @State private var custom: [SuggestedValue] = []
    @State private var customText = ""

    private let range = 3...5

    var body: some View {
        switch step {
        case .welcome: welcome
        case .values: valuesPicker
        }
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
        .themedScreen()
    }

    private var valuesPicker: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                Text("What matters to you?")
                    .brandFont(.title1)
                    .foregroundStyle(Theme.ink)
                Text("Pick \(range.lowerBound)–\(range.upperBound). Every habit you add will serve one of these.")
                    .foregroundStyle(.secondary)
            }

            ScrollView {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 140), spacing: 10)], spacing: 10) {
                    ForEach(SuggestedValue.all + custom) { value in
                        chip(value)
                    }
                }
                HStack {
                    TextField("Add your own", text: $customText)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit(addCustom)
                    Button("Add", action: addCustom)
                        .disabled(customText.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                .padding(.top, 8)
            }
            .themedScreen()

            Button {
                finish()
            } label: {
                Text(selected.count < range.lowerBound
                     ? "Pick \(range.lowerBound - selected.count) more"
                     : "Continue with \(selected.count)")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.large)
            .disabled(!range.contains(selected.count))
        }
        .padding(24)
    }

    private func chip(_ value: SuggestedValue) -> some View {
        let index = selected.firstIndex(of: value)
        let isOn = index != nil
        let color = ValuePalette.color(index ?? 0)
        return Button {
            if let index {
                selected.remove(at: index)
            } else if selected.count < range.upperBound {
                selected.append(value)
            }
        } label: {
            Label(value.label, systemImage: value.symbol)
                .font(.headline)
                .frame(maxWidth: .infinity, minHeight: 44)
                .foregroundStyle(isOn ? .white : .primary)
                .background(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .fill(isOn ? AnyShapeStyle(color) : AnyShapeStyle(.background.secondary))
                )
        }
        .buttonStyle(.plain)
        .sensoryFeedback(.selection, trigger: isOn)
    }

    private func addCustom() {
        let label = customText.trimmingCharacters(in: .whitespaces)
        guard !label.isEmpty else { return }
        let value = SuggestedValue(label: label, symbol: "star.fill")
        if !custom.contains(value) && !SuggestedValue.all.contains(value) {
            custom.append(value)
        }
        if selected.count < range.upperBound && !selected.contains(value) {
            selected.append(value)
        }
        customText = ""
    }

    private func finish() {
        for (index, value) in selected.enumerated() {
            context.insert(PersonalValue(label: value.label, symbol: value.symbol, colorIndex: index, sortOrder: index))
        }
        try? context.save()
    }
}

#Preview {
    OnboardingView().modelContainer(for: AnchorSchema.models, inMemory: true)
}
