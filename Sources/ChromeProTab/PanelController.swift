import AppKit
import ChromeProTabCore

final class TabPanel: NSPanel {
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

final class PanelController: NSObject, NSTableViewDataSource, NSTableViewDelegate, NSWindowDelegate, NSMenuDelegate {
    private static let collapsedKey = "collapsedProfiles"
    private static let alignKey = "alignWindows"
    private static let pullBackKey = "pullBackMovedWindows"
    private static let hiddenKey = "hiddenProfiles"
    private static let miniWindowsKey = "miniWindows"
    private static let miniWindowsPIDKey = "miniWindowsChromePID"
    private static let reserveMiniKey = "reserveMiniWindowSpace"
    private static let aliasesKey = "profileAliases"
    private static let fillsHeightKey = "panelFillsHeight"
    private static let colorsKey = "profileColors"
    private static let frameName = "TabPanel"
    private static let defaultWidth: CGFloat = 260
    private static let minimumAlignedWidth: CGFloat = 500
    private static let dockDelay: TimeInterval = 0.3

    let panel: TabPanel
    private let tableView = ClickThroughTableView()
    private let favicons = FaviconStore()
    private var urlByTab: [String: String] = [:]
    private var rowURLs: [String] = []
    private var rowKeys: [String] = []
    private var draggedTab: (tabID: String, windowID: String, url: URL, profileKey: String)?
    private var rebuildPendingAfterDrag = false
    private var dragSourceRow: Int?
    private var miniWindows: Set<String> = PanelController.savedMiniWindows() // 작은 창으로 분리해 정렬에서 뺀 창
    private var makingMini = false // 떼어 내는 동안 새 창을 큰 창 자리로 맞추지 않는다
    private var transientNotice: String?
    private var dropPreview: DropPreview?
    private var dragWatchTimer: Timer?

    private struct DropPreview: Equatable {
        let range: ClosedRange<Int>
        let profileID: String
        let copy: Bool
    }
    var switchToExistingTab: () -> Bool = { true } // 링크 열기 설정과 같은 값을 쓴다
    private var aliases: [String: String]
    private var colorIndexes: [String: Int]
    private var displayNames: [String: String] = [:]
    private let edgeStrip = GradientView()
    private var edgeLeading: NSLayoutConstraint!
    private var edgeTrailing: NSLayoutConstraint!
    private var panelOnLeft = true
    private var followedChromeAtLaunch = false
    private var lastContext: AlignmentEngine.Context?
    private var incognitoCursor = -1
    private(set) var isPresentingDialog = false
    private let grip = ResizeGrip()
    private let widthGrip = WidthGrip()
    private var widthGripLeading: NSLayoutConstraint!
    private var widthGripTrailing: NSLayoutConstraint!
    /// 패널이 화면 전체 높이를 쓰는지. 디스플레이가 바뀌어도 전체 높이를 유지하려고 따로 기억한다.
    private var fillsHeight: Bool {
        get { UserDefaults.standard.object(forKey: Self.fillsHeightKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: Self.fillsHeightKey) }
    }
    private(set) var hiddenProfiles: Set<String>
    private let source: TabSource
    private var snapshot = SourceSnapshot()
    private var rows: [PanelRow] = []
    private var collapsed: Set<String>
    private var placedInitially: Bool
    private var engine = AlignmentEngine()
    private var lastFrameSerial = 0
    private var dockWork: DispatchWorkItem?
    private var isDocking = false
    private var presentPending = false
    private var hasPresented = false

    var alignmentEnabled: Bool {
        get { UserDefaults.standard.object(forKey: Self.alignKey) as? Bool ?? true }
        set {
            UserDefaults.standard.set(newValue, forKey: Self.alignKey)
            engine.reset()
            refresh()
        }
    }

    /// 작은 창이 있는 동안 큰 창들을 좁혀 겹치지 않게 할지. 기본은 큰 창 크기를 유지하고 작은 창을 그 위에 겹쳐 놓는다.
    var reservesMiniSpace: Bool {
        get { UserDefaults.standard.bool(forKey: Self.reserveMiniKey) }
        set {
            UserDefaults.standard.set(newValue, forKey: Self.reserveMiniKey)
            refresh()
        }
    }

    var pullBack: Bool {
        get { UserDefaults.standard.bool(forKey: Self.pullBackKey) }
        set {
            UserDefaults.standard.set(newValue, forKey: Self.pullBackKey)
            refresh()
        }
    }

