//
//  FrameSanity27.swift
//  Ice
//

import CoreGraphics

/// Turns away frames no menu bar item or menu can have.
///
/// On macOS 27 frames come through Accessibility, from whatever each application chooses to
/// answer. One that is not a number, or is far outside any arrangement of displays, crashes the
/// first conversion to an integer and spoils every comparison before it, so it is read as no
/// frame at all.
enum FrameSanity27 {
    /// Further out, in points, than any display can be.
    private static let limit: CGFloat = 1_000_000

    /// The frame, or `nil` if it is not one that could be on a display.
    static func checked(_ frame: CGRect) -> CGRect? {
        let values = [frame.origin.x, frame.origin.y, frame.size.width, frame.size.height]
        // A comparison with a value that is not a number is false, so those fail here too.
        guard values.allSatisfy({ abs($0) <= limit }), frame.size.width >= 0, frame.size.height >= 0 else {
            return nil
        }
        return frame
    }
}
