import AppKit
import MacCoolCore
import SwiftUI

/// The menu bar text, with each fan's speed as a small upright bar.
@MainActor
enum MenuBarTitle {
    private static let font = NSFont.monospacedDigitSystemFont(ofSize: NSFont.menuBarFont(ofSize: 0).pointSize, weight: .regular)
    private static let gaugeSize = NSSize(width: 5, height: 14)

    static func make(_ segments: [MenuBarSegment]) -> NSAttributedString {
        let title = NSMutableAttributedString()
        for segment in segments {
            title.append(NSAttributedString(string: (title.length > 0 ? "  " : "") + segment.text))
            if let share = segment.gauge {
                title.append(NSAttributedString(string: " "))
                title.append(NSAttributedString(attachment: gauge(share)))
            }
        }
        title.addAttributes([.font: font, .foregroundColor: NSColor.labelColor], range: NSRange(location: 0, length: title.length))
        return title
    }

    private static func gauge(_ share: Double) -> NSTextAttachment {
        let level = LoadLevel(share)
        // Drawn when shown, so the colours match the menu bar's current light or dark appearance.
        let image = NSImage(size: gaugeSize, flipped: false) { bounds in
            NSBezierPath(roundedRect: bounds, xRadius: 1.5, yRadius: 1.5).addClip()
            NSColor.labelColor.withAlphaComponent(0.25).setFill()
            bounds.fill()
            (level == .normal ? NSColor.labelColor : NSColor(Color.meter(level))).setFill()
            NSRect(x: 0, y: 0, width: bounds.width, height: bounds.height * min(max(share, 0), 1)).fill()
            return true
        }
        let attachment = NSTextAttachment()
        attachment.image = image
        attachment.bounds = NSRect(x: 0, y: (font.capHeight - gaugeSize.height) / 2, width: gaugeSize.width, height: gaugeSize.height)
        return attachment
    }
}
