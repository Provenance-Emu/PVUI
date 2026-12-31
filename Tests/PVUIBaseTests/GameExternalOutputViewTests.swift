//
//  GameExternalOutputViewTests.swift
//  PVUIBaseTests
//
//  The picture shape the output view keeps for the renderer.
//

#if os(iOS) || os(tvOS)
import CoreGraphics
import Metal
import Testing
import SkinKitBezels
@testable import PVUIBase

@Suite("GameExternalOutputView")
@MainActor
struct GameExternalOutputViewTests {
    private let phosphor = "slang:bezel/uborder/base_presets/uborder-bezel-reflections/crt/phosphor-persistence"

    @Test("Only a newly installed Phosphor Persistence chain needs a second paused frame")
    func pausedFrameHistory() throws {
        var history = BezelFrameHistory(presetID: phosphor)
        let id = try #require(history.pendingID)
        let first = history.needsRedraw(after: id, paused: true)
        let second = history.needsRedraw(after: id, paused: true)
        #expect(first)
        #expect(!second)
        #expect(history.pendingID == nil)

        history = BezelFrameHistory(presetID: phosphor)
        let liveID = try #require(history.pendingID)
        let live = history.needsRedraw(after: liveID, paused: false)
        #expect(!live)
        #expect(history.pendingID == liveID)
        let liveSecond = history.needsRedraw(after: liveID, paused: false)
        #expect(!liveSecond)
        #expect(history.pendingID == nil)
        #expect(BezelFrameHistory(presetID: TVBezelShader.ambientID).pendingID == nil)
        #expect(BezelFrameHistory().pendingID == nil)
    }

    @Test("A live frame finishing after pause still needs a presentation")
    func pausedDuringSubmission() throws {
        var history = BezelFrameHistory(presetID: phosphor)
        let liveSubmission = try #require(history.pendingID)
        let nowPaused = history.needsRedraw(after: liveSubmission, paused: true)
        #expect(nowPaused)
        #expect(history.pendingID == liveSubmission)
        let resumed = history.needsRedraw(after: liveSubmission, paused: false)
        #expect(!resumed)
        #expect(history.pendingID == nil)
    }

    @Test("A failed frame does not seed a new TV or start a retry loop")
    func failedFrameHistory() throws {
        var history = BezelFrameHistory(presetID: phosphor)
        let stale = try #require(history.pendingID)
        history = BezelFrameHistory(presetID: phosphor)
        let id = try #require(history.pendingID)
        let ignored = history.needsRedraw(after: stale, paused: true)
        let retry = history.needsRedraw(after: id, paused: true, failure: .logOnly)
        let seeded = history.needsRedraw(after: id, paused: true)
        let exhausted = history.needsRedraw(after: id, paused: true, failure: .logOnly)
        #expect(!ignored)
        #expect(retry)
        #expect(seeded)
        #expect(!exhausted)
        #expect(history.pendingID == nil)
        let staleCompletion = history.needsRedraw(after: id, paused: true)
        #expect(!staleCompletion)
    }

    @Test("GPU faults and access revocation never request another draw")
    func terminalFrameFailure() throws {
        for failure in [TVFrameFailure.Action.dropTV, .accessRevoked] {
            var history = BezelFrameHistory(presetID: phosphor)
            let id = try #require(history.pendingID)
            let retry = history.needsRedraw(after: id, paused: true, failure: failure)
            #expect(!retry)
            #expect(history.pendingID == nil)
        }
    }

    @Test("Screen controls track the requested TV even before the first drawable")
    func processingCapabilities() throws {
        let device = try #require(MTLCreateSystemDefaultDevice())
        let view = GameExternalOutputView(device: device) {}
        #expect(view.processingStatus.renderer == .none)
        #expect(view.processingStatus.supported.isEmpty)
        let tv = try #require(TVBezelCatalog.bezel(id: "studio-monitor"))
        view.showBezel(tv, lightsRoom: false, flatGlass: true, reflections: false) {}
        #expect(view.processingStatus.supported.contains(.screenEffects))
        let preset = TVBezel(presetID: TVBezelShader.ambientID, name: "uBorder Ambient")
        view.showBezel(preset, lightsRoom: false, flatGlass: true) {}
        #expect(view.processingStatus.supported.contains(.screenEffects))
        view.showBezel(nil, lightsRoom: false, flatGlass: true) {}
        #expect(view.processingStatus.supported.isEmpty)
    }

    @Test("Turning off uBorder picture passes keeps the frame and independent reflections")
    func standaloneEffects() throws {
        let bezel = TVBezel(presetID: TVBezelShader.ambientID, name: "uBorder Ambient")
        func scene(flat: Bool) -> TVBezelScene? {
            let key = TVBezelScene.key(bezel: bezel, lightsRoom: false, flatGlass: flat, scenePixelWidth: 1920)
            return TVBezelScene.outputScene(bezel: bezel, lightsRoom: false, flatGlass: flat, scenePixelWidth: 1920,
                                            key: key, canvas: TVBezelArtwork.canvas, shape: .standard, hasPreset: { _ in true })
        }
        let full = try #require(scene(flat: false))
        let frame = try #require(scene(flat: true))
        #expect(full.presetID == TVBezelShader.ambientID)
        #expect(full.usesStandalonePictureEffects)
        #expect(!frame.usesStandalonePictureEffects)
        #expect(frame.key != full.key)
        #expect(frame.presetID == TVBezelShader.bezelOnlyID)
        #expect(frame.screenInput == .unfiltered)
        #expect(frame.tubeRect == full.tubeRect)
        #expect(frame.values["bz_ref_str"] == full.values["bz_ref_str"])
        #expect(frame.applying(disabledEffects: [.reflections]).values["bz_ref_str"] == 0)
        #expect(scene(flat: false) == full)
    }

    @Test("A new picture shape is kept with no TV showing, so the renderer stops reporting it")
    func keepsShapeWithoutATV() throws {
        let device = try #require(MTLCreateSystemDefaultDevice())
        let view = GameExternalOutputView(device: device) {}
        #expect(view.pictureShape == .standard)
        #expect(!view.hasBezel)
        view.pictureAspectDidChange(CGSize(width: 16, height: 9))
        #expect(view.pictureShape == .wide)
        view.pictureAspectDidChange(CGSize(width: 4, height: 3))
        #expect(view.pictureShape == .standard)
    }
}
#endif
