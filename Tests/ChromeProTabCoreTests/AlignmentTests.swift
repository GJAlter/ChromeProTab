import CoreGraphics
import Foundation
import Testing
@testable import ChromeProTabCore

private let screen = WindowFrame(left: 0, top: 0, right: 2560, bottom: 1440)
private let otherScreen = WindowFrame(left: 2560, top: 0, right: 5120, bottom: 1440)
private let target = WindowFrame(left: 260, top: 30, right: 2560, bottom: 1440)
private let narrowTarget = WindowFrame(left: 300, top: 30, right: 2560, bottom: 1440)

private func context(target: WindowFrame = target, pullBack: Bool = false, mouseDown: Bool = false) -> AlignmentEngine.Context {
    AlignmentEngine.Context(target: target, panelScreen: screen, screens: [screen, otherScreen], pullBack: pullBack, mouseDown: mouseDown)
}

private func window(_ id: String, _ frame: WindowFrame, minimized: Bool = false) -> ChromeWindow {
    ChromeWindow(id: id, zIndex: 1, frame: frame, minimized: minimized, activeTabIndex: 1, tabs: [ChromeTab(id: id + "-t", title: "t", url: "u")])
}

private let large = WindowFrame(left: 100, top: 30, right: 2400, bottom: 1400)
private let moved = WindowFrame(left: 400, top: 100, right: 2000, bottom: 1300)

@Suite struct ScreenGeometryTests {
    @Test func convertsBottomLeftOriginToTopLeft() {
        #expect(ScreenGeometry.chromeFrame(fromAppKit: CGRect(x: 260, y: 0, width: 2300, height: 952), primaryHeight: 982) == WindowFrame(left: 260, top: 30, right: 2560, bottom: 982))
    }

    @Test func handlesDisplaysBelowOrBesidePrimary() {
        #expect(ScreenGeometry.chromeFrame(fromAppKit: CGRect(x: 4072, y: -458, width: 2560, height: 1410), primaryHeight: 982) == WindowFrame(left: 4072, top: 30, right: 6632, bottom: 1440))
    }
}

@Suite struct AlignmentEngineTests {
    @Test func newWindowIsMovedThenSettles() {
        var engine = AlignmentEngine()
        #expect(engine.plan(windows: [window("1", large)], context: context()) == ["1": target])
        #expect(engine.plan(windows: [window("1", target)], context: context()).isEmpty)
        #expect(engine.states["1"] == .aligned(target: target, settled: target))
    }

    @Test func acceptsFrameChromeActuallyAppliedWithoutLooping() {
        var engine = AlignmentEngine()
        let applied = WindowFrame(left: 260, top: 30, right: 2560, bottom: 1438)
        _ = engine.plan(windows: [window("1", large)], context: context())
        #expect(engine.plan(windows: [window("1", applied)], context: context()).isEmpty)
        #expect(engine.plan(windows: [window("1", applied)], context: context()).isEmpty)
        #expect(engine.detachedCount == 0)
    }

    @Test func alreadyAlignedWindowNeedsNoMove() {
        var engine = AlignmentEngine()
        #expect(engine.plan(windows: [window("1", target)], context: context()).isEmpty)
        #expect(engine.states["1"] == .aligned(target: target, settled: target))
    }

    @Test func userMovedWindowIsDetachedAndLeftAlone() {
        var engine = AlignmentEngine()
        _ = engine.plan(windows: [window("1", large)], context: context())
        _ = engine.plan(windows: [window("1", target)], context: context())
        #expect(engine.plan(windows: [window("1", moved)], context: context()).isEmpty)
        #expect(engine.detachedCount == 1)
        #expect(engine.plan(windows: [window("1", moved)], context: context()).isEmpty)
    }

    @Test func pullBackMovesWindowBackOnlyAfterMouseUp() {
        var engine = AlignmentEngine()
        _ = engine.plan(windows: [window("1", large)], context: context(pullBack: true))
        _ = engine.plan(windows: [window("1", target)], context: context(pullBack: true))
        #expect(engine.plan(windows: [window("1", moved)], context: context(pullBack: true, mouseDown: true)).isEmpty)
        #expect(engine.plan(windows: [window("1", moved)], context: context(pullBack: true)) == ["1": target])
    }

    @Test func realignBringsDetachedWindowBack() {
        var engine = AlignmentEngine()
        _ = engine.plan(windows: [window("1", large)], context: context())
        _ = engine.plan(windows: [window("1", target)], context: context())
        _ = engine.plan(windows: [window("1", moved)], context: context())
        engine.realignDetached()
        #expect(engine.plan(windows: [window("1", moved)], context: context()) == ["1": target])
        _ = engine.plan(windows: [window("1", target)], context: context())
        #expect(engine.detachedCount == 0)
    }

    @Test func detachedWindowPutBackByUserCountsAsAlignedAgain() {
        var engine = AlignmentEngine()
        _ = engine.plan(windows: [window("1", large)], context: context())
        _ = engine.plan(windows: [window("1", target)], context: context())
        _ = engine.plan(windows: [window("1", moved)], context: context())
        #expect(engine.plan(windows: [window("1", target)], context: context()).isEmpty)
        #expect(engine.detachedCount == 0)
    }

    @Test func targetChangeMovesAlignedButNotDetachedWindows() {
        var engine = AlignmentEngine()
        _ = engine.plan(windows: [window("1", large), window("2", large)], context: context())
        _ = engine.plan(windows: [window("1", target), window("2", target)], context: context())
        _ = engine.plan(windows: [window("1", target), window("2", moved)], context: context())
        #expect(engine.plan(windows: [window("1", target), window("2", moved)], context: context(target: narrowTarget)) == ["1": narrowTarget])
    }

    @Test func smallWindowIsTreatedAsAuxiliaryUntilEnlarged() {
        var engine = AlignmentEngine()
        let popup = WindowFrame(left: 800, top: 200, right: 1300, bottom: 800)
        #expect(engine.plan(windows: [window("1", popup)], context: context()).isEmpty)
        #expect(engine.states["1"] == nil)
        #expect(engine.plan(windows: [window("1", large)], context: context()) == ["1": target])
    }

    @Test func windowsOnOtherScreensFullscreenAndMinimizedAreSkipped() {
        var engine = AlignmentEngine()
        let elsewhere = WindowFrame(left: 2700, top: 30, right: 5000, bottom: 1400)
        let windows = [window("other", elsewhere), window("full", screen), window("min", large, minimized: true)]
        #expect(engine.plan(windows: windows, context: context()).isEmpty)
        #expect(engine.states.isEmpty)
    }

    @Test func alignedWindowGoingFullscreenIsNotTouchedOrDetached() {
        var engine = AlignmentEngine()
        _ = engine.plan(windows: [window("1", large)], context: context(pullBack: true))
        _ = engine.plan(windows: [window("1", target)], context: context(pullBack: true))
        #expect(engine.plan(windows: [window("1", screen)], context: context(pullBack: true)).isEmpty)
        #expect(engine.plan(windows: [window("1", target)], context: context(pullBack: true)).isEmpty)
        #expect(engine.states["1"] == .aligned(target: target, settled: target))
    }

    @Test func nothingMovesWhileMouseIsDownAndClosedWindowsAreForgotten() {
        var engine = AlignmentEngine()
        #expect(engine.plan(windows: [window("1", large)], context: context(mouseDown: true)).isEmpty)
        #expect(engine.plan(windows: [window("1", large)], context: context()) == ["1": target])
        _ = engine.plan(windows: [], context: context())
        #expect(engine.states.isEmpty)
    }
}
