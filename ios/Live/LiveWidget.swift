import ActivityKit
import SwiftUI
import WidgetKit

/// Draws the drive outside the app. What it draws is in `Shared/LiveViews.swift`.
@main
struct LiveWidget: Widget {
    var body: some WidgetConfiguration {
        ActivityConfiguration(for: LiveDrive.self) { context in
            LiveAnywhere(state: context.state, isStale: context.isStale)
                .activityBackgroundTint(.coal)
                .activitySystemActionForegroundColor(.white)
        } dynamicIsland: { context in
            let (state, isStale) = (context.state, context.isStale)
            return DynamicIsland {
                DynamicIslandExpandedRegion(.bottom) { LiveBoard(state: state, isStale: isStale, isLow: true) }
            } compactLeading: {
                LiveMark(state: state, isStale: isStale)
            } compactTrailing: {
                LiveDistance(state: state, isStale: isStale)
            } minimal: {
                LiveMark(state: state, isStale: isStale, hasText: false)
            }
        }
        .withGlance()
    }
}

private extension WidgetConfiguration {
    /// CarPlay's Dashboard and a watch get a picture of their own. Before iOS 18 there is none.
    func withGlance() -> some WidgetConfiguration {
        if #available(iOS 18, *) { return supplementalActivityFamilies([.small]) } else { return self }
    }
}

private struct LiveAnywhere: View {
    let state: LiveDrive.ContentState
    let isStale: Bool

    var body: some View {
        if #available(iOS 18, *) { ByFamily(state: state, isStale: isStale) } else {
            LiveBoard(state: state, isStale: isStale)
        }
    }
}

@available(iOS 18, *)
private struct ByFamily: View {
    let state: LiveDrive.ContentState
    let isStale: Bool
    @Environment(\.activityFamily) private var family

    var body: some View {
        if family == .small { LiveGlance(state: state, isStale: isStale) } else {
            LiveBoard(state: state, isStale: isStale)
        }
    }
}
