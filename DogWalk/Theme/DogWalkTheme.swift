import DogWalkCore
import SwiftUI

struct DogWalkThemePalette {
    let preset: AppThemePreset
    let canvas: Color
    let card: Color
    let innerChip: Color
    let cardBorder: Color
    let shadowColor: Color
    let accent: Color
    let secondaryAccent: Color
    let primaryText: Color
    let secondaryText: Color
    let cardRadius: CGFloat
    let isDarkCanvas: Bool

    static func resolve(spec: AgentUILayoutSpec, systemScheme: ColorScheme) -> DogWalkThemePalette {
        let radius = CGFloat(spec.cornerStyle.radius)
        let customAccent = spec.customAccentHex.flatMap { Color(hex: $0) }

        switch spec.theme {
        case .sunlitMeadow:
            if systemScheme == .dark {
                return DogWalkThemePalette(
                    preset: .sunlitMeadow,
                    canvas: Color(hex: "#151916")!,
                    card: Color(hex: "#1F2621")!,
                    innerChip: Color(hex: "#28322B")!,
                    cardBorder: Color(hex: "#324036")!,
                    shadowColor: .black.opacity(0.32),
                    accent: customAccent ?? Color(hex: "#3CC484")!,
                    secondaryAccent: Color(hex: "#F2915C")!,
                    primaryText: Color(hex: "#F5F3EE")!,
                    secondaryText: Color(hex: "#A8B2AA")!,
                    cardRadius: radius,
                    isDarkCanvas: true
                )
            }
            return DogWalkThemePalette(
                preset: .sunlitMeadow,
                canvas: Color(hex: "#FAF6EE")!,
                card: Color(hex: "#FFFDF9")!,
                innerChip: Color(hex: "#F3ECE0")!,
                cardBorder: Color(hex: "#EAE0CE")!,
                shadowColor: Color(hex: "#7A5D3A")!.opacity(0.08),
                accent: customAccent ?? Color(hex: "#27855B")!,
                secondaryAccent: Color(hex: "#E87A48")!,
                primaryText: Color(hex: "#26211B")!,
                secondaryText: Color(hex: "#756B5E")!,
                cardRadius: radius,
                isDarkCanvas: false
            )

        case .oatLatte:
            if systemScheme == .dark {
                return DogWalkThemePalette(
                    preset: .oatLatte,
                    canvas: Color(hex: "#191513")!,
                    card: Color(hex: "#251F1C")!,
                    innerChip: Color(hex: "#322A25")!,
                    cardBorder: Color(hex: "#423630")!,
                    shadowColor: .black.opacity(0.35),
                    accent: customAccent ?? Color(hex: "#CFA687")!,
                    secondaryAccent: Color(hex: "#EC94A7")!,
                    primaryText: Color(hex: "#FAF4EE")!,
                    secondaryText: Color(hex: "#B8AAA0")!,
                    cardRadius: radius,
                    isDarkCanvas: true
                )
            }
            return DogWalkThemePalette(
                preset: .oatLatte,
                canvas: Color(hex: "#F8F2EC")!,
                card: Color(hex: "#FFFDFA")!,
                innerChip: Color(hex: "#F1E7DC")!,
                cardBorder: Color(hex: "#E7DACA")!,
                shadowColor: Color(hex: "#785840")!.opacity(0.09),
                accent: customAccent ?? Color(hex: "#8F6B50")!,
                secondaryAccent: Color(hex: "#DF7C91")!,
                primaryText: Color(hex: "#2C221B")!,
                secondaryText: Color(hex: "#7D6B5E")!,
                cardRadius: radius,
                isDarkCanvas: false
            )

        case .ultraNight:
            return DogWalkThemePalette(
                preset: .ultraNight,
                canvas: Color(hex: "#101319")!,
                card: Color(hex: "#1A1F28")!,
                innerChip: Color(hex: "#242B37")!,
                cardBorder: Color(hex: "#2F3747")!,
                shadowColor: .black.opacity(0.42),
                accent: customAccent ?? Color(hex: "#FF6B2B")!,
                secondaryAccent: Color(hex: "#34C77B")!,
                primaryText: Color(hex: "#F5F7FA")!,
                secondaryText: Color(hex: "#9BA5B5")!,
                cardRadius: radius,
                isDarkCanvas: true
            )

        case .sunsetCoast:
            if systemScheme == .dark {
                return DogWalkThemePalette(
                    preset: .sunsetCoast,
                    canvas: Color(hex: "#191423")!,
                    card: Color(hex: "#251E34")!,
                    innerChip: Color(hex: "#322845")!,
                    cardBorder: Color(hex: "#43365B")!,
                    shadowColor: .black.opacity(0.38),
                    accent: customAccent ?? Color(hex: "#FF7058")!,
                    secondaryAccent: Color(hex: "#F8B34C")!,
                    primaryText: Color(hex: "#FBF5F2")!,
                    secondaryText: Color(hex: "#B7AAC8")!,
                    cardRadius: radius,
                    isDarkCanvas: true
                )
            }
            return DogWalkThemePalette(
                preset: .sunsetCoast,
                canvas: Color(hex: "#FCF3EE")!,
                card: Color(hex: "#FFFBF9")!,
                innerChip: Color(hex: "#F7E6DE")!,
                cardBorder: Color(hex: "#EED6CA")!,
                shadowColor: Color(hex: "#8F4D3E")!.opacity(0.08),
                accent: customAccent ?? Color(hex: "#E85B48")!,
                secondaryAccent: Color(hex: "#F2A23C")!,
                primaryText: Color(hex: "#2C1E1C")!,
                secondaryText: Color(hex: "#7E6460")!,
                cardRadius: radius,
                isDarkCanvas: false
            )
        }
    }

