import SwiftUI

/// The five buttons on a Garmin Forerunner 165 (and most 5-button Garmins).
enum WatchButton: CaseIterable, Hashable {
    case light, up, down, start, back

    var label: String {
        switch self {
        case .light: return "LIGHT"
        case .up: return "UP"
        case .down: return "DOWN"
        case .start: return "START"
        case .back: return "BACK"
        }
    }

    /// Where the button sits around the watch, in degrees.
    /// 0° = 3 o'clock, angles go clockwise (screen coordinates).
    var angle: Double {
        switch self {
        case .start: return -30    // 2 o'clock (top right)
        case .back: return 30      // 4 o'clock (bottom right)
        case .down: return 150     // 8 o'clock (bottom left)
        case .up: return 180       // 9 o'clock (middle left)
        case .light: return 210    // 10 o'clock (top left)
        }
    }

    var isLeft: Bool { self == .light || self == .up || self == .down }
}

/// A drawing of a round watch with its buttons labeled. The buttons to press are red.
struct WatchButtonsView: View {
    var highlighted: Set<WatchButton> = []
    var screenText: String = ""

    var body: some View {
        GeometryReader { geo in
            let size = min(geo.size.width, geo.size.height)
            let radius = size * 0.30
            let center = CGPoint(x: geo.size.width / 2, y: geo.size.height / 2)

            ZStack {
                ForEach(WatchButton.allCases, id: \.self) { button in
                    let a = button.angle * .pi / 180
                    let on = highlighted.contains(button)
                    // The button itself
                    Capsule()
                        .fill(on ? Color.red : Color(white: 0.4))
                        .frame(width: size * 0.10, height: size * 0.05)
                        .rotationEffect(.radians(a))
                        .position(x: center.x + cos(a) * (radius + size * 0.03),
                                  y: center.y + sin(a) * (radius + size * 0.03))
                    // Its name, outside the watch
                    Text(button.label)
                        .font(.system(size: size * 0.075, weight: on ? .heavy : .medium))
                        .foregroundStyle(on ? Color.red : Color.secondary)
                        .fixedSize()
                        .position(x: center.x + cos(a) * (radius + size * 0.10) + (button.isLeft ? -size * 0.11 : size * 0.13),
                                  y: center.y + sin(a) * (radius + size * 0.10))
                }
                // Watch body and screen
                Circle()
                    .fill(Color(white: 0.16))
                    .frame(width: radius * 2.12, height: radius * 2.12)
                    .position(center)
                Circle()
                    .fill(Color.black)
                    .overlay(Circle().stroke(Color(white: 0.35), lineWidth: 2))
                    .frame(width: radius * 1.8, height: radius * 1.8)
                    .position(center)
                Text(screenText)
                    .font(.system(size: size * 0.065, weight: .semibold))
                    .multilineTextAlignment(.center)
                    .foregroundStyle(.white)
                    .frame(width: radius * 1.5)
                    .minimumScaleFactor(0.5)
                    .position(center)
            }
        }
        .aspectRatio(1.6, contentMode: .fit)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Watch diagram. Press \(highlighted.map(\.label).sorted().joined(separator: " and ")).")
    }
}

/// One step of the "turn on Broadcast Heart Rate" guide.
struct GuideStep: Identifiable {
    let id = UUID()
    let text: String
    let buttons: Set<WatchButton>
    let screen: String
}

enum WatchGuide {
    /// Forerunner 165: Hold UP → Health & Wellness → Wrist Heart Rate → Broadcast Heart Rate → START.
    static let forerunner165: [GuideStep] = [
        GuideStep(text: "Hold UP (the middle button on the left) for about 2 seconds. The menu opens.",
                  buttons: [.up], screen: "Menu"),
        GuideStep(text: "Press DOWN (or UP) until you see Health & Wellness, then press START to open it.",
                  buttons: [.down, .start], screen: "Health &\nWellness"),
        GuideStep(text: "Press DOWN until you see Wrist Heart Rate, then press START.",
                  buttons: [.down, .start], screen: "Wrist\nHeart Rate"),
        GuideStep(text: "Press DOWN until you see Broadcast Heart Rate, then press START.",
                  buttons: [.down, .start], screen: "Broadcast\nHeart Rate"),
        GuideStep(text: "If the watch asks, press START again. It's now broadcasting your heart rate. Your watch should appear in the list below.",
                  buttons: [.start], screen: "♥ Broadcasting"),
        GuideStep(text: "When you finish riding, press STOP (the same top-right button) to stop broadcasting and save battery.",
                  buttons: [.start], screen: "Stop"),
    ]
}

/// The illustrated guide, shown on the heart-rate connect screen.
struct WatchGuideSection: View {
    let steps: [GuideStep]

    var body: some View {
        ForEach(Array(steps.enumerated()), id: \.element.id) { index, step in
            VStack(alignment: .leading, spacing: 8) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text("\(index + 1)")
                        .font(.headline)
                        .foregroundStyle(.black)
                        .frame(width: 26, height: 26)
                        .background(Circle().fill(Color.red))
                    Text(step.text)
                        .font(.subheadline)
                        .fixedSize(horizontal: false, vertical: true)
                }
                WatchButtonsView(highlighted: step.buttons, screenText: step.screen)
                    .frame(maxWidth: 320)
                    .frame(maxWidth: .infinity)
            }
            .padding(.vertical, 6)
        }
    }
}
