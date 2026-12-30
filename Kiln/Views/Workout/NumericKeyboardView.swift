import SwiftUI

struct NumericKeyboardConfig {
    var showDecimalKey: Bool = true
    var incrementStep: Double = 1.0
    var allowsNegative: Bool = false
}

enum NumericKey {
    case digit(Int)
    case decimal
    case toggleSign
    case backspace
}

struct NumericKeyboardView: View {
    let config: NumericKeyboardConfig
    var onKeyTap: (NumericKey) -> Void
    var onDismiss: () -> Void
    var onIncrement: () -> Void
    var onDecrement: () -> Void

    private let keyHeight: CGFloat = 52
    private let spacing: CGFloat = 6

    var body: some View {
        VStack(spacing: 0) {
            Rectangle()
                .fill(DesignSystem.Colors.hairline)
                .frame(height: 1)

            HStack(spacing: spacing) {
                VStack(spacing: spacing) {
                    numpadRow(keys: [1, 2, 3])
                    numpadRow(keys: [4, 5, 6])
                    numpadRow(keys: [7, 8, 9])
                    bottomRow
                }

                VStack(spacing: spacing) {
                    incrementButton
                    decrementButton
                    dismissButton
                }
                .frame(width: 80)
            }
            .padding(spacing)
            .background(DesignSystem.Colors.background)
        }
        .frame(height: 260)
    }

    // MARK: - Numpad Rows

    private func numpadRow(keys: [Int]) -> some View {
        HStack(spacing: spacing) {
            ForEach(keys, id: \.self) { digit in
                digitKey(label: "\(digit)") {
                    onKeyTap(.digit(digit))
                }
            }
        }
    }

    private var bottomRow: some View {
        HStack(spacing: spacing) {
            if config.allowsNegative {
                digitKey(label: "−") {
                    onKeyTap(.toggleSign)
                }
                .accessibilityLabel("Toggle negative sign")
            }
            if config.showDecimalKey {
                digitKey(label: ".") {
                    onKeyTap(.decimal)
                }
            } else if !config.allowsNegative {
                Color.clear.frame(height: keyHeight)
            }
            digitKey(label: "0") {
                onKeyTap(.digit(0))
            }
            iconKey(systemImage: "delete.left") {
                onKeyTap(.backspace)
            }
        }
    }

    // MARK: - Action Buttons

    private var dismissButton: some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            onDismiss()
        } label: {
            Text("Done")
                .font(DesignSystem.Typography.button)
                .foregroundStyle(DesignSystem.Colors.onAccent)
                .frame(maxWidth: .infinity)
                .frame(height: keyHeight)
                .background(DesignSystem.Colors.accent, in: .rect(cornerRadius: DesignSystem.CornerRadius.control, style: .continuous))
        }
    }

    private var decrementButton: some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            onDecrement()
        } label: {
            HStack(spacing: 4) {
                Text("−")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(DesignSystem.Colors.ink)
                Text("Less")
                    .font(DesignSystem.Typography.caption)
                    .foregroundStyle(DesignSystem.Colors.ink2)
            }
            .frame(maxWidth: .infinity)
            .frame(height: keyHeight)
            .card(cornerRadius: DesignSystem.CornerRadius.control)
        }
    }

    private var incrementButton: some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            onIncrement()
        } label: {
            HStack(spacing: 4) {
                Text("+")
                    .font(.system(size: 22, weight: .semibold))
                    .foregroundStyle(DesignSystem.Colors.ink)
                Text("More")
                    .font(DesignSystem.Typography.caption)
                    .foregroundStyle(DesignSystem.Colors.ink2)
            }
            .frame(maxWidth: .infinity)
            .frame(height: keyHeight)
            .card(cornerRadius: DesignSystem.CornerRadius.control)
        }
    }

    // MARK: - Key Button Helpers

    private func digitKey(label: String, action: @escaping () -> Void) -> some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            action()
        } label: {
            Text(label)
                .font(DesignSystem.Typography.number(22, weight: .semibold))
                .foregroundStyle(DesignSystem.Colors.ink)
                .frame(maxWidth: .infinity)
                .frame(height: keyHeight)
                .card(cornerRadius: DesignSystem.CornerRadius.control)
        }
    }

    private func iconKey(systemImage: String, action: @escaping () -> Void) -> some View {
        Button {
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            action()
        } label: {
            Image(systemName: systemImage)
                .font(.system(size: 18, weight: .medium))
                .foregroundStyle(DesignSystem.Colors.ink)
                .frame(maxWidth: .infinity)
                .frame(height: keyHeight)
                .card(cornerRadius: DesignSystem.CornerRadius.control)
        }
    }
}
