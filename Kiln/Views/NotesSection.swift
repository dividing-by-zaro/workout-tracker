import SwiftUI

/// A note, or a prompt to write one. Tap to edit.
struct NotesSection: View {
    let title: String
    let placeholder: String
    @Binding var notes: String?
    var onSave: (() -> Void)? = nil

    @State private var showEditor = false

    private var displayText: String? {
        guard let trimmed = notes?.trimmingCharacters(in: .whitespacesAndNewlines),
              !trimmed.isEmpty else { return nil }
        return trimmed
    }

    var body: some View {
        Button {
            showEditor = true
        } label: {
            content
        }
        .buttonStyle(.plain)
        .sheet(isPresented: $showEditor) {
            NotesEditorSheet(title: title, notes: $notes, onSave: onSave)
        }
    }

    private var content: some View {
        Text(displayText ?? placeholder)
            .font(DesignSystem.Typography.body)
            .foregroundStyle(displayText == nil ? DesignSystem.Colors.ink3 : DesignSystem.Colors.ink2)
            .multilineTextAlignment(.leading)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
    }
}

struct NotesEditorSheet: View {
    let title: String
    @Binding var notes: String?
    var onSave: (() -> Void)? = nil
    @Environment(\.dismiss) private var dismiss
    @State private var draft: String = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        NavigationStack {
            TextEditor(text: $draft)
                .font(DesignSystem.Typography.sans(16))
                .foregroundStyle(DesignSystem.Colors.ink)
                .scrollContentBackground(.hidden)
                .padding(DesignSystem.Spacing.sm)
                .focused($isFocused)
                .background(DesignSystem.Colors.background)
                .navigationTitle(title)
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { dismiss() }
                            .font(DesignSystem.Typography.button)
                            .foregroundStyle(DesignSystem.Colors.ink2)
                    }
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Save") {
                            let trimmed = draft.trimmingCharacters(in: .whitespacesAndNewlines)
                            notes = trimmed.isEmpty ? nil : trimmed
                            onSave?()
                            dismiss()
                        }
                        .font(DesignSystem.Typography.button)
                        .foregroundStyle(DesignSystem.Colors.accent)
                    }
                }
                .onAppear {
                    draft = notes ?? ""
                    isFocused = true
                }
        }
        .presentationDetents([.medium, .large])
    }
}
