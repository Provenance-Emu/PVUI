//
//  PVGPUViewController.swift
//  Provenance
//
//  Created by Joseph Mattiello on 5/27/24.
//  Copyright © 2024 Provenance Emu. All rights reserved.
//

import Foundation
import os
import Defaults
import PVSettings
#if canImport(UIKit)
import UIKit
#endif
#if canImport(QuartzCore)
import QuartzCore
#endif
import Metal
import CoreGraphics
#if canImport(OpenGL)
import OpenGL
#endif
#if canImport(OpenGLES)
import OpenGLES.ES3
#endif

#if os(macOS)
public typealias BaseViewController = NSViewController
#elseif targetEnvironment(macCatalyst)
public typealias BaseViewController = UIViewController
#else
import GLKit
#if USE_METAL
public typealias BaseViewController = UIViewController  /// Use UIViewController for Metal
#else
public typealias BaseViewController = GLKViewController /// Use GLKViewController for OpenGL
#endif
#endif

/// State shared by the draw paths and the first-frame watchdog. A session reset
/// must clear both timing and notification eligibility in the same critical section.
struct FramePresentationState: Sendable {
    private var lastTimestamp: CFTimeInterval?
    private var intervals: [CFTimeInterval] = []
    private static let sampleLimit = 60
    private(set) var hasPresentedFirstFrame = false

    mutating func trackInterval(at timestamp: CFTimeInterval) {
        if let lastTimestamp {
            intervals.append(timestamp - lastTimestamp)
            if intervals.count > Self.sampleLimit {
                intervals.removeFirst()
            }
        }
        lastTimestamp = timestamp
    }

    /// Returns true only for the first presentation in this session.
    mutating func markPresented(at timestamp: CFTimeInterval) -> Bool {
        trackInterval(at: timestamp)
        guard !hasPresentedFirstFrame else { return false }
        hasPresentedFirstFrame = true
        return true
    }

    var averageInterval: CFTimeInterval? {
        guard !intervals.isEmpty else { return nil }
        return intervals.reduce(0, +) / Double(intervals.count)
    }
}

@objc
@objcMembers
public class PVGPUViewController: BaseViewController {
    var screenType: String = "crt"

    /// Flag to indicate that custom positioning is being used
    public var useCustomPositioning: Bool = false

    /// Custom frame to use when useCustomPositioning is true
    public var customFrame: CGRect = .zero

    #if os(macOS) || targetEnvironment(macCatalyst)
    public var isPaused: Bool = false
    #endif
    #if os(macOS)
    public var framesPerSecond: Double = 0
    public var timeSinceLastDraw: TimeInterval = 0
    #endif

    private let presentation = OSAllocatedUnfairLock(initialState: FramePresentationState())

    #if os(iOS)
    public override var prefersHomeIndicatorAutoHidden: Bool {
//        let shouldHideHomeIndicator: Bool = PVControllerManager.shared.hasControllers
//        return shouldHideHomeIndicator
        return true
    }

    public override var preferredScreenEdgesDeferringSystemGestures: UIRectEdge {
        return [.left, .right, .bottom]
    }

    public override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        setNeedsUpdateOfHomeIndicatorAutoHidden()
        setNeedsUpdateOfScreenEdgesDeferringSystemGestures()
    }

    #endif

    /// Track frame presentation for FPS calculation and first-frame notification.
    /// Call this from GL/Metal draw paths after a frame is actually scheduled for presentation.
    public func markFramePresented() {
        let shouldPost = presentation.withLock { $0.markPresented(at: CACurrentMediaTime()) }
        guard shouldPost else { return }
        DispatchQueue.main.async {
            NotificationCenter.default.post(name: .pvFirstFramePresented, object: self)
        }
    }

    /// Reset first-frame tracking when starting a new emulation session.
    public func resetFirstFrameTracking() {
        presentation.withLock { $0 = FramePresentationState() }
    }

    /// Whether a frame has reached the screen since the last `resetFirstFrameTracking()`.
    public var hasPresentedFirstFrame: Bool {
        presentation.withLock { $0.hasPresentedFirstFrame }
    }

    /// Track frame presentation for FPS calculation.
    func trackFramePresentation() {
        presentation.withLock { $0.trackInterval(at: CACurrentMediaTime()) }
    }

    /// Calculate from a snapshot. Never call GLKit while holding the lock (#2982).
    private var averageFrameInterval: CFTimeInterval? {
        let snapshot = presentation.withLock { $0 }
        return snapshot.averageInterval
    }

    #if os(iOS) || os(tvOS)
    #if !USE_METAL
    public override var timeSinceLastDraw: TimeInterval {
        averageFrameInterval ?? super.timeSinceLastDraw
    }

    /// GLKViewController exposes framesPerSecond as an Int.
    public var calculatedFramesPerSecond: Double {
        guard let interval = averageFrameInterval, interval > 0 else { return Double(super.framesPerSecond) }
        return 1.0 / interval
    }
    #else
    public var timeSinceLastDraw: TimeInterval {
        averageFrameInterval ?? 0
    }

    public var framesPerSecond: Double {
        guard let interval = averageFrameInterval, interval > 0 else { return 0 }
        return 1.0 / interval
    }
    #endif
    #endif
}

public extension Notification.Name {
    /// Posted once per emulation session when the GPU view schedules its first presented frame.
    static let pvFirstFramePresented = Notification.Name("pvFirstFramePresented")
}
