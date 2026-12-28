import AppKit
import MacCoolCore
import SwiftUI

/// The menu bar text, with each fan's speed as a small upright bar and a dot when there is a new version.
@MainActor
enum MenuBarTitle {
    private static let font = NSFont.monospacedDigitSystemFont(ofSize: NSFont.menuBarFont(ofSize: 0).pointSize, weight: .regular)
    private static let gaugeSize = NSSize(width: 5, height: 14)
    private static let dotSize = NSSize(width: 6, height: 6)

    static func make(_ segments: [MenuBarSegment], hasUpdate: Bool) -> NSAttributedString {
        let title = NSMutableAttributedString()
        for segment in segments {
            title.append(NSAttributedString(string: (title.length > 0 ? "  " : "") + segment.text))
            if let share = segment.gauge {
                title.append(NSAttributedString(string: " "))
                title.append(NSAttributedString(attachment: gauge(share)))
            }
        }
        if hasUpdate {
            title.append(NSAttributedString(string: " "))
            title.append(NSAttributedString(attachment: dot))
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
        return attachment(image)
    }

    private static var dot: NSTextAttachment {
        attachment(NSImage(size: dotSize, flipped: false) { bounds in
            NSColor(Color.update).setFill()
            NSBezierPath(ovalIn: bounds).fill()
            return true
        })
    }

    /// Centred on the height of the capitals.
    private static func attachment(_ image: NSImage) -> NSTextAttachment {
        let attachment = NSTextAttachment()
        attachment.image = image
        attachment.bounds = NSRect(origin: NSPoint(x: 0, y: (font.capHeight - image.size.height) / 2), size: image.size)
        return attachment
    }
}
