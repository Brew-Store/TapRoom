// TapTheme.swift
//
// Taproom v1.0.0 — warm amber/copper brewery palette. Clearly
// distinct from BrewStore's orange-red (#FF3B30 → #FF6A00) but
// in the same family. Dark-mode friendly: system backgrounds,
// amber accents.

import SwiftUI

enum TapTheme {
    static let amber = Color(red: 1.0, green: 0.584, blue: 0.0)       // #FF9500
    static let copper = Color(red: 0.722, green: 0.451, blue: 0.20)   // #B87333
    static let deepCopper = Color(red: 0.549, green: 0.29, blue: 0.122) // #8C4A1F
    static let gradient = LinearGradient(
        colors: [amber, deepCopper],
        startPoint: .topLeading, endPoint: .bottomTrailing)

    /// Parse "#RRGGBB" (a project's tint colour) into a Color.
    static func color(hex: String) -> Color? {
        var text = hex.trimmingCharacters(in: .whitespaces)
        if text.hasPrefix("#") { text.removeFirst() }
        guard text.count == 6, let value = UInt32(text, radix: 16) else {
            return nil
        }
        return Color(
            red: Double((value >> 16) & 0xFF) / 255,
            green: Double((value >> 8) & 0xFF) / 255,
            blue: Double(value & 0xFF) / 255)
    }
}
