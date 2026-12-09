import SwiftUI
import UIKit

extension Color {
    init(hex: UInt32, alpha: Double = 1) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255, opacity: alpha)
    }

    /// Light/dark adaptive colour.
    init(light: UInt32, dark: UInt32) {
        self.init(UIColor { trait in
            let v = trait.userInterfaceStyle == .dark ? dark : light
            return UIColor(red: CGFloat((v >> 16) & 0xFF) / 255, green: CGFloat((v >> 8) & 0xFF) / 255,
                           blue: CGFloat(v & 0xFF) / 255, alpha: 1)
        })
    }
}

/// PandaTogether palette (same tokens as the web app).
enum Theme {
    static let milk = Color(light: 0xFFFBFC, dark: 0x17121C)
    static let surface = Color(light: 0xFFFFFF, dark: 0x221B29)
    static let ink = Color(light: 0x2A2233, dark: 0xF3EDF6)
    static let ink2 = Color(light: 0x6B5F72, dark: 0xBFB3C7)
    static let mist = Color(light: 0xEFE6EF, dark: 0x342A3C)
    static let screen = Color(hex: 0x17121C)
    static let ok = Color(hex: 0x2FA36B)
    static let warn = Color(hex: 0xC98410)

    static let peony = Color(light: 0xD9578E, dark: 0xF08AB4)
    static let peonyWash = Color(light: 0xFDEAF2, dark: 0x3A2231)
    static let sky = Color(light: 0x3F83D4, dark: 0x7FB2F0)
    static let skyWash = Color(light: 0xE8F1FD, dark: 0x1E2A3E)

    static func accent(_ color: String) -> Color { color == "blue" ? sky : peony }
    static func wash(_ color: String) -> Color { color == "blue" ? skyWash : peonyWash }
    /// Colours drawn on the Panda's LCD (fixed, like the hardware).
    static func cheek(_ color: String) -> Color { color == "blue" ? Color(hex: 0x8FC2FF) : Color(hex: 0xF4A6C3) }
    static func heart(_ color: String) -> Color { color == "blue" ? Color(hex: 0x3F83D4) : Color(hex: 0xF25A8C) }
}

extension View {
    func card(padding: CGFloat = 16) -> some View {
        self.padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.surface, in: RoundedRectangle(cornerRadius: 22, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).stroke(Theme.mist, lineWidth: 1))
    }
}
