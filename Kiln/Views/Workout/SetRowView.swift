import SwiftUI
import SwiftData

/// The values a set is logged with, in the order they are shown.
enum SetField {
    case weight, reps, distance, seconds

    static func fields(for type: EquipmentType) -> [SetField] {
        var fields: [SetField] = []
        if type.tracksWeight { fields.append(.weight) }
        if type.tracksReps { fields.append(.reps) }
        if type.tracksDistance { fields.append(.distance) }
        if type.tracksDuration { fields.append(.seconds) }
        return fields
    }

    func title(for type: EquipmentType) -> String {
        switch self {
        case .weight: return type == .weightedBodyweight ? "+ Lbs" : "Lbs"
        case .reps: return "Reps"
        case .distance: return "Miles"
        case .seconds: return "Secs"
        }
    }

    var width: CGFloat { self == .reps ? 54 : 70 }
}

/// Column widths shared by the rows and the titles above them.
enum SetRowLayout {
    static let height: CGFloat = 64
    static let leading: CGFloat = 22
    static let trailing: CGFloat = 9
    static let spacing: CGFloat = 4
    static let separator: CGFloat = 12
    static let check: CGFloat = 46
}

struct SetRowView: View {
    @Bindable var workoutSet: WorkoutSet
    let equipmentType: EquipmentType
    let previousData: PreFillData?
    let state: SetRowState
    let setNumber: Int
    var onComplete: () -> Void

    @Environment(WorkoutSessionManager.self) private var sessionManager

    private var colors: SetRowColors { ThemeStore.shared.theme.setRowColors(state) }

    var body: some View {
        HStack(spacing: SetRowLayout.spacing) {
            Text(previousLabel ?? "")
                .font(DesignSystem.Typography.number(16, weight: .semibold))
                .foregroundStyle(colors.ink2)
                .lineLimit(1)
                .minimumScaleFactor(0.7)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .leading)
                .contentShape(Rectangle())
                .onTapGesture(perform: complete)
                .accessibilityLabel(previousLabel.map { "Last time \($0)" } ?? "No previous set")

            let fields = SetField.fields(for: equipmentType)
            ForEach(Array(fields.enumerated()), id: \.element) { index, field in
                if index > 0 {
                    Text(verbatim: "×")
                        .font(DesignSystem.Typography.bodyBold)
                        .foregroundStyle(colors.ink2)
                        .frame(width: SetRowLayout.separator)
                        .accessibilityHidden(true)
                }
                input(field)
            }

            Button(action: complete) { check }
                .buttonStyle(.plain)
                .padding(.leading, 6)
                .accessibilityLabel("Set \(setNumber)")
                .accessibilityValue(state == .done ? "Done" : "Not done")
                .accessibilityAddTraits(state == .done ? .isSelected : [])
        }
        .padding(.leading, SetRowLayout.leading)
        .padding(.trailing, SetRowLayout.trailing)
        .frame(height: SetRowLayout.height)
        .background(colors.fill, in: .rect(cornerRadius: DesignSystem.CornerRadius.row, style: .continuous))
        .animation(.easeInOut(duration: 0.25), value: state)
    }

    private func complete() {
        UIApplication.shared.sendAction(#selector(UIResponder.resignFirstResponder), to: nil, from: nil, for: nil)
        onComplete()
    }

    private var check: some View {
        ZStack {
            if state == .done {
                Circle().fill(colors.check)
                Image(systemName: "checkmark")
                    .font(.system(size: 18, weight: .bold))
                    .foregroundStyle(colors.fill)
            } else {
                Circle().strokeBorder(colors.check, lineWidth: 2.5)
            }
        }
        .frame(width: SetRowLayout.check, height: SetRowLayout.check)
        .contentShape(Circle())
    }

    @ViewBuilder
    private func input(_ field: SetField) -> some View {
        let sync: () -> Void = { sessionManager.handleSetValueChange(for: workoutSet) }
        let label = "Set \(setNumber), \(field.title(for: equipmentType))"
        switch field {
        case .weight:
            NumericInputField(value: $workoutSet.weight, placeholder: "lb", accessibilityLabel: label, onValueChanged: sync,
                              textColor: colors.ink, placeholderColor: colors.ink2, width: field.width, allowsNegative: true)
        case .reps:
            IntInputField(value: $workoutSet.reps, placeholder: "reps", accessibilityLabel: label, onValueChanged: sync,
                          textColor: colors.ink, placeholderColor: colors.ink2, width: field.width)
        case .distance:
            NumericInputField(value: $workoutSet.distance, placeholder: "mi", accessibilityLabel: label, incrementStep: 0.1, onValueChanged: sync,
                              textColor: colors.ink, placeholderColor: colors.ink2, width: field.width)
        case .seconds:
            NumericInputField(value: $workoutSet.seconds, placeholder: "sec", accessibilityLabel: label, incrementStep: 5, onValueChanged: sync,
                              textColor: colors.ink, placeholderColor: colors.ink2, width: field.width)
        }
    }

    /// What was done last time, e.g. "55 × 10", "3.0 mi" or "45 s".
    private var previousLabel: String? {
        guard let previousData else { return nil }
        let parts = SetField.fields(for: equipmentType).compactMap { field -> String? in
            switch field {
            case .weight: return previousData.weight.map(\.formattedWeight)
            case .reps:
                return previousData.reps.map { equipmentType.tracksWeight ? "\($0)" : "\($0) reps" }
            case .distance: return previousData.distance.map { String(format: "%.1f mi", $0) }
            case .seconds: return previousData.seconds.map { String(format: "%.0f s", $0) }
            }
        }
        return parts.isEmpty ? nil : parts.joined(separator: " × ")
    }
}
