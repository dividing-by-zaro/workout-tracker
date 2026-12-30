import SwiftUI

/// Messages sent one after another run into each other.
struct MeltChatBubbles: View {
    let texts: [String]

    var body: some View {
        VStack(alignment: .trailing, spacing: 0) {
            ForEach(Array(texts.enumerated()), id: \.offset) { index, text in
                if index > 0 {
                    // Fits below the straight part of even the shortest bubble.
                    NeckShape(width: 0.7)
                        .fill(DesignSystem.Colors.accent)
                        .padding(.vertical, -0.5)
                        .frame(width: 44, height: 10)
                        .padding(.trailing, 23)
                        .accessibilityHidden(true)
                }
                Text(text)
                    .font(DesignSystem.Typography.sans(18, weight: .semibold))
                    .tracking(-0.4)
                    .foregroundStyle(DesignSystem.Colors.onAccent)
                    .textSelection(.enabled)
                    .padding(.horizontal, 20)
                    .padding(.vertical, 11)
                    .frame(minWidth: 90)
                    .background(DesignSystem.Colors.accent, in: .rect(cornerRadius: 22))
            }
        }
        .padding(.leading, 40)
        .frame(maxWidth: .infinity, alignment: .trailing)
    }
}

struct MeltChatInput: View {
    let model: ChatInputModel
    private let height: CGFloat = 54

    var body: some View {
        let ground: MeltGround = model.isSecondary ? .surface : .accent
        HStack(alignment: .bottom, spacing: 8) {
            TextField("Message", text: model.text, prompt: Text(model.prompt).foregroundStyle(ground.ink2), axis: .vertical)
                .lineLimit(1...6)
                .font(DesignSystem.Typography.sans(17, weight: .semibold))
                .foregroundStyle(ground.ink)
                .tint(ground.ink)
                .focused(model.focus)
                .padding(.horizontal, 22)
                .padding(.vertical, 14)
                .frame(minHeight: height)
                .contentShape(Rectangle())
                .onTapGesture { model.focus.wrappedValue = true }
            Button(action: model.send) {
                Image(systemName: "arrow.up")
                    .font(.system(size: 20, weight: .bold))
                    .foregroundStyle(model.canSend ? ground.ink : ground.ink2)
                    .frame(width: height, height: height)
                    .contentShape(Circle())
            }
            .buttonStyle(.plain)
            .disabled(!model.canSend)
            .accessibilityLabel("Send")
        }
        .background { InputShape(buttonSize: height, gap: 8).fill(ground.fill) }
    }
}

/// The text field and the round button at its lower right, joined by a neck.
private struct InputShape: Shape {
    let buttonSize: CGFloat
    let gap: CGFloat

    func path(in rect: CGRect) -> Path {
        let radius = buttonSize / 2
        let field = CGRect(x: 0, y: 0, width: rect.width - buttonSize - gap, height: rect.height)
        let y = rect.maxY - radius
        let button = CGPoint(x: rect.maxX - radius, y: y)
        return Path(roundedRect: field, cornerRadius: radius)
            .union(.drop(at: button, radius: radius))
            .union(.neck(from: CGPoint(x: field.maxX - radius, y: y), radius, to: button, radius, waist: 11))
    }
}
