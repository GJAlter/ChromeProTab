import Foundation

/// CHROMEPROTAB_TRACE=1 로 실행하면 시각과 함께 진행 상황을 표준 오류로 찍는다. 탭 제목과 URL 은 찍지 않는다.
enum Trace {
    static let enabled = ProcessInfo.processInfo.environment["CHROMEPROTAB_TRACE"] == "1"

    static func log(_ message: @autoclosure () -> String) {
        guard enabled else { return }
        FileHandle.standardError.write(Data(String(format: "[%.3f] %@\n", Date().timeIntervalSince1970.truncatingRemainder(dividingBy: 1000), message()).utf8))
    }
}
