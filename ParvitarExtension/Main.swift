// SPDX-License-Identifier: MIT
// Copyright (c) 2025 Paul Robello

import CoreMediaIO
import Foundation
import os

/// Entry point for the Parvitar Camera Extension.
///
/// This runs as a separate process managed by the system extensions framework.
@main
struct ParvitarExtensionMain {
    static func main() {
        let provider = ExtensionProvider()
        CMIOExtensionProvider.startService(provider: provider.provider)
        // Keep the extension process alive for CMIO callbacks and stream servicing.
        CFRunLoopRun()
    }
}
