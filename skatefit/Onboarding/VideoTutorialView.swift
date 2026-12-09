import SwiftUI

struct VideoTutorialView: View {
    private let cardData: [OnboardingCardData] = [
        OnboardingCardData(icon: "hand.draw", title: "Browse Exercises", description: "Swipe left or right between exercises. Opening an individual exercise is a preview and does not record a workout.", color: .blue, gesture: nil),
        OnboardingCardData(icon: "hand.tap.fill", title: "Read the Instructions", description: "Tap Exercise Instructions or long press the video for form guidance. A tracked session pauses while you read; tap Resume when you are ready to train.", color: .purple, gesture: nil),
        OnboardingCardData(icon: "checkmark.circle.fill", title: "Save or Close", description: "Choose Start Workout to track active time, then Finish and Save Workout to confirm it. Swipe down or Close to leave: previews close immediately, while tracked sessions ask whether to discard. You return to workout details.", color: .orange, gesture: nil)
    ]

    var body: some View {
        OnboardingTemplateView(
            icon: "play.rectangle.fill",
            title: "Using Your Workouts",
            description: "Simple gestures to navigate through your training sessions.",
            cardData: cardData,
            proTip: "Watch the entire exercise once before starting to understand the movement pattern."
        )
    }
}

#Preview {
    VideoTutorialView()
}
