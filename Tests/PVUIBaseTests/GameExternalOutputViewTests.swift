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
    @Test("Only a newly installed Phosphor Persistence chain needs a second paused frame")
    func pausedFrameHistory() {
        let preset = "slang:bezel/uborder/base_presets/uborder-bezel-reflections/crt/phosphor-persistence"
        var history = BezelFrameHistory(presetID: preset)
        let firstPaused = history.didEncodeFrame(paused: true)
        #expect(firstPaused)
        let secondPaused = history.didEncodeFrame(paused: true)
        #expect(!secondPaused)

        history = BezelFrameHistory(presetID: preset)
        let firstLive = history.didEncodeFrame(paused: false)
        #expect(!firstLive)
        let alreadyLive = history.didEncodeFrame(paused: true)
        #expect(!alreadyLive)

        history = BezelFrameHistory(presetID: TVBezelShader.ambientID)
        let ambient = history.didEncodeFrame(paused: true)
        #expect(!ambient)
        history = BezelFrameHistory()
        let noBezel = history.didEncodeFrame(paused: true)
        #expect(!noBezel)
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
