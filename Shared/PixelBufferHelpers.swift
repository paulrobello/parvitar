// SPDX-License-Identifier: MIT
// Copyright (c) 2025 Paul Robello

import CoreMedia
import CoreVideo
import Foundation

/// Utilities for creating and manipulating CVPixelBuffers.
enum PixelBufferHelpers {
    private struct ColorBar {
        let red: UInt8
        let green: UInt8
        let blue: UInt8
    }

    /// Creates a pixel buffer pool for efficient frame allocation.
    static func createPool(
        width: Int32 = ParvitarConstants.defaultWidth,
        height: Int32 = ParvitarConstants.defaultHeight
    ) -> CVPixelBufferPool? {
        let poolAttributes: [String: Any] = [
            kCVPixelBufferPoolMinimumBufferCountKey as String: 4
        ]

        let pixelBufferAttributes: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: ParvitarConstants.pixelFormat,
            kCVPixelBufferWidthKey as String: width,
            kCVPixelBufferHeightKey as String: height,
            kCVPixelBufferIOSurfacePropertiesKey as String: [:] as [String: Any],
            kCVPixelBufferMetalCompatibilityKey as String: true
        ]

        var pool: CVPixelBufferPool?
        let status = CVPixelBufferPoolCreate(
            kCFAllocatorDefault,
            poolAttributes as CFDictionary,
            pixelBufferAttributes as CFDictionary,
            &pool
        )

        guard status == kCVReturnSuccess else { return nil }
        return pool
    }

    /// Creates a single pixel buffer backed by an IOSurface.
    static func createPixelBuffer(
        width: Int32 = ParvitarConstants.defaultWidth,
        height: Int32 = ParvitarConstants.defaultHeight
    ) -> CVPixelBuffer? {
        let attributes: [String: Any] = [
            kCVPixelBufferPixelFormatTypeKey as String: ParvitarConstants.pixelFormat,
            kCVPixelBufferWidthKey as String: width,
            kCVPixelBufferHeightKey as String: height,
            kCVPixelBufferIOSurfacePropertiesKey as String: [:] as [String: Any],
            kCVPixelBufferMetalCompatibilityKey as String: true
        ]

        var pixelBuffer: CVPixelBuffer?
        let status = CVPixelBufferCreate(
            kCFAllocatorDefault,
            Int(width),
            Int(height),
            ParvitarConstants.pixelFormat,
            attributes as CFDictionary,
            &pixelBuffer
        )

        guard status == kCVReturnSuccess else { return nil }
        return pixelBuffer
    }

    /// Creates a pixel buffer from a pool.
    static func createPixelBuffer(from pool: CVPixelBufferPool) -> CVPixelBuffer? {
        var pixelBuffer: CVPixelBuffer?
        let status = CVPixelBufferPoolCreatePixelBuffer(kCFAllocatorDefault, pool, &pixelBuffer)
        guard status == kCVReturnSuccess else { return nil }
        return pixelBuffer
    }

    /// Creates a CMSampleBuffer wrapping a pixel buffer with the given timing.
    static func createSampleBuffer(
        from pixelBuffer: CVPixelBuffer,
        timestamp: CMTime,
        durationTimescale: Int32 = ParvitarConstants.defaultFPS
    ) -> CMSampleBuffer? {
        var formatDescription: CMFormatDescription?
        CMVideoFormatDescriptionCreateForImageBuffer(
            allocator: kCFAllocatorDefault,
            imageBuffer: pixelBuffer,
            formatDescriptionOut: &formatDescription
        )

        guard let format = formatDescription else { return nil }

        var timingInfo = CMSampleTimingInfo(
            duration: CMTime(value: 1, timescale: durationTimescale),
            presentationTimeStamp: timestamp,
            decodeTimeStamp: .invalid
        )

        var sampleBuffer: CMSampleBuffer?
        let status = CMSampleBufferCreateReadyWithImageBuffer(
            allocator: kCFAllocatorDefault,
            imageBuffer: pixelBuffer,
            formatDescription: format,
            sampleTiming: &timingInfo,
            sampleBufferOut: &sampleBuffer
        )

        guard status == noErr else { return nil }
        return sampleBuffer
    }

    /// Fills a pixel buffer with a solid BGRA color.
    static func fill(
        pixelBuffer: CVPixelBuffer,
        red: UInt8,
        green: UInt8,
        blue: UInt8,
        alpha: UInt8 = 255
    ) {
        CVPixelBufferLockBaseAddress(pixelBuffer, [])
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, []) }

        guard let baseAddress = CVPixelBufferGetBaseAddress(pixelBuffer) else { return }

        let width = CVPixelBufferGetWidth(pixelBuffer)
        let height = CVPixelBufferGetHeight(pixelBuffer)
        let bytesPerRow = CVPixelBufferGetBytesPerRow(pixelBuffer)
        let ptr = baseAddress.assumingMemoryBound(to: UInt8.self)

        for y in 0 ..< height {
            for x in 0 ..< width {
                let offset = y * bytesPerRow + x * 4
                ptr[offset + 0] = blue // B
                ptr[offset + 1] = green // G
                ptr[offset + 2] = red // R
                ptr[offset + 3] = alpha // A
            }
        }
    }

    /// Generates an animated color bar test pattern.
    static func generateTestPattern(
        pixelBuffer: CVPixelBuffer,
        frameNumber: UInt64
    ) {
        CVPixelBufferLockBaseAddress(pixelBuffer, [])
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, []) }

        guard let baseAddress = CVPixelBufferGetBaseAddress(pixelBuffer) else { return }

        let width = CVPixelBufferGetWidth(pixelBuffer)
        let height = CVPixelBufferGetHeight(pixelBuffer)
        let bytesPerRow = CVPixelBufferGetBytesPerRow(pixelBuffer)
        let ptr = baseAddress.assumingMemoryBound(to: UInt8.self)

        // SMPTE-style color bars with scrolling animation
        let colors: [ColorBar] = [
            .init(red: 255, green: 255, blue: 255), // White
            .init(red: 255, green: 255, blue: 0), // Yellow
            .init(red: 0, green: 255, blue: 255), // Cyan
            .init(red: 0, green: 255, blue: 0), // Green
            .init(red: 255, green: 0, blue: 255), // Magenta
            .init(red: 255, green: 0, blue: 0), // Red
            .init(red: 0, green: 0, blue: 255) // Blue
        ]

        let barWidth = max(1, width / colors.count)
        let scrollOffset = Int(frameNumber % UInt64(width))
        for x in 0 ..< width {
            let adjustedX = (x + scrollOffset) % width
            let color = colors[min(adjustedX / barWidth, colors.count - 1)]
            let offset = x * 4
            ptr[offset] = color.blue
            ptr[offset + 1] = color.green
            ptr[offset + 2] = color.red
            ptr[offset + 3] = 255
        }
        for y in 1 ..< height {
            baseAddress.advanced(by: y * bytesPerRow).copyMemory(from: baseAddress, byteCount: width * 4)
        }
    }
}
