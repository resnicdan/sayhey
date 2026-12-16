import Foundation
import os

/// Name and identifier from the app bundle, so a rename only touches build.sh.
enum AppInfo {
    static let name: String = {
        let info = Bundle.main.infoDictionary ?? [:]
        return info["CFBundleDisplayName"] as? String
            ?? info["CFBundleName"] as? String
            ?? ProcessInfo.processInfo.processName
    }()

    static let bundleID = Bundle.main.bundleIdentifier ?? ProcessInfo.processInfo.processName
}

let log = Logger(subsystem: AppInfo.bundleID, category: "listener")
