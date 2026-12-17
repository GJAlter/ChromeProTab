import Foundation

/// 작은 창을 놓을 자리와, 작은 창을 피해 좁아진 큰 창 영역을 정한다. 작은 창은 패널 반대쪽 가장자리에 아래부터 쌓는다.
public enum MiniLayout {
    public static let defaultWidth = 500
    public static let defaultHeight = 400
    static let edgeTolerance = 40 // 가장자리에서 이 안쪽이면 붙어 있는 것으로 본다

    public static func placement(area: WindowFrame, existing: [WindowFrame], panelOnLeft: Bool) -> WindowFrame {
        let width = min(defaultWidth, (area.right - area.left) / 2), height = min(defaultHeight, area.bottom - area.top)
        let stackTop = existing.filter { isDocked($0, area: area, panelOnLeft: panelOnLeft) }.map(\.top).min() ?? area.bottom
        let bottom = stackTop - height >= area.top ? stackTop : area.bottom // 더 쌓을 곳이 없으면 맨 아래에 겹친다
        return frame(width: width, height: height, bottom: bottom, area: area, panelOnLeft: panelOnLeft)
    }

    /// Chrome 이 최소 크기 때문에 요청보다 크게 만들었을 때, 화면 밖으로 나가지 않게 같은 구석에 다시 맞춘다.
    public static func anchored(actual: WindowFrame, requested: WindowFrame, area: WindowFrame, panelOnLeft: Bool) -> WindowFrame {
        frame(width: actual.right - actual.left, height: actual.bottom - actual.top, bottom: requested.bottom, area: area, panelOnLeft: panelOnLeft)
    }

    /// 가장자리에 붙은 작은 창만큼 좁힌 영역. 사용자가 다른 곳으로 옮긴 작은 창은 자리를 비우지 않는다.
    public static func mainArea(area: WindowFrame, minis: [WindowFrame], panelOnLeft: Bool, minimumWidth: Int) -> WindowFrame {
        let docked = minis.filter { isDocked($0, area: area, panelOnLeft: panelOnLeft) }
        let left = panelOnLeft ? area.left : max(area.left, docked.map(\.right).max() ?? area.left)
        let right = panelOnLeft ? min(area.right, docked.map(\.left).min() ?? area.right) : area.right
        guard right - left >= minimumWidth else { return area }
        return WindowFrame(left: left, top: area.top, right: right, bottom: area.bottom)
    }

    static func isDocked(_ frame: WindowFrame, area: WindowFrame, panelOnLeft: Bool) -> Bool {
        let gap = panelOnLeft ? area.right - frame.right : frame.left - area.left
        let fits = (frame.right - frame.left) * 2 <= area.right - area.left + edgeTolerance
        return abs(gap) <= edgeTolerance && fits && frame.centerY >= area.top && frame.centerY < area.bottom
    }

    private static func frame(width: Int, height: Int, bottom: Int, area: WindowFrame, panelOnLeft: Bool) -> WindowFrame {
        let left = panelOnLeft ? area.right - width : area.left
        let top = max(area.top, bottom - height)
        return WindowFrame(left: left, top: top, right: left + width, bottom: top + height)
    }
}
