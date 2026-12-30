import SwiftUI

struct RestTimerView: View {
    let restTimer: RestTimerService
    var onSkip: (() -> Void)? = nil

    var body: some View {
        if restTimer.isRunning {
            ThemeStore.shared.theme.restTimer(RestTimerModel(
                remainingSeconds: restTimer.remainingSeconds,
                remainingFraction: 1 - restTimer.progress,
                skip: { onSkip?() ?? restTimer.stop() }
            ))
        }
    }
}
