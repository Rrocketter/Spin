// PACKAGE: app-shell. Spin's own date and time on the lock screen overlay (spec §9.7),
// drawn over the scene where macOS draws its clock. The geometry, the strings and the
// timer delay are pure, so tests reach them. Main thread only.
import AppKit

/// Where the date and time sit, in the overlay's coordinates (origin bottom left, points).
struct LockScreenClockLayout: Equatable {
    var centerX: CGFloat
    var dateFontSize: CGFloat
    var timeFontSize: CGFloat
    /// Baselines measured up from the bottom of the overlay.
    var dateBaselineY: CGFloat
    var timeBaselineY: CGFloat

    /// The date is 22 pt SF Pro semibold with its baseline 9 % of the height below the top.
    /// The time is 10.5 % of the height, with its baseline one cap height plus a small gap
    /// below the date.
    static let dateFontSize: CGFloat = 22
    static let dateBaselineFraction: CGFloat = 0.09
    static let timeFontFraction: CGFloat = 0.105
    static let gapFraction: CGFloat = 0.016
    static let capHeightRatio: CGFloat = 0.72

    static func make(in size: CGSize) -> LockScreenClockLayout {
        let timeFont = size.height * timeFontFraction
        let dateFromTop = size.height * dateBaselineFraction
        let timeFromTop = dateFromTop + size.height * gapFraction + timeFont * capHeightRatio
        return LockScreenClockLayout(
            centerX: size.width / 2, dateFontSize: dateFontSize, timeFontSize: timeFont,
            dateBaselineY: size.height - dateFromTop, timeBaselineY: size.height - timeFromTop)
    }
}

enum LockScreenClock {
    /// A little past the boundary, so the formatter sees the new minute.
    static let boundarySlack: TimeInterval = 0.05

    /// Date line, such as "Thursday, December 10".
    static func dateText(
        for date: Date, locale: Locale = .autoupdatingCurrent, timeZone: TimeZone = .autoupdatingCurrent
    ) -> String {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.timeZone = timeZone
        formatter.setLocalizedDateFormatFromTemplate("EEEEMMMMd")
        return formatter.string(from: date)
    }

    /// Time line. The `j` template picks 12 or 24 hour style from the locale. The AM/PM
    /// mark is dropped, as on the macOS lock screen.
    static func timeText(
        for date: Date, locale: Locale = .autoupdatingCurrent, timeZone: TimeZone = .autoupdatingCurrent
    ) -> String {
        let formatter = DateFormatter()
        formatter.locale = locale
        formatter.timeZone = timeZone
        formatter.setLocalizedDateFormatFromTemplate("jmm")
        var text = formatter.string(from: date)
        for mark in [formatter.amSymbol, formatter.pmSymbol] {
            if let mark, !mark.isEmpty { text = text.replacingOccurrences(of: mark, with: "") }
        }
        return text.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "\u{202F}\u{00A0}")))
    }

    /// Seconds from `date` to just after the next minute boundary.
    static func delayToNextMinute(from date: Date) -> TimeInterval {
        let into = date.timeIntervalSince1970.truncatingRemainder(dividingBy: 60)
        let wait = 60 - (into < 0 ? into + 60 : into)
        return wait + boundarySlack
    }
}

/// Draws the date and time. It never takes the mouse and holds one timer that fires at
/// each minute boundary.
final class LockScreenClockView: NSView {
    private var timer: Timer?

    override var isFlipped: Bool { false }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    deinit { timer?.invalidate() }

    /// Draws now and keeps redrawing at every minute boundary.
    func start() {
        needsDisplay = true
        scheduleNext()
    }

    func stop() {
        timer?.invalidate()
        timer = nil
    }

    private func scheduleNext() {
        timer?.invalidate()
        let delay = LockScreenClock.delayToNextMinute(from: Date())
        let next = Timer(timeInterval: delay, repeats: false) { [weak self] _ in
            self?.needsDisplay = true
            self?.scheduleNext()
        }
        RunLoop.main.add(next, forMode: .common)
        timer = next
    }

    override func draw(_ dirtyRect: NSRect) {
        let layout = LockScreenClockLayout.make(in: bounds.size)
        let now = Date()
        let dateFont = NSFont.systemFont(ofSize: layout.dateFontSize, weight: .semibold)
        var timeFont = NSFont.systemFont(ofSize: layout.timeFontSize, weight: .bold)
        if let rounded = timeFont.fontDescriptor.withDesign(.rounded), let font = NSFont(descriptor: rounded, size: layout.timeFontSize) {
            timeFont = font
        }
        func draw(_ text: String, font: NSFont, alpha: CGFloat, baselineY: CGFloat, shadowRadius: CGFloat) {
            let shadow = NSShadow()
            shadow.shadowColor = NSColor.black.withAlphaComponent(0.28)
            shadow.shadowBlurRadius = shadowRadius
            shadow.shadowOffset = NSSize(width: 0, height: -2)
            let string = NSAttributedString(string: text, attributes: [
                .font: font, .foregroundColor: NSColor.white.withAlphaComponent(alpha), .shadow: shadow,
            ])
            let size = string.size()
            string.draw(at: NSPoint(x: layout.centerX - size.width / 2, y: baselineY + font.descender))
        }
        draw(LockScreenClock.dateText(for: now), font: dateFont, alpha: 0.88, baselineY: layout.dateBaselineY, shadowRadius: 8)
        draw(LockScreenClock.timeText(for: now), font: timeFont, alpha: 0.9, baselineY: layout.timeBaselineY, shadowRadius: 16)
    }
}
