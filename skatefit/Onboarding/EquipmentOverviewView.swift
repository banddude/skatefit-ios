import SwiftUI

struct EquipmentOverviewView: View {
    private let cardData: [OnboardingCardData] = [
        OnboardingCardData(icon: "circle.dashed", title: "Resistance Bands", description: "Choose a band you can control; inspect it before use", color: .mint, gesture: nil),
        OnboardingCardData(icon: "dumbbell.fill", title: "Dumbbells", description: "Use a load that allows controlled movement", color: .blue, gesture: nil),
        OnboardingCardData(icon: "circle.fill", title: "Medicine Ball", description: "Use a comfortable size and load for the exercise", color: .purple, gesture: nil),
        OnboardingCardData(icon: "square.stack.3d.up", title: "Step/Box", description: "Use a low, stable, non-slip platform", color: .orange, gesture: nil)
    ]

    var body: some View {
        OnboardingTemplateView(
            icon: "dumbbell.fill",
            title: "What You'll Need",
            description: "Check each workout’s equipment list before you start.",
            cardData: cardData,
            proTip: "Use the equipment filters. Skip a drill if you lack a suitable setup or a stated alternative."
        )
    }
}

#Preview {
    EquipmentOverviewView()
}