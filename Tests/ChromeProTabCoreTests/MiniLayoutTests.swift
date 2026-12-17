import Foundation
import Testing
@testable import ChromeProTabCore

@Suite struct MiniLayoutTests {
    private let area = WindowFrame(left: 260, top: 30, right: 2560, bottom: 1440)
    private let corner = WindowFrame(left: 2060, top: 1040, right: 2560, bottom: 1440)

    @Test func placesInBottomCornerAwayFromPanel() {
        #expect(MiniLayout.placement(area: area, existing: [], panelOnLeft: true) == corner)
        #expect(MiniLayout.placement(area: area, existing: [], panelOnLeft: false) == WindowFrame(left: 260, top: 1040, right: 760, bottom: 1440))
    }

    @Test func stacksUpwardAndRestartsWhenFull() {
        #expect(MiniLayout.placement(area: area, existing: [corner], panelOnLeft: true) == WindowFrame(left: 2060, top: 640, right: 2560, bottom: 1040))
        let full = WindowFrame(left: 2060, top: 200, right: 2560, bottom: 1440)
        #expect(MiniLayout.placement(area: area, existing: [full], panelOnLeft: true) == corner)
    }

    @Test func largerActualSizeStaysInsideTheCorner() {
        let actual = WindowFrame(left: 2060, top: 1040, right: 2660, bottom: 1540)
        #expect(MiniLayout.anchored(actual: actual, requested: corner, area: area, panelOnLeft: true) == WindowFrame(left: 1960, top: 940, right: 2560, bottom: 1440))
    }

    @Test func mainAreaShrinksByTheWidestDockedWindow() {
        let wider = WindowFrame(left: 1900, top: 640, right: 2560, bottom: 1040)
        #expect(MiniLayout.mainArea(area: area, minis: [corner, wider], panelOnLeft: true, minimumWidth: 500) == WindowFrame(left: 260, top: 30, right: 1900, bottom: 1440))
        #expect(MiniLayout.mainArea(area: area, minis: [WindowFrame(left: 260, top: 1040, right: 760, bottom: 1440)], panelOnLeft: false, minimumWidth: 500) == WindowFrame(left: 760, top: 30, right: 2560, bottom: 1440))
    }

    @Test func mainAreaIgnoresWindowsMovedAwayAndKeepsMinimumWidth() {
        let middle = WindowFrame(left: 1200, top: 500, right: 1700, bottom: 900)
        let otherScreen = WindowFrame(left: 4000, top: 500, right: 4500, bottom: 900)
        #expect(MiniLayout.mainArea(area: area, minis: [middle, otherScreen], panelOnLeft: true, minimumWidth: 500) == area)
        #expect(MiniLayout.mainArea(area: area, minis: [], panelOnLeft: true, minimumWidth: 500) == area)
        let narrow = WindowFrame(left: 0, top: 0, right: 900, bottom: 900)
        #expect(MiniLayout.mainArea(area: narrow, minis: [WindowFrame(left: 450, top: 500, right: 900, bottom: 900)], panelOnLeft: true, minimumWidth: 500) == narrow)
    }
}