    init(source: TabSource) {
        self.source = source
        collapsed = Set(UserDefaults.standard.stringArray(forKey: Self.collapsedKey) ?? [])
        panel = TabPanel(contentRect: NSRect(x: 0, y: 0, width: Self.defaultWidth, height: 600), styleMask: [.nonactivatingPanel, .borderless, .resizable], backing: .buffered, defer: true)
        placedInitially = panel.setFrameUsingName(Self.frameName)
        hiddenProfiles = Set(UserDefaults.standard.stringArray(forKey: Self.hiddenKey) ?? [])
        aliases = UserDefaults.standard.dictionary(forKey: Self.aliasesKey) as? [String: String] ?? [:]
        colorIndexes = UserDefaults.standard.dictionary(forKey: Self.colorsKey) as? [String: Int] ?? [:]
        super.init()
        configurePanel()
        source.onUpdate = { [weak self] in self?.apply($0) }
        source.setHiddenProfiles(hiddenProfiles)
        favicons.onLoaded = { [weak self] in self?.faviconLoaded(origin: $0) }
        NotificationCenter.default.addObserver(self, selector: #selector(screensChanged), name: NSApplication.didChangeScreenParametersNotification, object: nil)
    }

    private func configurePanel() {
        // 제목 표시줄 없는 패널로 둔다. 제목 표시줄이 있으면 Stage Manager 가 패널을 앱 창으로 다뤄 화면 왼쪽의 앱 목록 자리에서 밀어낸다.
        // 둥근 모서리·그림자·폭 조절은 직접 붙인다.
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.hasShadow = true
        // Stage Manager 의 앱 목록 위에도 보이도록 일반 창보다 위에 둔다. 다른 앱으로 넘어갈 때는 Chrome 비활성화 신호로 바로 숨긴다.
        panel.isFloatingPanel = true
        panel.level = .floating
        panel.animationBehavior = .none
        panel.becomesKeyOnlyIfNeeded = true
        panel.hidesOnDeactivate = false
        panel.isMovableByWindowBackground = true
        panel.isReleasedWhenClosed = false
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle, .auxiliary]
        panel.minSize = NSSize(width: 160, height: 200)
        panel.setFrameAutosaveName(Self.frameName)
        panel.delegate = self

        let background = NSVisualEffectView()
        background.material = .sidebar
        background.blendingMode = .behindWindow
        background.state = .active
        background.maskImage = Self.roundedMask(radius: 10)

        let column = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("main"))
        column.resizingMask = .autoresizingMask
        tableView.addTableColumn(column)
        tableView.headerView = nil
        tableView.style = .fullWidth
        tableView.backgroundColor = .clear
        tableView.selectionHighlightStyle = .none
        tableView.intercellSpacing = .zero
        tableView.columnAutoresizingStyle = .uniformColumnAutoresizingStyle
        tableView.dataSource = self
        tableView.delegate = self
        tableView.target = self
        tableView.action = #selector(rowClicked)
        tableView.registerForDraggedTypes([.chromeProTabTab])
        tableView.setDraggingSourceOperationMask([.move, .copy], forLocal: true)
        tableView.setDraggingSourceOperationMask([], forLocal: false) // 패널 밖으로는 끌어내지 않는다
        tableView.draggingDestinationFeedbackStyle = .none // 기본 표시 대신 놓을 프로필 구역을 직접 강조한다
        let contextMenu = NSMenu()
        contextMenu.delegate = self
        tableView.menu = contextMenu


        let scroll = NSScrollView()
        scroll.documentView = tableView
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.autohidesScrollers = true
        scroll.automaticallyAdjustsContentInsets = false
        scroll.contentInsets = NSEdgeInsets(top: 0, left: 0, bottom: 0, right: 0)
        grip.translatesAutoresizingMaskIntoConstraints = false
        grip.toolTip = "끌어서 높이 조절"
        scroll.translatesAutoresizingMaskIntoConstraints = false

        background.addSubview(scroll)
        background.addSubview(grip)
        setUpProfileIndicators(in: background)
        widthGrip.translatesAutoresizingMaskIntoConstraints = false
        widthGrip.toolTip = "끌어서 폭 조절"
        background.addSubview(widthGrip) // 색 띠보다 위에 둔다
        widthGripLeading = widthGrip.leadingAnchor.constraint(equalTo: background.leadingAnchor)
        widthGripTrailing = widthGrip.trailingAnchor.constraint(equalTo: background.trailingAnchor)
        NSLayoutConstraint.activate([
            scroll.leadingAnchor.constraint(equalTo: background.leadingAnchor),
            scroll.trailingAnchor.constraint(equalTo: background.trailingAnchor),
            scroll.topAnchor.constraint(equalTo: background.topAnchor, constant: 6), // 투명 제목 표시줄 아래까지 목록을 올린다
            scroll.bottomAnchor.constraint(equalTo: grip.topAnchor),
            grip.leadingAnchor.constraint(equalTo: background.leadingAnchor),
            grip.trailingAnchor.constraint(equalTo: background.trailingAnchor),
            grip.bottomAnchor.constraint(equalTo: background.bottomAnchor),
            grip.heightAnchor.constraint(equalToConstant: 14),
            widthGrip.topAnchor.constraint(equalTo: background.topAnchor),
            widthGrip.bottomAnchor.constraint(equalTo: grip.topAnchor),
            widthGrip.widthAnchor.constraint(equalToConstant: 8),
            widthGripTrailing,
        ])
        panel.contentView = background
    }

    func refresh() { source.refresh() }

    /// 처음 보여 줄 때는 첫 수집 결과로 자리를 정한 다음 화면에 올린다. 그 뒤로는 바로 올린다.
    func present() {
        guard !panel.isVisible else { return }
        if hasPresented {
            panel.orderFrontRegardless()
        } else {
            presentPending = true
        }
    }

    func cancelPresent() { presentPending = false }

    /// 새 창이 생겼다는 알림을 받자마자 부른다.
    func snapNewWindows() {
        guard alignmentEnabled, !makingMini, panel.isVisible, let lastContext, NSEvent.pressedMouseButtons == 0 else { return }
        source.snapNewWindows(context: lastContext, known: Set(engine.states.keys).union(miniWindows))
    }

