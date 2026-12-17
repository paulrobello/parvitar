// SPDX-License-Identifier: MIT
// Copyright (c) 2025 Paul Robello

import Darwin
import Foundation

/// Identifies the main app's process from inside the camera extension's sandbox.
///
/// The extension's sandbox allows looking up another process's executable path but denies reading
/// under `/Applications`, so neither the app bundle's Info.plist nor its on-disk code signature is
/// available there. The executable path is the evidence that remains.
enum AppProcessIdentity {
    private static let appExecutableSuffix = "/Parvitar.app/Contents/MacOS/Parvitar"
    private static let applicationsPrefix = "/Applications/"

    /// Absolute path of a process's main executable, or nil when the sandbox or the system refuses it.
    static func executablePath(ofPID pid: pid_t) -> String? {
        guard pid > 0 else {
            return nil
        }

        var buffer = [CChar](repeating: 0, count: 4096)
        let pathLength = proc_pidpath(pid, &buffer, UInt32(buffer.count))
        guard pathLength > 0 else {
            return nil
        }

        let path = String(cString: buffer)
        return path.isEmpty ? nil : path
    }

    /// Whether only the app installed in `/Applications` may feed the camera. False in debug builds.
    static let requiresApplicationsFolder: Bool = {
        #if DEBUG
            false
        #else
            true
        #endif
    }()

    /// Whether an executable path is the Parvitar app. Debug builds also accept a `Parvitar.app`
    /// run from Xcode or the build folder.
    static func isAppExecutable(_ path: String) -> Bool {
        isAppExecutable(path, requireApplicationsFolder: requiresApplicationsFolder)
    }

    static func isAppExecutable(_ path: String, requireApplicationsFolder: Bool) -> Bool {
        guard path.hasSuffix(appExecutableSuffix) else {
            return false
        }
        return !requireApplicationsFolder || path.hasPrefix(applicationsPrefix)
    }
}
