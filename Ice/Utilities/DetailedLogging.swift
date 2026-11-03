//
//  DetailedLogging.swift
//  Ice
//

import Foundation
import OSLog

/// The Advanced setting that turns on detailed logs of menu bar drags and concealment changes.
///
/// With it off, the logs are as they always were. With it on, every Command-drag on the bar logs
/// what Ice read and decided, every concealment change logs what asked for it, and slow reads of
/// MenuBarAgent are logged. All of it is logged at the default level, so the system keeps it and
/// `log show` finds it later without a live `log stream`.
///
/// Read straight from the defaults, so code outside the main actor can ask too.
enum DetailedLogging {
    static var isEnabled: Bool {
        Defaults.bool(forKey: .detailedLogging)
    }

    /// The level for a message that normal logging keeps at debug: raised to the default level,
    /// which is kept on disk, while detailed logging is on.
    static var level: OSLogType {
        isEnabled ? .default : .debug
    }
}