    func realignDetached() {
        engine.realignDetached()
        refresh()
    }

    var onProfiles: (([String]) -> Void)? // 프로필 목록을 읽을 때마다 부른다

    private func apply(_ new: SourceSnapshot) {
        snapshot = new
        if !new.profiles.isEmpty { onProfiles?(new.profiles.map(\.id)) }
        if new.status == .chromeNotRunning { updateMiniWindows([]) } // 창 ID 는 Chrome 이 켜져 있는 동안만 유효하다
        placeInitiallyIfNeeded()
        if presentPending {
            // 처음 띄울 때는 자리를 먼저 잡고 보여 준다. 저장된 위치에 한 번 떴다가 옮겨지는 깜빡임을 막는다.
            presentPending = false
            if alignmentEnabled {
                followChromeScreenIfNeeded()
                dock()
            }
            hasPresented = true
            Trace.log("present at \(panel.frame)")
            panel.orderFrontRegardless()
        }
        alignWindows()
        updateEdgeSide()
        rebuildRows()
    }

    private func rebuildRows() {
        // 끄는 동안 목록이 바뀌면 커서 아래의 프로필 구역이 밀려 엉뚱한 프로필에 놓일 수 있어, 끝날 때까지 미룬다.
        guard draggedTab == nil else {
            rebuildPendingAfterDrag = true
            return
        }
        var built: [PanelRow] = []
        switch snapshot.status {
        case .ok: break
        case .chromeNotRunning: built.append(.notice(kind: .info, text: "Chrome이 실행 중이 아닙니다."))
        case .automationDenied: built.append(.notice(kind: .automation, text: "자동화 권한이 필요합니다. 눌러서 설정을 엽니다."))
        case .failed(let code): built.append(.notice(kind: .info, text: "Chrome에서 탭을 읽지 못했습니다. (오류 \(code))"))
        }
        if !snapshot.accessibilityTrusted { built.append(.notice(kind: .accessibility, text: "프로필을 구분하려면 손쉬운 사용 권한이 필요합니다. 눌러서 설정을 엽니다.")) }
        if let transientNotice { built.append(.notice(kind: .info, text: transientNotice)) }
        if alignmentEnabled, engine.detachedCount > 0 { built.append(.notice(kind: .realign, text: "직접 옮긴 창 \(engine.detachedCount)개는 그대로 둡니다. 눌러서 다시 정렬합니다.")) }
        built += PanelRows.build(windows: snapshot.windows, profileIDByWindow: snapshot.profileIDByWindow, profiles: styledProfiles(), collapsed: collapsed, hidden: hiddenProfiles, incognito: snapshot.incognito)
        updateCurrentProfile()
        urlByTab = Dictionary(snapshot.windows.flatMap { $0.tabs.map { ($0.id, $0.url) } }, uniquingKeysWith: { first, _ in first })
        let urls = built.map(url(for:))
        guard built != rows || urls != rowURLs else { return }
        rows = built
        rowURLs = urls
        rowKeys = ProfileStyle.profileKeys(for: built)
        tableView.reloadData()
    }

    private func url(for row: PanelRow) -> String {
        if case .tab(_, let tabID, _, _, _, _) = row { return urlByTab[tabID] ?? "" }
        return ""
    }

    private func faviconLoaded(origin: String) {
        guard draggedTab == nil else {
            rebuildPendingAfterDrag = true
            return
        }
        let indexes = IndexSet(rowURLs.indices.filter { favicons.origin(forPageURL: rowURLs[$0]) == origin })
        if !indexes.isEmpty { tableView.reloadData(forRowIndexes: indexes, columnIndexes: IndexSet(integer: 0)) }
    }

    /// 저장된 위치가 없으면 맨 앞 Chrome 창이 있는 디스플레이의 왼쪽 가장자리에 둔다.
    private func placeInitiallyIfNeeded() {
        guard !placedInitially, let front = snapshot.windows.filter({ !$0.minimized }).min(by: { $0.zIndex < $1.zIndex }), let primary = NSScreen.screens.first else { return }
        let point = NSPoint(x: CGFloat(front.frame.centerX), y: primary.frame.maxY - CGFloat(front.frame.centerY))
        guard let screen = NSScreen.screens.first(where: { $0.frame.contains(point) }) else { return }
        let visible = screen.visibleFrame
        setPanelFrame(NSRect(x: visible.minX, y: visible.minY, width: Self.defaultWidth, height: visible.height))
        placedInitially = true
    }

    // MARK: - 창 정렬

    /// 패널 옆의 정렬 영역 전체(작은 창 자리를 빼기 전).
    private func alignmentArea() -> (screen: NSScreen, area: WindowFrame, panelOnLeft: Bool, primaryHeight: CGFloat)? {
        guard let screen = panelScreen(), let primary = NSScreen.screens.first else { return nil }
        let visible = screen.visibleFrame
        let onLeft = panel.frame.midX < visible.midX
        let area = onLeft ? NSRect(x: panel.frame.maxX, y: visible.minY, width: visible.maxX - panel.frame.maxX, height: visible.height) : NSRect(x: visible.minX, y: visible.minY, width: panel.frame.minX - visible.minX, height: visible.height)
        guard area.width >= Self.minimumAlignedWidth else { return nil }
        return (screen, ScreenGeometry.chromeFrame(fromAppKit: area, primaryHeight: primary.frame.height), onLeft, primary.frame.height)
    }

