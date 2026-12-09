import SwiftUI

struct DifficultyExplanationView: View {
    private let cardData: [OnboardingCardData] = [
        OnboardingCardData(icon: nil, title: "Beginner", description: "Start with comfortable range, control, and a manageable load. Follow each exercise’s guidance.", color: .mint, gesture: nil),
        OnboardingCardData(icon: nil, title: "Intermediate", description: "Progress only when the beginner option feels controlled. A difficulty label does not set a safe weight.", color: .blue, gesture: nil),
        OnboardingCardData(icon: nil, title: "Advanced", description: "Optional progressions for experienced users. More weight or impact is not required for a useful session.", color: .purple, gesture: nil)
    ]

    var body: some View {
        OnboardingTemplateView(
            icon: "figure.strengthtraining.traditional",
            title: "Difficulty Levels",
            description: "Each workout has three difficulty options. Choose any level when you start a workout session.",
            cardData: cardData,
            proTip: "Select your preferred difficulty each time you start a workout"
        )
    }
}

#Preview {
    DifficultyExplanationView()
}