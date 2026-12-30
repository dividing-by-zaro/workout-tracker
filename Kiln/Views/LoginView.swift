import SwiftUI

struct LoginView: View {
    @Environment(AuthService.self) private var authService
    @State private var apiKey = ""
    @FocusState private var isFieldFocused: Bool

    private var isLoading: Bool { authService.state == .authenticating }
    private var canConnect: Bool { !apiKey.trimmingCharacters(in: .whitespaces).isEmpty && !isLoading }

    var body: some View {
        VStack(alignment: .leading, spacing: DesignSystem.Spacing.lg) {
            Spacer()

            ThemeStore.shared.theme.wordmark("Kiln", width: 260, lineLimit: 1)

            Text("You're firing yourself in the kiln and becoming hard as a brick.")
                .font(DesignSystem.Typography.sans(18, weight: .semibold))
                .foregroundStyle(DesignSystem.Colors.ink2)

            Spacer()

            VStack(alignment: .leading, spacing: DesignSystem.Spacing.card) {
                Text("Enter your API key to begin.")
                    .font(DesignSystem.Typography.caption)
                    .foregroundStyle(DesignSystem.Colors.ink3)

                TextField("API key", text: $apiKey, prompt: Text("API key").foregroundStyle(DesignSystem.Colors.ink3))
                    .textContentType(.password)
                    .autocorrectionDisabled()
                    .textInputAutocapitalization(.never)
                    .font(DesignSystem.Typography.body)
                    .foregroundStyle(DesignSystem.Colors.ink)
                    .tint(DesignSystem.Colors.accent)
                    .padding(.horizontal, 20)
                    .frame(height: 56)
                    .card(cornerRadius: DesignSystem.CornerRadius.button)
                    .focused($isFieldFocused)

                if let error = authService.errorMessage {
                    Text(error)
                        .font(DesignSystem.Typography.caption)
                        .foregroundStyle(DesignSystem.Colors.danger)
                }

                Button {
                    let trimmed = apiKey.trimmingCharacters(in: .whitespaces)
                    Task { await authService.login(apiKey: trimmed) }
                } label: {
                    HStack(spacing: DesignSystem.Spacing.sm) {
                        if isLoading {
                            ProgressView().tint(DesignSystem.Colors.onAccent)
                        }
                        Text(isLoading ? "Connecting..." : "Connect")
                    }
                }
                .buttonStyle(.primary)
                .disabled(!canConnect)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, DesignSystem.Spacing.lg)
        .padding(.bottom, DesignSystem.Spacing.md)
        .screenBackground()
        .onTapGesture { isFieldFocused = false }
    }
}