    private func alignmentContext(mouseDown: Bool) -> AlignmentEngine.Context? {
        guard let (screen, area, onLeft, height) = alignmentArea() else { return nil }
        let minis = reservesMiniSpace ? snapshot.windows.filter { miniWindows.contains($0.id) && !$0.minimized }.map(\.frame) : []
        return AlignmentEngine.Context(
            target: MiniLayout.mainArea(area: area, minis: minis, panelOnLeft: onLeft, minimumWidth: Int(Self.minimumAlignedWidth)), panelScreen: ScreenGeometry.chromeFrame(fromAppKit: screen.frame, primaryHeight: height),
            screens: NSScreen.screens.map { ScreenGeometry.chromeFrame(fromAppKit: $0.frame, primaryHeight: height) }, pullBack: pullBack, mouseDown: mouseDown)
    }

    private func alignWindows() {
        guard alignmentEnabled, !makingMini, snapshot.status == .ok, panel.isVisible, snapshot.frameSerial >= lastFrameSerial else { return } // 내가 요청한 이동이 아직 반영되지 않은 스냅샷으로는 판단하지 않는다
        let mouseDown = NSEvent.pressedMouseButtons != 0
        if !mouseDown {
            followChromeScreenIfNeeded()
            dock()
        }
        guard let context = alignmentContext(mouseDown: mouseDown) else { return }
        lastContext = context
        let commands = engine.plan(windows: snapshot.windows.filter { !miniWindows.contains($0.id) }, context: context)
        if !commands.isEmpty {
            Trace.log("align \(commands.count) windows → \(context.target)")
            lastFrameSerial = source.setFrames(commands)
        }
    }

    /// 패널을 Chrome 창이 있는 디스플레이로 옮긴다. 시작할 때는 맨 앞 창을 따라가고, 그 뒤로는 패널 쪽 디스플레이에 Chrome 창이 하나도 없을 때만 옮긴다.
    private func followChromeScreenIfNeeded() {
        let windows = snapshot.windows.filter { !$0.minimized }
        guard let front = windows.min(by: { $0.zIndex < $1.zIndex }), let primary = NSScreen.screens.first, let current = panelScreen() else { return }
        func screen(of window: ChromeWindow) -> NSScreen? {
            let center = NSPoint(x: CGFloat(window.frame.centerX), y: primary.frame.maxY - CGFloat(window.frame.centerY))
            return NSScreen.screens.first { $0.frame.contains(center) }
        }
        let atLaunch = !followedChromeAtLaunch
        followedChromeAtLaunch = true
        guard let target = screen(of: front), target != current, atLaunch || !windows.contains(where: { screen(of: $0) == current }) else { return }
        let from = current.visibleFrame, to = target.visibleFrame
        let onLeft = panel.frame.midX < from.midX
        let width = min(panel.frame.width, to.width / 2)
        let height = min(panel.frame.height, to.height)
        let y = to.maxY - (from.maxY - panel.frame.maxY) - height // 화면 위쪽에서 떨어진 거리를 유지한다
        setPanelFrame(NSRect(x: onLeft ? to.minX : to.maxX - width, y: y, width: width, height: height))
    }

    /// 패널이 있는 디스플레이의 영역. 주 디스플레이 좌상단이 원점인 좌표다.
    func panelScreenFrame() -> CGRect? {
        guard let screen = panelScreen(), let primary = NSScreen.screens.first else { return nil }
        return CGRect(x: screen.frame.minX, y: primary.frame.maxY - screen.frame.maxY, width: screen.frame.width, height: screen.frame.height)
    }

    private func panelScreen() -> NSScreen? {
        func overlap(_ screen: NSScreen) -> CGFloat {
            let intersection = screen.frame.intersection(panel.frame)
            return intersection.isNull ? 0 : intersection.width * intersection.height
        }
        let best = NSScreen.screens.max { overlap($0) < overlap($1) }
        return best.map(overlap) ?? 0 > 0 ? best : NSScreen.main
    }

    /// 정렬을 쓸 때 패널은 화면의 가까운 쪽 가장자리에 붙는다. 폭과 높이, 세로 위치는 조절할 수 있다.
    private func dock() {
        guard let screen = panelScreen() else { return }
        let visible = screen.visibleFrame
        let width = min(max(panel.frame.width, panel.minSize.width), visible.width / 2)
        let onLeft = panel.frame.midX < visible.midX
        let height = fillsHeight ? visible.height : min(max(panel.frame.height, panel.minSize.height), visible.height)
        let y = min(max(panel.frame.minY, visible.minY), visible.maxY - height)
        setPanelFrame(NSRect(x: onLeft ? visible.minX : visible.maxX - width, y: y, width: width, height: height))
    }

    private func setPanelFrame(_ frame: NSRect) {
        guard panel.frame != frame else { return }
        Trace.log("setPanelFrame \(panel.frame) → \(frame)")
        isDocking = true
        panel.setFrame(frame, display: true)
        isDocking = false
    }

    func windowDidMove(_ notification: Notification) {
        Trace.log("windowDidMove \(panel.frame) docking=\(isDocking)")
        panelFrameChanged()
    }

    func windowDidResize(_ notification: Notification) {
        Trace.log("windowDidResize \(panel.frame) docking=\(isDocking)")
        panelFrameChanged()
    }
    @objc private func screensChanged() { refresh() }