    static func defaultGreeting(dogName: String, now: Date = .now) -> (headline: String, subtitle: String) {
        let hour = ChineseFormat.calendar.component(.hour, from: now)
        switch hour {
        case 5..<11:
            return ("早上好", "带 \(dogName) 出门闻闻清晨的草香吧")
        case 11..<14:
            return ("午安", "正午路面升温快，优先走树荫或在家歇一会")
        case 14..<18:
            return ("下午好", "阳光刚好，准备带 \(dogName) 出去转一圈吗")
        case 18..<22:
            return ("傍晚好", "晚风舒服，正是遛狗和社交的好时候")
        default:
            return ("夜深了", "别忘了睡前带 \(dogName) 完成最后一次排泄")
        }
    }
}

extension Color {
    init?(hex: String) {
        let cleaned = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        guard cleaned.count == 6, let value = UInt64(cleaned, radix: 16) else { return nil }
        let r = Double((value >> 16) & 0xFF) / 255.0
        let g = Double((value >> 8) & 0xFF) / 255.0
        let b = Double(value & 0xFF) / 255.0
        self.init(red: r, green: g, blue: b)
    }
}

struct WarmCardModifier: ViewModifier {
    let palette: DogWalkThemePalette
    var padding: CGFloat = 16

    func body(content: Content) -> some View {
        content
            .padding(padding)
            .background(palette.card, in: RoundedRectangle(cornerRadius: palette.cardRadius, style: .continuous))
            .overlay(
                RoundedRectangle(cornerRadius: palette.cardRadius, style: .continuous)
                    .stroke(palette.cardBorder, lineWidth: 1)
            )
            .shadow(color: palette.shadowColor, radius: 14, x: 0, y: 6)
    }
}

extension View {
    func warmCard(_ palette: DogWalkThemePalette, padding: CGFloat = 16) -> some View {
        modifier(WarmCardModifier(palette: palette, padding: padding))
    }
}

struct WarmRingGauge: View {
    let progress: Double
    let primaryValue: String
    let unitLabel: String
    let accent: Color
    let secondaryAccent: Color
    let trackColor: Color
    var size: CGFloat = 94

    var body: some View {
        ZStack {
            Circle()
                .stroke(trackColor, lineWidth: 10)
            Circle()
                .trim(from: 0, to: min(1.0, max(0.03, progress)))
                .stroke(
                    AngularGradient(
                        gradient: Gradient(colors: [accent, secondaryAccent, accent]),
                        center: .center
                    ),
                    style: StrokeStyle(lineWidth: 10, lineCap: .round)
                )
                .rotationEffect(.degrees(-90))
                .animation(.spring(response: 0.6, dampingFraction: 0.8), value: progress)

            VStack(spacing: 1) {
                Text(primaryValue)
                    .font(.system(size: 24, weight: .bold, design: .rounded))
                    .monospacedDigit()
                Text(unitLabel)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: size, height: size)
    }
}
