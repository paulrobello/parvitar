// SPDX-License-Identifier: MIT
// Copyright (c) 2025 Paul Robello

import Foundation

/// Output profiles for the virtual camera source stream.
enum VirtualCameraOutputProfile: String, CaseIterable, Identifiable {
    case hd720p30
    case fullHD1080p30
    case hd720p60

    var id: Self {
        self
    }

    var width: Int32 {
        switch self {
        case .hd720p30, .hd720p60:
            1280
        case .fullHD1080p30:
            1920
        }
    }

    var height: Int32 {
        switch self {
        case .hd720p30, .hd720p60:
            720
        case .fullHD1080p30:
            1080
        }
    }

    var framesPerSecond: Int32 {
        switch self {
        case .hd720p30, .fullHD1080p30:
            30
        case .hd720p60:
            60
        }
    }

    var displayName: String {
        switch self {
        case .hd720p30:
            "1280x720 @ 30 FPS"
        case .fullHD1080p30:
            "1920x1080 @ 30 FPS"
        case .hd720p60:
            "1280x720 @ 60 FPS"
        }
    }
}

/// Shared settings for virtual camera output format, stored in app-group defaults.
enum VirtualCameraOutputSettings {
    private enum Keys {
        static let outputProfile = "parvitar.virtualCameraOutputProfile"
    }

    static func loadProfile() -> VirtualCameraOutputProfile {
        guard
            let defaults = sharedDefaults,
            let rawValue = defaults.string(forKey: Keys.outputProfile),
            let profile = VirtualCameraOutputProfile(rawValue: rawValue)
        else {
            return .hd720p30
        }
        return profile
    }

    static func saveProfile(_ profile: VirtualCameraOutputProfile) {
        sharedDefaults?.set(profile.rawValue, forKey: Keys.outputProfile)
    }

    private static var sharedDefaults: UserDefaults? {
        UserDefaults(suiteName: ParvitarConstants.appGroupID) ?? UserDefaults.standard
    }
}