    /// 패널을 끌거나 폭을 바꾼 뒤 손을 떼면 다시 붙이고 창들을 새 영역에 맞춘다.
    private func panelFrameChanged() {
        guard alignmentEnabled, !isDocking else { return }
        dockWork?.cancel()
        let work = DispatchWorkItem { [weak self] in
            guard let self else { return }
            guard NSEvent.pressedMouseButtons == 0 else {
                self.panelFrameChanged()
                return
            }
            if let screen = self.panelScreen() { self.fillsHeight = self.panel.frame.height >= screen.visibleFrame.height - 1 }
            self.refresh()
        }
        dockWork = work
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.dockDelay, execute: work)
    }

    // MARK: - 표

    func numberOfRows(in tableView: NSTableView) -> Int { rows.count }

    func tableView(_ tableView: NSTableView, heightOfRow row: Int) -> CGFloat {
        switch rows[row] {
        case .notice: return 46
        case .profile: return 30
        case .window: return 20
        case .incognito: return 30
        case .tab: return 24
        }
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        let cell = tableView.makeView(withIdentifier: PanelCellView.identifier, owner: nil) as? PanelCellView ?? {
            let view = PanelCellView(frame: .zero)
            view.identifier = PanelCellView.identifier
            return view
        }()
        let tint = rowKeys[row].isEmpty ? nil : color(forKey: rowKeys[row])
        if case .tab = rows[row] { cell.configure(rows[row], icon: favicons.icon(forPageURL: rowURLs[row]), tint: tint) } else { cell.configure(rows[row], tint: tint) }
        if case .tab(let windowID, let tabID, _, _, _, _) = rows[row] { cell.onClose = { [weak self] in self?.source.closeTab(tabID: tabID, windowID: windowID) } }
        return cell
    }

    func tableView(_ tableView: NSTableView, rowViewForRow row: Int) -> NSTableRowView? {
        let view = PanelRowView()
        if case .window = rows[row] { view.hoverable = false } else { view.hoverable = true }
        return view
    }

    func tableView(_ tableView: NSTableView, shouldSelectRow row: Int) -> Bool { false }

    // MARK: - 탭을 다른 프로필로 끌어 옮기기

    func tableView(_ tableView: NSTableView, pasteboardWriterForRow row: Int) -> NSPasteboardWriting? {
        guard rows.indices.contains(row), case .tab(let windowID, let tabID, _, _, _, _) = rows[row], PanelDrop.isMovable(url: rowURLs[row]), let url = URL(string: rowURLs[row]) else { return nil }
        draggedTab = (tabID, windowID, url, rowKeys[row])
        dragSourceRow = row
        (tableView.rowView(atRow: row, makeIfNecessary: false) as? PanelRowView)?.isDragSource = true
        startDragWatch()
        let item = NSPasteboardItem()
        item.setString(tabID, forType: .chromeProTabTab)
        return item
    }

    func tableView(_ tableView: NSTableView, draggingSession session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation) {
        draggedTab = nil
        showDropPreview(nil)
        dragWatchTimer?.invalidate()
        dragWatchTimer = nil
        if let row = dragSourceRow { (tableView.rowView(atRow: row, makeIfNecessary: false) as? PanelRowView)?.isDragSource = false }
        dragSourceRow = nil
        if rebuildPendingAfterDrag {
            rebuildPendingAfterDrag = false
            rows = [] // 아이콘만 바뀐 경우도 다시 그리도록
            rebuildRows()
        }
    }

    func tableView(_ tableView: NSTableView, validateDrop info: NSDraggingInfo, proposedRow row: Int, proposedDropOperation dropOperation: NSTableView.DropOperation) -> NSDragOperation {
        guard let dragged = draggedTab, let target = PanelDrop.target(rows: rows, proposedRow: row, above: dropOperation == .above, sourceProfileID: dragged.profileKey),
              let range = PanelDrop.sectionRange(rows: rows, headerRow: target.headerRow) else {
            showDropPreview(nil)
            return []
        }
        tableView.setDropRow(target.headerRow, dropOperation: .on)
        let copy = info.draggingSourceOperationMask == .copy // ⌥ 를 누르면 복사
        showDropPreview(DropPreview(range: range, profileID: target.profileID, copy: copy))
        return copy ? .copy : .move
    }

    /// 놓을 프로필 구역을 그 프로필 색으로 칠하고, 이름 줄 오른쪽에 "여기로 이동/복사" 를 띄운다.
    private func showDropPreview(_ preview: DropPreview?) {
        guard preview != dropPreview else { return }
        if let old = dropPreview {
            for row in old.range where row < tableView.numberOfRows {
                (tableView.rowView(atRow: row, makeIfNecessary: false) as? PanelRowView)?.dropHighlight = nil
            }
            if old.range.lowerBound < tableView.numberOfRows {
                (tableView.view(atColumn: 0, row: old.range.lowerBound, makeIfNecessary: false) as? PanelCellView)?.setDropHint(nil)
            }
        }
        dropPreview = preview
        guard let preview else { return }
        let tint = color(forKey: preview.profileID)
        for row in preview.range where row < tableView.numberOfRows {
            let band: PanelRowView.DropBand
            if preview.range.count == 1 {
                band = .single
            } else if row == preview.range.lowerBound {
                band = .top
            } else if row == preview.range.upperBound {
                band = .bottom
            } else {
                band = .middle
            }
            (tableView.rowView(atRow: row, makeIfNecessary: false) as? PanelRowView)?.dropHighlight = (tint, band)
        }
        (tableView.view(atColumn: 0, row: preview.range.lowerBound, makeIfNecessary: false) as? PanelCellView)?.setDropHint(preview.copy ? "여기로 복사" : "여기로 이동")
    }

    /// 표의 위임 메서드는 커서가 패널 밖으로 나간 것을 알려 주지 않으므로, 끄는 동안 커서 위치를 보고 미리보기를 지운다.
    private func startDragWatch() {
        dragWatchTimer?.invalidate()
        let timer = Timer(timeInterval: 0.1, repeats: true) { [weak self] _ in
            guard let self, self.dropPreview != nil, let window = self.tableView.window else { return }
            let point = self.tableView.convert(window.mouseLocationOutsideOfEventStream, from: nil)
            if !self.tableView.visibleRect.contains(point) { self.showDropPreview(nil) }
        }
        RunLoop.main.add(timer, forMode: .common)
        dragWatchTimer = timer
    }

    func tableView(_ tableView: NSTableView, acceptDrop info: NSDraggingInfo, row: Int, dropOperation: NSTableView.DropOperation) -> Bool {
        guard let dragged = draggedTab, let target = PanelDrop.target(rows: rows, proposedRow: row, above: dropOperation == .above, sourceProfileID: dragged.profileKey) else { return false }
        let keepOriginal = info.draggingSourceOperationMask == .copy
        source.moveTab(url: dragged.url, tabID: dragged.tabID, windowID: dragged.windowID, to: target.profileID, keepOriginal: keepOriginal, switchToExisting: switchToExistingTab()) { outcome in
            if !outcome.opened { NSSound.beep() } // 열지 못했으면 원래 탭은 그대로 둔다
        }
        draggedTab = nil
        return true
    }

    @objc private func rowClicked() {
        let index = tableView.clickedRow
        guard rows.indices.contains(index) else { return }
        switch rows[index] {
        case .tab(let windowID, let tabID, _, _, _, _):
            source.activate(tabID: tabID, windowID: windowID)
        case .profile(let key, let dir, _, _, _, let running):
            if running {
                collapsed.formSymmetricDifference([key])
                UserDefaults.standard.set(Array(collapsed).sorted(), forKey: Self.collapsedKey)
                rebuildRows()
            } else if let dir {
                source.openProfile(dir)
            }
        case .notice(let kind, _):
            switch kind {
            case .accessibility: Permissions.requestAccessibility()
            case .automation: Permissions.openAutomationSettings()
            case .realign: realignDetached()
            case .info: break
            }
        case .incognito(let windowIDs, _):
            // 누를 때마다 다음 시크릿 창을 앞으로 가져온다.
            guard !windowIDs.isEmpty else { return }
            incognitoCursor = (incognitoCursor + 1) % windowIDs.count
            source.raiseWindow(windowIDs[incognitoCursor])
        case .window:
            break
        }
    }

    // MARK: - 우클릭 메뉴와 프로필 숨김

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        let index = tableView.clickedRow
        guard rows.indices.contains(index) else { return }
        switch rows[index] {
        case .tab(let windowID, let tabID, _, _, _, _):
            let isMini = miniWindows.contains(windowID)
            let mini = NSMenuItem(title: isMini ? "원래 크기로" : "작은 창으로 분리", action: isMini ? #selector(contextRestoreMini(_:)) : #selector(contextMakeMini(_:)), keyEquivalent: "")
            mini.target = self
            mini.representedObject = [windowID, tabID]
            menu.addItem(mini)
            menu.addItem(.separator())
            let item = NSMenuItem(title: "탭 닫기", action: #selector(contextCloseTab(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = [windowID, tabID]
            menu.addItem(item)
        case .profile(_, let id?, let name, _, _, _):
            let rename = NSMenuItem(title: "이름 바꾸기…", action: #selector(contextRenameProfile(_:)), keyEquivalent: "")
            rename.target = self
            rename.representedObject = id
            menu.addItem(rename)
            let colors = NSMenuItem(title: "색", action: nil, keyEquivalent: "")
            let submenu = NSMenu()
            for (index, entry) in ProfilePalette.entries.enumerated() {
                let choice = NSMenuItem(title: entry.name, action: #selector(contextSetColor(_:)), keyEquivalent: "")
                choice.target = self
                choice.representedObject = id
                choice.tag = index
                choice.image = ProfilePalette.swatch(entry.color)
                choice.state = colorIndexes[id] == index ? .on : .off
                submenu.addItem(choice)
            }
            colors.submenu = submenu
            menu.addItem(colors)
            menu.addItem(.separator())
            let item = NSMenuItem(title: "‘\(name)’ 프로필 숨기기", action: #selector(contextHideProfile(_:)), keyEquivalent: "")
            item.target = self
            item.representedObject = id
            menu.addItem(item)
        default:
            break
        }
    }

    // MARK: - 작은 창

    @objc private func contextMakeMini(_ sender: NSMenuItem) {
        guard let ids = sender.representedObject as? [String], ids.count == 2, !makingMini, let (_, area, onLeft, _) = alignmentArea() else { return }
        let existing = snapshot.windows.filter { miniWindows.contains($0.id) && !$0.minimized }.map(\.frame)
        makingMini = true
        source.makeMiniWindow(tabID: ids[1], windowID: ids[0], place: MiniPlacement(frame: MiniLayout.placement(area: area, existing: existing, panelOnLeft: onLeft), area: area, panelOnLeft: onLeft)) { [weak self] windowID in
            guard let self else { return }
            self.makingMini = false
            if let windowID { self.updateMiniWindows(self.miniWindows.union([windowID])) } else { self.showTransientNotice("작은 창으로 분리하지 못했습니다. 탭은 원래 창에 그대로 있습니다.") }
        }
    }

    /// 창은 분리된 채로 두고 크기와 자리만 큰 창들과 같게 돌린다.
    @objc private func contextRestoreMini(_ sender: NSMenuItem) {
        guard let windowID = (sender.representedObject as? [String])?.first else { return }
        updateMiniWindows(miniWindows.subtracting([windowID]))
        guard let context = alignmentContext(mouseDown: false) else { return }
        lastFrameSerial = source.setFrames([windowID: context.target])
    }

    /// 창 ID 는 Chrome 이 켜져 있는 동안만 유효하므로 프로세스 번호와 함께 저장한다.
    private func updateMiniWindows(_ ids: Set<String>) {
        guard ids != miniWindows else { return }
        miniWindows = ids
        UserDefaults.standard.set(ids.sorted(), forKey: Self.miniWindowsKey)
        UserDefaults.standard.set(Self.chromePID, forKey: Self.miniWindowsPIDKey)
    }

    private static var chromePID: Int { NSRunningApplication.runningApplications(withBundleIdentifier: ChromeEvents.bundleIdentifier).first.map { Int($0.processIdentifier) } ?? 0 }

    private static func savedMiniWindows() -> Set<String> {
        guard chromePID != 0, UserDefaults.standard.integer(forKey: miniWindowsPIDKey) == chromePID else { return [] }
        return Set(UserDefaults.standard.stringArray(forKey: miniWindowsKey) ?? [])
    }

    private func showTransientNotice(_ text: String) {
        transientNotice = text
        rebuildRows()
        DispatchQueue.main.asyncAfter(deadline: .now() + 5) { [weak self] in
            self?.transientNotice = nil
            self?.rebuildRows()
        }
    }

    @objc private func contextCloseTab(_ sender: NSMenuItem) {
        guard let ids = sender.representedObject as? [String], ids.count == 2 else { return }
        source.closeTab(tabID: ids[1], windowID: ids[0])
    }

    @objc private func contextHideProfile(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        setHidden(true, profileID: id)
    }

    // MARK: - 프로필 이름과 색

    /// 패널에 보일 이름을 입힌 프로필 목록. 처음 보는 프로필에는 색을 배정해 저장한다.
    private func styledProfiles() -> [ChromeProfile] {
        let ids = snapshot.profiles.map(\.id)
        let assigned = ProfileStyle.assignColors(profileIDs: ids, existing: colorIndexes, paletteCount: ProfilePalette.entries.count)
        if assigned != colorIndexes {
            colorIndexes = assigned
            UserDefaults.standard.set(assigned, forKey: Self.colorsKey)
        }
        displayNames = ProfileStyle.displayNames(profileIDs: ids, aliases: aliases)
        return snapshot.profiles.map { ChromeProfile(id: $0.id, name: displayNames[$0.id] ?? $0.name, expectedDisplayNames: $0.expectedDisplayNames) }
    }

    /// 링크 선택 창과 설정 창이 패널과 같은 이름·색을 쓰도록 내보낸다.
    func profileStyles(for ids: [String]) -> [LinkOpener.ProfileStyleInfo] {
        let names = ProfileStyle.displayNames(profileIDs: ids, aliases: aliases)
        return ids.map { LinkOpener.ProfileStyleInfo(id: $0, name: names[$0] ?? $0, color: color(forKey: $0)) }
    }

    private func color(forKey key: String) -> NSColor {
        guard let index = colorIndexes[key], ProfilePalette.entries.indices.contains(index) else { return .systemGray }
        return ProfilePalette.entries[index].color
    }

    private func setUpProfileIndicators(in background: NSView) {
        edgeStrip.ignoresMouse = true
        for view in [edgeStrip] {
            view.translatesAutoresizingMaskIntoConstraints = false
            background.addSubview(view)
        }
        edgeLeading = edgeStrip.leadingAnchor.constraint(equalTo: background.leadingAnchor)
        edgeTrailing = edgeStrip.trailingAnchor.constraint(equalTo: background.trailingAnchor)
        NSLayoutConstraint.activate([
            edgeStrip.topAnchor.constraint(equalTo: background.topAnchor),
            edgeStrip.bottomAnchor.constraint(equalTo: background.bottomAnchor),
            edgeStrip.widthAnchor.constraint(equalTo: background.widthAnchor, multiplier: 0.5),
            edgeTrailing,
        ])
    }

    /// 맨 앞 Chrome 창의 프로필을 Chrome 쪽 가장자리에 그 프로필의 색으로 보여 준다.
    private func updateCurrentProfile() {
        let front = snapshot.windows.filter { !$0.minimized }.min { $0.zIndex < $1.zIndex }
        let frontIncognito = snapshot.incognito.filter { !$0.minimized }.map(\.zIndex).min()
        let incognitoIsFront = frontIncognito.map { z in front.map { z < $0.zIndex } ?? true } ?? false
        let key = incognitoIsFront ? PanelRows.unknownProfileKey : front.map { snapshot.profileIDByWindow[$0.id] ?? PanelRows.unknownProfileKey }
        let tint = key.map(color(forKey:))
        // Chrome 창과 맞닿는 가장자리에서 패널 안쪽으로 넓게 퍼지며 사라진다.
        let edge = tint?.withAlphaComponent(0.2), clear = tint?.withAlphaComponent(0)
        edgeStrip.setGradient(from: panelOnLeft ? clear : edge, to: panelOnLeft ? edge : clear)
    }

    /// 가장자리 색은 Chrome 창과 맞닿는 쪽에 둔다.
    private func updateEdgeSide() {
        guard let screen = panelScreen() else { return }
        let onLeft = panel.frame.midX < screen.visibleFrame.midX
        panelOnLeft = onLeft
        widthGrip.growsFromLeft = !onLeft
        if widthGripTrailing.isActive != onLeft {
            (onLeft ? widthGripLeading : widthGripTrailing)?.isActive = false
            (onLeft ? widthGripTrailing : widthGripLeading)?.isActive = true
        }
        guard edgeTrailing.isActive != onLeft else { return }
        (onLeft ? edgeLeading : edgeTrailing)?.isActive = false
        (onLeft ? edgeTrailing : edgeLeading)?.isActive = true
    }

    private func restyle() {
        rows = []
        rebuildRows()
    }

    @objc private func contextRenameProfile(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String else { return }
        let alert = NSAlert()
        alert.messageText = "프로필 이름"
        alert.informativeText = "패널에 보일 이름입니다. 비워 두면 Chrome의 이름(\(id))에서 자동으로 정합니다."
        let field = NSTextField(frame: NSRect(x: 0, y: 0, width: 260, height: 24))
        field.stringValue = aliases[id] ?? ""
        field.placeholderString = ProfileStyle.shortName(id)
        alert.accessoryView = field
        alert.addButton(withTitle: "확인")
        alert.addButton(withTitle: "취소")
        alert.window.initialFirstResponder = field
        isPresentingDialog = true
        NSApp.activate(ignoringOtherApps: true)
        let response = alert.runModal()
        isPresentingDialog = false
        NSRunningApplication.runningApplications(withBundleIdentifier: ChromeEvents.bundleIdentifier).first?.activate()
        guard response == .alertFirstButtonReturn else { return }
        let value = String(field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines).prefix(40))
        aliases[id] = value.isEmpty ? nil : value
        UserDefaults.standard.set(aliases, forKey: Self.aliasesKey)
        restyle()
    }

    @objc private func contextSetColor(_ sender: NSMenuItem) {
        guard let id = sender.representedObject as? String, ProfilePalette.entries.indices.contains(sender.tag) else { return }
        colorIndexes[id] = sender.tag
        UserDefaults.standard.set(colorIndexes, forKey: Self.colorsKey)
        restyle()
    }

    func setHidden(_ hidden: Bool, profileID: String) {
        if hidden { hiddenProfiles.insert(profileID) } else { hiddenProfiles.remove(profileID) }
        UserDefaults.standard.set(Array(hiddenProfiles).sorted(), forKey: Self.hiddenKey)
        source.setHiddenProfiles(hiddenProfiles)
    }
}

extension PanelController {
    /// 제목 표시줄 없는 창의 둥근 모서리. 가운데를 늘려 쓰는 마스크 이미지다.
    static func roundedMask(radius: CGFloat) -> NSImage {
        let edge = radius * 2 + 1
        let image = NSImage(size: NSSize(width: edge, height: edge), flipped: false) { rect in
            NSColor.black.setFill()
            NSBezierPath(roundedRect: rect, xRadius: radius, yRadius: radius).fill()
            return true
        }
        image.capInsets = NSEdgeInsets(top: radius, left: radius, bottom: radius, right: radius)
        image.resizingMode = .stretch
        return image
    }
}

extension NSPasteboard.PasteboardType {
    static let chromeProTabTab = NSPasteboard.PasteboardType("local.chromeprotab.tab")
}

enum ProfilePalette {
    static let entries: [(name: String, color: NSColor)] = [
        ("파랑", .systemBlue), ("초록", .systemGreen), ("주황", .systemOrange), ("보라", .systemPurple), ("분홍", .systemPink),
        ("청록", .systemTeal), ("빨강", .systemRed), ("노랑", .systemYellow), ("남색", .systemIndigo), ("갈색", .systemBrown),
    ]

    static func swatch(_ color: NSColor) -> NSImage {
        NSImage(size: NSSize(width: 12, height: 12), flipped: false) { rect in
            color.setFill()
            NSBezierPath(ovalIn: rect.insetBy(dx: 1, dy: 1)).fill()
            return true
        }
    }
}

enum Permissions {
    static func requestAccessibility() {
        let options = ["AXTrustedCheckOptionPrompt": true] as CFDictionary
        if !AXIsProcessTrustedWithOptions(options) { open("x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") }
    }

    static func openAutomationSettings() { open("x-apple.systempreferences:com.apple.preference.security?Privacy_Automation") }

    private static func open(_ string: String) {
        if let url = URL(string: string) { NSWorkspace.shared.open(url) }
    }
}
