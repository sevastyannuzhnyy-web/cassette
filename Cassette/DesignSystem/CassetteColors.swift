// Cassette — Music client for Subsonic/OpenSubsonic servers
// Copyright (C) 2026 Mathieu Dubart
// Licensed under the Mozilla Public License 2.0.
// See LICENSE file in the project root for full license information.

import SwiftUI

// MARK: - Cassette Design Tokens v1.8.1
// Moozig: one vermilion accent on actions only; everything else neutral system grays.
// All colors are adaptive (light/dark) via Asset Catalog Color Sets.
// Asset Catalog entries must be created alongside this file (see spec below).

public enum CassetteColors {
    
    // MARK: — Accent
    /// Primary brand color. CTA, active icons, progress bars, play button.
    /// Light: #D63A0C — Dark: #FF6B57 (lighter for contrast on dark bg)
    public static let accent = Color("CassetteAccent")
    
    /// Tinted background for badges, pills, active states.
    /// Light: #FCEBE5 — Dark: #3A1A13
    public static let accentBackground = Color("CassetteAccentBackground")
    
    /// Text/icon color on top of accentBackground.
    /// Light: #B92F08 — Dark: #FF8A78
    public static let accentForeground = Color("CassetteAccentForeground")
    
    // MARK: — Backgrounds
    /// App-level background (systemBackground).
    /// Light: #FFFFFF — Dark: #000000
    public static let backgroundPrimary = Color("CassetteBackgroundPrimary")
    
    /// Cards, list rows, bottom sheets, grouped table backgrounds.
    /// Light: #F2F2F7 — Dark: #1C1C1E
    public static let backgroundSecondary = Color("CassetteBackgroundSecondary")
    
    /// Elevated content: modals, popovers, context menus.
    /// Light: #FFFFFF — Dark: #2C2C2E
    public static let backgroundTertiary = Color("CassetteBackgroundTertiary")
    
    // MARK: — Text
    /// Primary content: titles, song names, main body text.
    /// Light: #000000 — Dark: #FFFFFF
    public static let textPrimary = Color("CassetteTextPrimary")
    
    /// Supporting content: artist names, subtitles, descriptions.
    /// Light: #6E6E73 — Dark: #98989F
    public static let textSecondary = Color("CassetteTextSecondary")
    
    /// De-emphasized content: durations, placeholders, hints, timestamps.
    /// Light: #AEAEB2 — Dark: #636366
    public static let textTertiary = Color("CassetteTextTertiary")
    
    // MARK: — Structure
    /// List separators, dividers.
    /// Light: #3C3C43 @ 14% — Dark: #545458 @ 45%
    public static let separator = Color("CassetteSeparator")
    
    /// Card borders, input outlines.
    /// Light: #3C3C43 @ 18% — Dark: #545458 @ 55%
    public static let border = Color("CassetteBorder")
    
    // MARK: — Violet Ramp (raw stops, light-mode only — use for gradients, artwork tints, etc.)
    public enum Violet {
        public static let v50  = Color(hex: "#F0ECFF")
        public static let v100 = Color(hex: "#DDD5FE")
        public static let v200 = Color(hex: "#C0B0FC")
        public static let v300 = Color(hex: "#9F86FA")
        public static let v400 = Color(hex: "#8060F7")
        public static let v500 = Color(hex: "#6C47F5") // base accent
        public static let v600 = Color(hex: "#5530D4")
        public static let v700 = Color(hex: "#3F1FAF")
        public static let v800 = Color(hex: "#2D1480")
        public static let v900 = Color(hex: "#1B0A52")
    }
}

// MARK: - Color(hex:) helper
extension Color {
    init(hex: String) {
        let hex = hex.trimmingCharacters(in: CharacterSet.alphanumerics.inverted)
        var int: UInt64 = 0
        Scanner(string: hex).scanHexInt64(&int)
        let r = Double((int >> 16) & 0xFF) / 255
        let g = Double((int >> 8)  & 0xFF) / 255
        let b = Double(int         & 0xFF) / 255
        self.init(red: r, green: g, blue: b)
    }
}

/*
 ┌─────────────────────────────────────────────────────────────────────────┐
 │  ASSET CATALOG SPEC — Colors.xcassets                                   │
 │  Create one Color Set per token. Set "Appearances" to "Any, Dark".      │
 ├──────────────────────────────────┬──────────────────┬───────────────────┤
 │  Color Set Name                  │  Light (Any)     │  Dark             │
 ├──────────────────────────────────┼──────────────────┼───────────────────┤
 │  CassetteAccent                  │  #D63A0C         │  #FF6B57          │
 │  CassetteAccentBackground        │  #FCEBE5         │  #3A1A13          │
 │  CassetteAccentForeground        │  #B92F08         │  #FF8A78          │
 │  CassetteBackgroundPrimary       │  #FFFFFF         │  #000000          │
 │  CassetteBackgroundSecondary     │  #F2F2F7         │  #1C1C1E          │
 │  CassetteBackgroundTertiary      │  #FFFFFF         │  #2C2C2E          │
 │  CassetteTextPrimary             │  #000000         │  #FFFFFF          │
 │  CassetteTextSecondary           │  #6E6E73         │  #98989F          │
 │  CassetteTextTertiary            │  #AEAEB2         │  #636366          │
 │  CassetteSeparator               │  #3C3C43 @ 14%   │  #545458 @ 45%    │
 │  CassetteBorder                  │  #3C3C43 @ 18%   │  #545458 @ 55%    │
 └──────────────────────────────────┴──────────────────┴───────────────────┘
 
 NOTE — CassetteAccent (Asset Catalog) must also be set as the app's
 global tint / accentColor in the root App or WindowGroup, and declared
 in Assets.xcassets as the "AccentColor" entry so system components
 (toggles, sliders, links) inherit the brand color automatically:
 
 WindowGroup { ... }
 .tint(CassetteColors.accent)
 
 Replace all references to the old orange token (previously #FF7F3F) with
 the new tokens. Search codebase for:
 — Color("CassetteOrange") or similar legacy names
 — Color(hex: "#FF7F3F") or hardcoded orange literals
 — Any gradient stops referencing the old orange
 */
