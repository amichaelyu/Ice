//
//  DropSection27.swift
//  Ice
//

import CoreGraphics

/// Reads the section an application was dropped into from a Command-drag on the bar on macOS 27.
///
/// Before macOS 27 dragging an item past one of Ice's dividers was how it was hidden, and users
/// still reach for it. On 27 the order is MenuBarAgent's own: Command-drags reorder items on the
/// bar and MenuBarAgent persists the order itself (measured on macOS 27.0.1, 2026-10-23), and Ice's
/// dividers are collapsed to nothing. So Ice leaves the order alone and reads the drop only to learn
/// the section: where the dragged item came to rest, against the runs of items the saved layout puts
/// in each section, says which section the user meant.
enum DropSection27 {
    /// The frames of the items drawn for each section, the dragged application's own left out.
    struct Runs: Equatable {
        var visible: [CGRect] = []
        var hidden: [CGRect] = []
        var alwaysHidden: [CGRect] = []
    }

    /// How far, in points, an item can come to rest from where it was picked up and still count
    /// as put back. Neighbours are at least an item's width apart, so a real move goes further.
    static let putBackTolerance: CGFloat = 4

    /// The section the dropped application now belongs to, or `nil` if it stays where it is.
    ///
    /// The runs are read left to right as always-hidden, hidden, visible — the order Ice's
    /// dividers kept before macOS 27 — and a drop is judged by the centre of the item:
    ///
    /// - within or left of the always-hidden run: always hidden;
    /// - within the hidden run, or between its left edge and the visible run: hidden;
    /// - right of the hidden run and not left of the visible run: visible.
    ///
    /// A run with nothing drawn gives way to its neighbour's edge: with no hidden items on the
    /// bar, left of the visible run is hidden. With no always-hidden items there is no edge to
    /// cross, so nothing becomes always hidden; that section is reached through the layout editor.
    /// For the same reason an always-hidden application that comes to rest left of every other
    /// item stays always hidden: its neighbours are concealed or folded behind the overflow
    /// button, and reading the drop as hidden undid the layout editor's move a moment later.
    ///
    /// - Parameters:
    ///   - dropped: The dragged item's frame once the bar settled, or `nil` if it was not found.
    ///   - runs: The frames of the other items drawn for each section.
    ///   - current: The dragged application's section in the saved layout.
    static func section(dropped: CGRect?, runs: Runs, current: MacOS27Section) -> MacOS27Section? {
        guard let dropped, !dropped.isNull, dropped.width > 0 else {
            return nil
        }
        let x = dropped.midX
        let alwaysHidden = span(runs.alwaysHidden)
        let hidden = span(runs.hidden)
        let visible = span(runs.visible)
        if current == .alwaysHidden, alwaysHidden == nil, let leftmost = hidden ?? visible, x < leftmost.minX {
            return nil
        }
        let result: MacOS27Section
        if let alwaysHidden, x <= alwaysHidden.maxX {
            result = .alwaysHidden
        } else if let hidden {
            if x <= hidden.maxX {
                result = .hidden
            } else if let visible, x < visible.minX {
                result = .hidden
            } else {
                result = .visible
            }
        } else if let visible {
            result = x < visible.minX ? .hidden : .visible
        } else if alwaysHidden != nil {
            // Only always-hidden items drawn, and the drop right of them.
            result = .hidden
        } else {
            return nil
        }
        return result == current ? nil : result
    }

    /// The section for a drop, guarded for how the drag went.
    ///
    /// An item put back where it was picked up says nothing. And when the hidden section was not
    /// revealed during the drag there was no run to drop into, so the drop only reorders: Ice's
    /// dividers are invisible on 27, and the leftmost visible place looks just like the place left
    /// of the hidden divider, so reading it as hiding made reordered items vanish.
    ///
    /// A section holds whole applications, so for one with several items a drop cannot hide just the
    /// item dragged. Read alone, moving one Stats item past a hidden one hid all of them (seen on
    /// macOS 27.2, 2027-01-02). So the items left where they were hold their application back: it is
    /// hidden only once every one of its items lies in a hidden run.
    ///
    /// - Parameters:
    ///   - picked: The dragged item's frame when the drag began, if it was read.
    ///   - siblings: The frames of the dragged application's other items.
    ///   - overflowButton: The bar's overflow button, if it has one. An item folded behind it says
    ///     nothing about where its user put it.
    ///   - hiddenRevealed: Whether the hidden section was drawn on the bar during the drag.
    static func section(
        dropped: CGRect?,
        picked: CGRect?,
        siblings: [CGRect] = [],
        overflowButton: CGRect? = nil,
        runs: Runs,
        current: MacOS27Section,
        hiddenRevealed: Bool
    ) -> MacOS27Section? {
        guard let dropped else {
            return nil
        }
        if let picked, abs(dropped.midX - picked.midX) < putBackTolerance {
            return nil
        }
        guard hiddenRevealed else {
            return nil
        }
        guard let result = section(dropped: dropped, runs: runs, current: current) else {
            return nil
        }
        // Becoming more visible hides nothing, so one item is enough to say it.
        guard result > current else {
            return result
        }
        let held = siblings.reduce(result) { held, sibling in
            min(held, sibling == overflowButton ? current : hiddenRun(holding: sibling, in: runs) ?? current)
        }
        return held > current ? held : nil
    }

    /// The hidden section whose run an item lies within or left of, or `nil` if it is right of both.
    private static func hiddenRun(holding frame: CGRect, in runs: Runs) -> MacOS27Section? {
        if let alwaysHidden = span(runs.alwaysHidden), frame.midX <= alwaysHidden.maxX {
            return .alwaysHidden
        }
        if let hidden = span(runs.hidden), frame.midX <= hidden.maxX {
            return .hidden
        }
        return nil
    }

    /// The frame to judge an item by: an item folded behind the overflow button reports a frame
    /// stacked against the button (see `OverflowDetection27`), and stands for the leftmost place
    /// on the bar, where the button is. Any other frame is its own.
    static func judgedFrame(_ frame: CGRect, overflowButton: CGRect?) -> CGRect {
        guard let overflowButton, OverflowDetection27.isInOverflow(itemFrame: frame, chevronFrame: overflowButton) else {
            return frame
        }
        return overflowButton
    }

    /// The frame in a list nearest the given point along the bar, for an application with several items.
    static func nearest(to point: CGPoint, in frames: [CGRect]) -> CGRect? {
        frames.min { abs($0.midX - point.x) < abs($1.midX - point.x) }
    }

    /// The horizontal span from the leftmost frame's left edge to the rightmost's right edge.
    private static func span(_ frames: [CGRect]) -> (minX: CGFloat, maxX: CGFloat)? {
        let frames = frames.filter { !$0.isNull && $0.width > 0 }
        guard let minX = frames.map(\.minX).min(), let maxX = frames.map(\.maxX).max() else {
            return nil
        }
        return (minX, maxX)
    }
}
