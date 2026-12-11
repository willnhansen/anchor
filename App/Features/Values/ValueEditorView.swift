import SwiftUI
import SwiftData

enum ValueEditorTarget: Identifiable {
    /// A new value with a starting colour (the first one not yet used) and its place in the list.
    case new(colorIndex: Int, sortOrder: Int)
    case edit(PersonalValue)
    /// Onboarding: fill in a value but hand it back instead of saving, so nothing is stored until the user finishes.
    case draft(colorIndex: Int, onSave: (ValueDraft) -> Void)

    var id: String {
        switch self {
        case .new: "new"
        case .edit(let value): value.id.uuidString
        case .draft: "draft"
        }
    }
}

/// A value filled in during onboarding, not yet saved.
struct ValueDraft: Identifiable, Equatable {
    let id = UUID()
    var label: String
    var symbol: String
    var colorIndex: Int
    var why: String?
}

/// Add a value, or edit one's name, icon, colour and the one line on why it matters.
struct ValueEditorView: View {
    @Environment(\.modelContext) private var context
    @Environment(\.dismiss) private var dismiss
    let target: ValueEditorTarget

    @State private var label = ""
    @State private var symbol = ""
    @State private var colorIndex = 0
    @State private var why = ""

    static let whyLimit = 140
    static let symbols: [String] = Array(NSOrderedSet(array: SuggestedValue.all.map(\.symbol) + [
        "star.fill", "flame.fill", "bolt.fill", "drop.fill", "figure.run", "figure.mind.and.body",
        "fork.knife", "bed.double.fill", "brain.head.profile", "music.note", "pencil.and.outline",
        "globe.americas.fill", "dollarsign.circle.fill", "briefcase.fill", "graduationcap.fill",
        "camera.fill", "gamecontroller.fill", "pawprint.fill", "sun.max.fill", "cross.case.fill"
    ])).compactMap { $0 as? String }

    private var trimmedLabel: String { label.trimmingCharacters(in: .whitespaces) }

    var body: some View {
        NavigationStack {
            Form {
                Group {
                    Section {
                        HStack(spacing: 12) {
                            Image(systemName: symbol)
                                .font(.title2).foregroundStyle(.white)
                                .frame(width: 48, height: 48)
                                .background(RoundedRectangle(cornerRadius: 12, style: .continuous)
                                    .fill(ValuePalette.color(colorIndex)))
                            TextField("Name", text: $label)
                                .font(.headline)
                                .accessibilityIdentifier("valueLabel")
                        }
                    }

                    Section {
                        TextField("e.g. So I have energy for my kids", text: $why, axis: .vertical)
                            .lineLimit(2...4)
                            .accessibilityIdentifier("valueWhy")
                            .onChange(of: why) { _, new in
                                if new.count > Self.whyLimit { why = String(new.prefix(Self.whyLimit)) }
                            }
                        if !why.isEmpty {
                            Button("Clear", role: .destructive) { why = "" }
                                .accessibilityIdentifier("clearWhy")
                        }
                    } header: {
                        Text("Why it matters")
                    } footer: {
                        Text("\(why.count)/\(Self.whyLimit)")
                            .monospacedDigit()
                            .frame(maxWidth: .infinity, alignment: .trailing)
                    }

                    Section("Colour") {
                        HStack {
                            ForEach(ValuePalette.colors.indices, id: \.self) { index in
                                Button { colorIndex = index } label: {
                                    Circle().fill(ValuePalette.color(index))
                                        .frame(width: 30, height: 30)
                                        .overlay {
                                            if index == colorIndex {
                                                Image(systemName: "checkmark").font(.caption.weight(.bold)).foregroundStyle(.white)
                                            }
                                        }
                                }
                                .buttonStyle(.plain)
                                .frame(maxWidth: .infinity)
                                .accessibilityLabel("Colour \(index + 1)")
                                .accessibilityAddTraits(index == colorIndex ? .isSelected : [])
                            }
                        }
                        .padding(.vertical, 4)
                    }

                    Section("Icon") {
                        LazyVGrid(columns: Array(repeating: GridItem(.flexible()), count: 6), spacing: 12) {
                            ForEach(Self.symbols, id: \.self) { name in
                                Button { symbol = name } label: {
                                    Image(systemName: name)
                                        .font(.title3)
                                        .frame(width: 40, height: 40)
                                        .foregroundStyle(name == symbol ? .white : .primary)
                                        .background(RoundedRectangle(cornerRadius: 10, style: .continuous)
                                            .fill(name == symbol ? ValuePalette.color(colorIndex) : Color.secondary.opacity(0.12)))
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel(name)
                                .accessibilityAddTraits(name == symbol ? .isSelected : [])
                            }
                        }
                        .padding(.vertical, 4)
                    }
                }
                .themedRows()
            }
            .themedList()
            .navigationTitle(isNew ? "New value" : "Edit value")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save", action: save).disabled(trimmedLabel.isEmpty)
                        .accessibilityIdentifier("saveValue")
                }
            }
            .onAppear(perform: load)
        }
    }

    private var isNew: Bool {
        if case .edit = target { return false }
        return true
    }

    private func load() {
        switch target {
        case .new(let color, _), .draft(let color, _):
            symbol = "star.fill"
            colorIndex = color
        case .edit(let value):
            label = value.label
            symbol = value.symbol
            colorIndex = value.colorIndex
            why = value.why ?? ""
        }
    }

    private func save() {
        let trimmedWhy = why.trimmingCharacters(in: .whitespacesAndNewlines)
        if case .draft(_, let onSave) = target {
            onSave(ValueDraft(label: trimmedLabel, symbol: symbol, colorIndex: colorIndex,
                              why: trimmedWhy.isEmpty ? nil : trimmedWhy))
            dismiss()
            return
        }
        let value: PersonalValue
        switch target {
        case .new(_, let sortOrder):
            value = PersonalValue(label: trimmedLabel, sortOrder: sortOrder)
            context.insert(value)
        case .edit(let existing):
            value = existing
        case .draft:
            return
        }
        value.label = trimmedLabel
        value.symbol = symbol
        value.colorIndex = colorIndex
        value.why = trimmedWhy.isEmpty ? nil : trimmedWhy
        value.needsSync = true
        try? context.save()
        ReminderScheduler.shared.reschedule(in: context)
        dismiss()
    }
}
