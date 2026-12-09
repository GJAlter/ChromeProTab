import CoreGraphics
import Foundation

public enum ScreenGeometry {
    /// AppKit 좌표(주 디스플레이 좌하단 원점)를 Chrome 좌표(주 디스플레이 좌상단 원점)로 바꾼다.
    public static func chromeFrame(fromAppKit rect: CGRect, primaryHeight: CGFloat) -> WindowFrame {
        WindowFrame(left: Int(rect.minX.rounded()), top: Int((primaryHeight - rect.maxY).rounded()), right: Int(rect.maxX.rounded()), bottom: Int((primaryHeight - rect.minY).rounded()))
    }
}

/// Chrome 창들을 패널 옆의 같은 프레임에 맞춘다. 어떤 창을 옮길지만 결정하고 실제 이동은 호출자가 한다.
public struct AlignmentEngine {
    public enum WindowState: Equatable, Sendable {
        case pending(target: WindowFrame) // 이동을 요청했고 결과를 아직 못 봄
        case aligned(target: WindowFrame, settled: WindowFrame) // settled 는 Chrome 이 실제로 적용한 프레임
        case detached // 사용자가 옮겨서 건드리지 않는 창
    }

    public struct Context: Sendable {
        public let target: WindowFrame
        public let panelScreen: WindowFrame
        public let screens: [WindowFrame]
        public let pullBack: Bool // 사용자가 옮긴 창을 다시 끌어올지
        public let mouseDown: Bool // 드래그 중에는 창을 옮기지 않는다

        public init(target: WindowFrame, panelScreen: WindowFrame, screens: [WindowFrame], pullBack: Bool, mouseDown: Bool) {
            self.target = target
            self.panelScreen = panelScreen
            self.screens = screens
            self.pullBack = pullBack
            self.mouseDown = mouseDown
        }
    }

    /// 목표 크기의 이 비율보다 작은 새 창은 팝업 같은 보조 창으로 보고 건드리지 않는다.
    public static let minimumSizeRatio = 0.6

    public private(set) var states: [String: WindowState] = [:]
    private var forced: Set<String> = []

    public init() {}

    public var detachedCount: Int { states.values.filter { $0 == .detached }.count }

    public mutating func reset() {
        states = [:]
        forced = []
    }

    public mutating func realignDetached() {
        forced = Set(states.filter { $0.value == .detached }.keys)
    }

    public mutating func plan(windows: [ChromeWindow], context: Context) -> [String: WindowFrame] {
        let ids = Set(windows.map(\.id))
        states = states.filter { ids.contains($0.key) }
        forced.formIntersection(ids)

        var commands: [String: WindowFrame] = [:]
        for window in windows where !window.minimized && !context.screens.contains(window.frame) { // 화면 전체를 덮은 창은 전체화면으로 본다
            func move() {
                guard !context.mouseDown else { return }
                commands[window.id] = context.target
                states[window.id] = .pending(target: context.target)
                forced.remove(window.id)
            }
            switch states[window.id] {
            case nil:
                guard Self.isAlignable(window.frame, context: context) else { continue }
                if window.frame == context.target { states[window.id] = .aligned(target: context.target, settled: window.frame) } else { move() }
            case .pending(let target):
                if target == context.target { states[window.id] = .aligned(target: target, settled: window.frame) } else { move() }
            case .aligned(let target, let settled):
                if target != context.target {
                    move()
                } else if window.frame != settled {
                    if context.pullBack { move() } else { states[window.id] = .detached }
                }
            case .detached:
                if window.frame == context.target {
                    states[window.id] = .aligned(target: context.target, settled: window.frame) // 사용자가 직접 제자리로 돌려놓음
                } else if forced.contains(window.id) {
                    move()
                }
            }
        }
        return commands
    }

    /// 처음 보는 창을 정렬 대상으로 삼을지. 패널이 있는 디스플레이의 충분히 큰 창이고 전체화면이 아니어야 한다.
    public static func isAlignable(_ frame: WindowFrame, context: Context) -> Bool {
        !context.screens.contains(frame) && isOnPanelScreen(frame, context) && isLargeEnough(frame, context.target)
    }

    private static func isOnPanelScreen(_ frame: WindowFrame, _ context: Context) -> Bool {
        let screen = context.panelScreen
        return frame.centerX >= screen.left && frame.centerX < screen.right && frame.centerY >= screen.top && frame.centerY < screen.bottom
    }

    private static func isLargeEnough(_ frame: WindowFrame, _ target: WindowFrame) -> Bool {
        Double(frame.right - frame.left) >= Double(target.right - target.left) * Self.minimumSizeRatio && Double(frame.bottom - frame.top) >= Double(target.bottom - target.top) * Self.minimumSizeRatio
    }
}
