# ChromeProTab — Chrome 프로필 통합 패널 계획서

- 작성일: 2026-12-08
- 상태: 설계 결정은 끝났다(10절). 회사 프로필은 정책으로 확장 설치가 막힌 것을 확인했고, 그에 따라 AppleScript/AX 경로를 주 경로로 삼았다. 8절의 남은 항목은 각 단계에서 확인한다.
- 이 문서는 원 브리프를 로컬 실험과 공식 문서 대조로 검토해 보완한 것이다. 원 브리프와 달라진 결정은 0절에 모았다.

## 0. 원 브리프 대비 바뀐 점

| # | 원 브리프 | 변경 | 근거 |
|---|---|---|---|
| 1 | 창 정렬은 손쉬운 사용 API(`AXUIElement`)로 한다 | 창 ID를 지정하는 방식으로 한다(AppleScript `set bounds of window id`, 확장 경로에서는 `chrome.windows.update`) | 창을 같은 프레임에 겹치면 위치·크기로 AX 창을 구분할 수 없게 된다. 창 ID 지정은 겹쳐도 정확하다 |
| 2 | 손쉬운 사용 권한은 창 정렬에 쓴다 | 자동화·손쉬운 사용 두 권한을 계속 쓰되, 손쉬운 사용은 읽기(창 제목·알림)에만 쓴다 | 회사 프로필이 확장을 못 써서 권한 없는 구성은 불가능하다. 6.3절 |
| 3 | 프로필 식별은 창 제목 → Local State → 확장 순으로 시도 | 확장 경로는 `gaia_id` 매칭이 1순위, 창 제목은 PoC 전용 | AX 제목에만 프로필 이름이 붙는 것을 확인했다(3절). 표시 이름은 중복·변경될 수 있지만 `gaia_id`는 고정이다 |
| 4 | `getProfileUserInfo`의 이메일을 맞춘다 | `{accountStatus: 'ANY'}`로 호출하고 `id`(gaia id)를 맞춘다 | 기본값 `SYNC`는 동기화를 켠 계정만 돌려준다. `Profile 1`은 동기화 미동의 상태라 기본값이면 빈 값이 온다 |
| 5 | 이벤트별 증분 메시지(생성·삭제·갱신…) | 이벤트 발생 시 디바운스 후 프로필 전체 스냅샷을 다시 보낸다 | Chrome → 호스트 한도는 64MiB라 스냅샷이 충분히 들어간다. 증분 동기화 버그 계열이 통째로 사라진다 |
| 6 | AppleScript 폴링은 PoC 후 확장으로 대체된다 | AppleScript/AX가 주 경로이고, 확장은 개인 프로필용 선택 단계(Phase 4)다 | 회사 프로필(`Profile 2`)은 확장 설치가 정책으로 차단된다(확인 완료). AppleScript는 모든 프로필을 한 번에 읽는다 |
| 9 | 1~2초 폴링 | `AXObserver` 알림으로 즉시 폴링 + 3초 주기 폴링 | 손쉬운 사용 권한이 어차피 필요하므로 알림을 써서 지연을 줄인다 |
| 10 | 프로필 목록은 `Local State` 파일에서 읽는다 | Chrome의 프로필 메뉴에서 읽고, 닫힌 프로필도 그 메뉴 항목을 눌러 연다 | macOS가 설치된 앱의 Chrome 데이터 폴더 접근을 막는다. 메뉴의 이름은 창 제목의 이름과 같은 문자열이라 이름 계산도 필요 없다 |
| 7 | Xcode 전제 | SwiftPM + 번들 조립 스크립트 | Xcode가 없고 Command Line Tools만 있다(2절) |
| 8 | 보안 항목 없음 | 6절 추가 | 탭 URL·제목은 민감 정보이고, 소켓이 TCC 우회 통로가 될 수 있다 |

## 1. 목표와 완료 기준

macOS에서 Chrome을 프로필별로 따로 써야 하는 불편을 줄인다. Chrome은 건드리지 않고, 항상 떠 있는 세로 패널 하나에 모든 프로필의 탭을 모아 보여주고 클릭으로 전환한다. 개인용 도구이며 배포는 하지 않는다.

완료 기준:

- 화면 가장자리에 패널이 떠 있고 **프로필 → 창 → 탭** 구조로 전체 목록이 보인다.
- 탭을 클릭하면 그 탭의 프로필 창이 앞으로 오고 해당 탭이 활성화된다. 패널 클릭은 Chrome의 키 포커스를 빼앗지 않는다.
- 탭이 열리고 닫히거나 제목이 바뀌면 200ms 안에 패널에 반영된다(본구현 기준).
- Chrome 일반 창들이 패널 옆 같은 프레임에 겹쳐 있어, 전환할 때 내용만 바뀌는 것처럼 보인다.
- 실행 중이 아닌 프로필은 "열기" 항목으로 표시된다.
- 탭 제목·URL은 디스크와 로그에 남지 않고, 앱은 네트워크를 쓰지 않는다.

## 2. 로컬 환경 (2026-12-08 확인)

| 항목 | 값 | 영향 |
|---|---|---|
| macOS | 27.2.1 (arm64) | |
| Chrome | 158.0.8127.108 | |
| 개발 도구 | Command Line Tools만 설치, Swift 6.2.4, Xcode 없음 | SwiftPM으로 빌드하고 `.app` 번들은 스크립트로 조립한다. `sdef` 등 Xcode 전용 도구는 못 쓴다 |
| 테스트 | CLT에 `Testing.framework`(Swift Testing) 있음, XCTest 없음 | 단위 테스트는 Swift Testing으로 쓴다 |
| 코드 서명 | 유효한 서명 인증서 2개 보유 | PoC에서 TCC 권한을 빌드 간에 유지하는 데 쓴다(6.3절) |
| 디스플레이 | 3대 (내장 1512pt 폭 + 외장 2560pt 폭 2대) | 패널과 정렬 대상 디스플레이를 정해야 한다(10절) |
| MDM | 미등록, 기기 수준 Chrome 정책 없음 | |
| 네이티브 메시징 | 사용자 단위 `NativeMessagingHosts`에 타사 호스트 4개가 이미 동작 중 | 사용자 단위 매니페스트 경로가 유효함을 간접 확인 |

프로필 3개:

| 디렉터리 | 표시 이름 | gaia_id | 동기화 동의 | 관리 대상 |
|---|---|---|---|---|
| `Default` | (사용자 이름) | 있음 | 예 | 아니오 |
| `Profile 1` | (개인 계정) | 있음 | **아니오** | 아니오 |
| `Profile 2` | (회사 도메인) | 있음 | 예 | **예** (회사 계정) |

세 프로필 모두 `Preferences`에 개발자 모드 설정 값이 없다(꺼진 상태로 보인다). 확인 시점에 열려 있던 창은 `Default` 1개뿐이었다.

## 3. 실험으로 확인한 사실

`scripts/probe/run.sh`로 재현할 수 있다(페이지 제목 원문은 출력하지 않는다).

| 가정 | 결과 |
|---|---|
| 창 제목 끝에 프로필 이름이 붙는가 | **AX에서만 붙는다.** `AXTitle` = `<활성 탭 제목> - Chrome - <표시 이름>`. 구분 문자열은 ` - Google Chrome`이 아니라 ` - Chrome - `이다. 세 프로필의 창을 동시에 띄워 모두 정확히 구분되는 것을 확인했다 |
| 표시 이름의 형식 | `Local State`의 `name`과 다르다. 계정 이름(`gaia_given_name`)과 프로필 이름(`name`)이 같으면 하나만, 다르면 `<계정 이름> (<프로필 이름>)`이다. 이 맥에서는 `Default`만 이름 하나, 나머지 둘은 괄호 형식이다 |
| `AXWindows`의 범위 | **현재 Space의 창만 준다.** Chrome 창이 다른 Space에 있으면 0개가 온다 |
| 다른 Space의 창 | 비공개 API `_AXUIElementCreateWithRemoteToken`으로 요소 ID 0~999를 훑으면 모든 Space의 창을 얻는다. 창 3개에 41ms |
| AppleScript `windows` 순서 | 앞뒤 순서가 아니라 생성 순서로 보인다. 앞뒤 순서는 창의 `index` 속성(작을수록 앞)으로 안다 |
| `AXDocument` | 창마다 있고 활성 탭 URL과 일치한다. 제목·프레임과 함께 대응 키로 쓸 수 있다 |
| AppleScript 창 제목 | 프로필 이름이 없다. `title of window`는 활성 탭 제목과도 다른 문자열이었다(51자 대 57자). 대응에 쓰지 않는다 |
| CGWindow 창 이름 | 프로필 이름이 없다(화면 기록 권한도 필요) |
| AppleScript ↔ AX 창 대응 | 가능. AX 제목에서 ` - Chrome - ` 앞부분이 AppleScript의 **활성 탭 제목**과 같고, AppleScript `bounds`(x1,y1,x2,y2)가 AX 프레임과 일치한다. 같은 프레임에 겹친 두 창도 제목·URL로 구분됐다 |
| AX ↔ CGWindowID | 비공개 API `_AXUIElementGetWindow`가 동작한다 |
| Chrome 프로필 메뉴 | 메뉴 막대의 "프로필" 메뉴에 전체 프로필이 창 제목과 같은 표시 이름으로 나열된다. 항목 식별자는 `switchToProfileFromMenu:`이고 `AXPress`를 지원한다. Chrome 창이 다른 Space에 있어도 읽힌다 |
| `Local State` 접근 | 설치된 앱에서는 읽을 수 없다(`Operation not permitted`). 터미널에서 실행한 프로세스는 터미널의 권한을 물려받아 읽힌다 |
| AppleScript ID | 창 ID·탭 ID가 세션 ID 형태의 큰 정수다. 확장의 `windowId`·`tabId`와 같은 값으로 추정되며 Phase 4에서 확인한다 |

공식 문서로 확인한 사실:

| 항목 | 내용 |
|---|---|
| 메시지 크기 | 호스트 → Chrome 1MB, Chrome → 호스트 64MiB |
| 매니페스트 경로 | 사용자 단위 `~/Library/Application Support/Google/Chrome/NativeMessagingHosts/<이름>.json` |
| `allowed_origins` | 와일드카드 불가 |
| 호스트 인자 | macOS에서는 첫 인자로 호출자 origin(`chrome-extension://<id>/`)만 온다. 프로필 정보는 없다 |
| 호스트 수명 | `connectNative`는 포트가 살아 있는 동안 호스트 프로세스를 유지한다 |
| 서비스 워커 | Chrome 105부터 `connectNative` 포트가 서비스 워커를 살려 둔다. 호스트가 죽으면 포트가 닫히고 워커는 타이머 후 종료된다 |
| `getProfileUserInfo` | `identity.email` 권한 필요. 반환 필드는 `email`, `id`뿐. 미로그인이면 빈 문자열. `accountStatus` 기본값은 `SYNC` |
| `chrome.windows` | `onBoundsChanged` 있음(86+). `update`로 `left/top/width/height/focused/state` 설정 가능. `minimized/maximized/fullscreen` 상태는 위치·크기와 함께 지정할 수 없다. Window 객체에 프로필 식별자는 없다 |

## 4. 구조

```
Chrome (프로세스 1개)
 ├─ 프로필 A ─ 확장(서비스 워커) ─ connectNative ─▶ chromeprotab-host (릴레이, 프로필당 1개)
 ├─ 프로필 B ─ 확장(서비스 워커) ─ connectNative ─▶ chromeprotab-host          │
 └─ 프로필 C (회사, 확장 차단)                                                 │ Unix 도메인 소켓
        ▲                                                                       ▼
        └── AppleScript/AX (주 경로)   ◀────────────────────── ChromeProTab.app (메뉴바 상주, NSPanel)
                                                                    └─ Local State 읽기 (프로필 목록)
```

- 앱은 `TabSource` 프로토콜 하나로 두 경로를 받는다. `ExtensionTabSource`(소켓)와 `AppleScriptTabSource`(폴링).
- 주 경로는 `AppleScriptTabSource`다. 모든 프로필을 한 번에 읽는다.
- Phase 4를 진행하면 프로필 단위로 경로를 고른다. 확장이 연결된 프로필은 확장 경로, 나머지는 AppleScript 경로. 한 프로필의 창을 두 경로에서 중복 표시하지 않는다.
- 릴레이 연결 1개 = 프로필 1개 = 확장 인스턴스 1개. 연결이 살아 있는지가 "프로필이 실행 중인가"의 신호다.

## 5. 상세 설계

### 5.1 패널

- `NSPanel`, 스타일 마스크에 `.nonactivatingPanel`. `becomesKeyOnlyIfNeeded = true`, `hidesOnDeactivate = false`, `level = .floating`.
- `collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]`.
- **표시 기준(2026-12-08 확장)**: Chrome이 맨 앞 앱이거나, 패널이 있는 디스플레이에서 맨 위에 보이는 일반 창이 Chrome의 것이면 표시한다. 다른 디스플레이의 앱이 포커스를 가져가도 패널은 남고, 같은 디스플레이에서 다른 앱 창이 앞에 오거나 Space가 바뀌어 Chrome이 안 보이면 숨는다. 판단은 `CGWindowListCopyWindowInfo`의 앞뒤 순서·소유 프로세스·위치만 쓰고 창 제목은 읽지 않는다(추가 권한 없음). 앱 전환·Space 전환 알림 직후에는 창 순서가 아직 바뀌지 않았을 수 있어 1초 동안 몇 번 다시 확인한다.
- 아래는 맨 앞 앱 추적에 대한 원래 설명이다. `NSWorkspace.didActivateApplicationNotification`으로 맨 앞 앱을 추적해, Chrome(`com.google.Chrome`)이면 보이고 다른 앱이면 숨긴다. 숨김은 지연 없이 한다(2026-12-08 변경. 처음 넣었던 150ms 지연은 다른 앱으로 넘어갈 때 패널이 늦게 사라지는 원인이어서 없앴다). Chrome의 비활성화 신호(`didDeactivateApplication`, AX `AXApplicationDeactivated`) 중 먼저 오는 것으로 숨기며, 신호에서 숨김까지 7ms로 측정됐다. 패널은 "항상 위"가 아니라 일반 창 높이에 두어, 다른 앱의 창이 앞으로 오면 숨김 신호 전에도 그 창이 패널을 덮는다. 패널은 non-activating이라 패널을 눌러도 맨 앞 앱은 Chrome으로 남는다. 설정 창처럼 이 앱 자신이 활성화된 동안에는 숨기지 않는다.
- `LSUIElement = true`, 메뉴바 아이템에 표시/숨김·설정·종료.
- 목록은 view-based `NSOutlineView`. 프로필 섹션 접기 상태는 `UserDefaults`에 저장한다.
- 제목은 일반 텍스트로만 그린다(`NSTextField` 문자열, attributed/HTML 변환 금지).
- 검색 필드(Phase 3)를 누를 때만 패널이 키 윈도우가 된다. non-activating 패널은 앱을 활성화하지 않고도 키 입력을 받는다.

### 5.2 확장 (MV3)

- 구성: `manifest.json` + `sw.js` 두 파일. 빌드 단계와 외부 의존성 없음. 프로필마다 "압축해제된 확장 프로그램 로드"로 같은 폴더를 올린다.
- 권한: `tabs`, `nativeMessaging`, `storage`, `alarms`, `identity`, `identity.email`. `host_permissions`·콘텐츠 스크립트·`scripting` 없음.
- `key`로 ID를 고정한다. 로컬에서 RSA 2048 키를 만들어 공개키(DER, base64)를 `key`에 넣는다. 개인키는 저장소에 두지 않는다.
- 리스너는 모두 서비스 워커 최상위에서 등록한다: `tabs.onCreated/onRemoved/onUpdated/onMoved/onActivated/onAttached/onDetached/onReplaced`, `windows.onCreated/onRemoved/onFocusChanged/onBoundsChanged`, `runtime.onStartup/onInstalled`.
- 어떤 이벤트든 80ms 디바운스 후 `chrome.windows.getAll({populate: true, windowTypes: ['normal']})` 결과를 스냅샷으로 보낸다.
- `favIconUrl`은 `data:` URL이면 버리고, 그 외에는 Phase 3 전까지 보내지 않는다(6절).
- 재연결: `onDisconnect`에서 1s → 2s → … 최대 30s 백오프. `chrome.alarms` 1분 주기로 포트가 없으면 다시 연결한다.

### 5.3 호스트 릴레이 (`chromeprotab-host`)

- Swift CLI, 같은 패키지의 두 번째 실행 타깃. stdin/stdout(4바이트 리틀엔디언 길이 + JSON)과 소켓(같은 프레이밍) 사이를 그대로 전달한다. 내용을 해석하지 않는다.
- 첫 인자가 기대하는 `chrome-extension://<고정 ID>/`가 아니면 즉시 종료한다.
- 앱이 꺼져 있으면 종료하지 않고 2초 간격으로 소켓 연결을 다시 시도한다. 연결되면 확장에 `appConnected`를 보내 hello + 스냅샷을 다시 받는다. (종료 후 재실행 방식보다 프로세스 생성이 적다.)
- stdin EOF(프로필 종료·확장 비활성화)면 종료한다.
- 프레임 길이 상한: 확장 → 앱 8MiB, 앱 → 확장 64KiB. 넘으면 연결을 끊는다.

### 5.4 프로토콜 (v1)

확장 → 앱:

| type | 필드 |
|---|---|
| `hello` | `protocol`, `extensionVersion`, `gaiaId`(없으면 빈 문자열), `profileDir`(`chrome.storage.local`에 저장된 값, 없으면 생략) |
| `snapshot` | `windows[]`: `id, focused, state, left, top, width, height, tabs[]` / `tabs[]`: `id, index, title, url, active, pinned, audible, groupId, status` |
| `result` | `requestId`, `ok`, `error` |

앱 → 확장 (이 5개가 전부다. 그 외 type은 확장이 무시한다):

| type | 필드 | 확장 동작 |
|---|---|---|
| `appConnected` | | hello + snapshot 재전송 |
| `activate` | `requestId, tabId, windowId` | `tabs.update(active)` 후 `windows.update(focused)` 순서. 탭을 먼저 바꿔야 이전 탭이 잠깐 보이지 않는다 |
| `closeTab` | `requestId, tabId` | `tabs.remove` |
| `setBounds` | `requestId, windowId, left, top, width, height` | `state`가 `normal`일 때만 `windows.update` |
| `setProfileDir` | `profileDir` | `chrome.storage.local`에 저장 |

`tabId`·`windowId`·좌표는 정수 검증 후 사용한다. URL을 여는 명령과 코드를 실행하는 명령은 두지 않는다.

### 5.5 프로필 식별

확장 경로(순서대로):

1. `chrome.identity.getProfileUserInfo({accountStatus: 'ANY'})`의 `id`를 `Local State`의 `profile.info_cache.*.gaia_id`와 맞춘다. 현재 세 프로필 모두 이 방법으로 식별된다.
2. `hello.profileDir`(이전에 저장한 값)가 있으면 그것을 쓴다.
3. 둘 다 없으면 패널에 "미지정 프로필"로 표시하고, 사용자가 프로필을 고르면 `setProfileDir`로 저장한다.

AppleScript/AX 경로: AX 제목에서 마지막 ` - Chrome - ` 뒤의 문자열을 Chrome **프로필 메뉴의 항목 제목**과 완전 일치로 맞춘다.

- 프로필 목록은 Chrome 메뉴 막대의 "프로필" 메뉴에서 읽는다(`ChromeProfilesMenu.swift`). 식별자가 `switchToProfileFromMenu:`인 항목들의 제목이 창 제목 끝의 표시 이름과 같은 문자열이다. 메뉴 이름은 언어마다 다르므로 첫 항목의 식별자로 메뉴를 찾는다.
- 프로필의 식별자는 이 표시 이름이다. 디렉터리명(`Default`, `Profile 1`)은 알 수 없고 주 경로에서는 필요하지 않다.
- 접미사 비교(`hasSuffix`)는 쓰지 않는다. 한 프로필의 이름이 다른 프로필 표기의 일부일 수 있고, 이 맥에서 실제로 그렇다.
- 목록은 30초마다, 그리고 프로필이 확정되지 않은 창이 생길 때 다시 읽는다. 이름이 바뀐 프로필의 창은 다시 맞춘다.

`Local State`는 앱이 읽지 않는다. macOS가 다른 앱의 데이터 폴더 접근을 막아서, 설치된 앱에서는 파일과 폴더 모두 `Operation not permitted`로 실패했다(2026-12-08 확인. 개발 중에는 터미널 권한을 물려받아 읽혀서 늦게 드러났다). 전체 디스크 접근 같은 큰 권한을 요구하는 대신 메뉴를 쓴다. `LocalState` 해석 코드는 확장 경로의 gaia id 대응용으로 Core에만 남겨 두었다.

### 5.6 탭 활성화

- 확장 경로: `activate` 전송 → 앱이 `NSRunningApplication.activate()`로 Chrome을 앞으로. 패널이 non-activating이라 Chrome이 이미 앞이면 생략된다.
- 주 경로: AppleScript로 `active tab index` 설정 + `index of window` 1 + `activate`. 스크립트 소스는 고정 문자열이고 ID는 정수 인자로만 넣는다.
- 최소화된 창과 다른 Space의 창이 앞으로 오는지는 8절 3번에서 확인한다.

### 5.7 창 정렬 (Phase 2)

- 목표 프레임 = 패널이 있는 디스플레이의 `visibleFrame`에서 패널 폭을 뺀 영역. AppKit 좌표(좌하단 원점)를 Chrome 좌표(주 디스플레이 좌상단 원점)로 변환한다.
- 대상: 확장이 보고한 `normal` 타입·`normal` 상태 창. `fullscreen`·`minimized`·`maximized`, 팝업·앱(PWA)·DevTools 창은 건드리지 않는다.
- 새 창은 스냅샷에 처음 나타난 시점에 맞춘다.
- 사용자가 옮긴 창: `onBoundsChanged`로 감지한다. 설정 `다시 끌어오기`가 꺼져 있으면(기본) 그 창을 "분리됨"으로 표시하고 놔둔다. 패널의 "정렬" 버튼으로 다시 맞춘다.
- 앱이 보낸 `setBounds`로 생긴 `onBoundsChanged`는 사용자 이동으로 치지 않는다(직전 요청 프레임과 같으면 무시).
- 다른 디스플레이의 창을 끌어올지는 10절에서 정한다.
- 주 경로에서는 AppleScript `set bounds of window id <id>`로 맞춘다. 대상 창은 AppleScript `mode = normal`, `minimized = false`이고 AX `AXFullScreen`이 아닌 창이다. 사용자 이동은 AX 이동·크기 변경 알림(없으면 폴링 비교)으로 감지한다.
- 아래 `onBoundsChanged`·`setBounds` 항목은 확장 경로(Phase 4)에 해당한다.

### 5.8 닫힌 프로필 열기

- 프로필 메뉴의 해당 항목에 `AXPress`를 수행한다. Chrome 자신의 "이 프로필로 전환" 메뉴를 누르는 것과 같다.
- 누를 항목은 식별자 `switchToProfileFromMenu:`와 제목 완전 일치로 고르고, 앱이 가진 프로필 목록에 있는 이름만 받는다.
- 디렉터리명을 알 수 없으므로 `open --args --profile-directory=`는 쓰지 않는다.

### 5.9 AppleScript/AX 경로 상세

- 수집: Apple Event 일괄 조회로 창별 `id, mode, minimized, bounds, active tab index`와 탭별 `id, title, URL`을 읽는다.
- AX 창 열거: `AXWindows`(현재 Space)에 원격 토큰 열거(모든 Space)를 합치고 CGWindowID로 중복을 뺀다. 원격 토큰 API가 사라지면 `AXWindows`만 쓰고, 안 보이는 창은 "프로필 미상"으로 둔다.
- 창–프로필 대응: AX 제목의 표시 이름으로 프로필을 정하고(5.5절), AX 창과 AppleScript 창은 활성 탭 제목 + 프레임 + `AXDocument`(URL)로 맞춘다. 그래도 여럿이면 AppleScript `index`로 가장 앞의 창부터 맞춘다.
- 캐시: 창의 프로필은 바뀌지 않으므로 한 번 확정한 `창 ID → 프로필`을 창이 사라질 때까지 유지한다. 새 창은 생성 직후(맨 앞 창일 때) 확정한다. 창을 겹쳐 둔 뒤에는 캐시만 쓰므로 같은 프레임·같은 제목이어도 헷갈리지 않는다.
- 제목·주소·위치가 모두 같은 창(2026-12-08 추가): 창을 같은 프레임에 겹쳐 쓰면 프로필마다 "새 탭" 창이 있는 상황이 흔하고, 이때는 위 단서로 가릴 수 없다. 이런 창만 1px씩 서로 다르게 옮긴 뒤 AX 창 목록을 읽고 바로 되돌려, 옮긴 프레임에 있는 AX 창의 프로필로 확정한다(`identifyByNudge`). 창마다 한 번만 하고, 방금 생긴 창은 제자리로 옮겨지는 중일 수 있어 다음 수집부터 대상으로 삼는다. 실제로 세 창 모두 확정되는 것을 확인했다.
- 창의 앞뒤 순서는 단서로 쓰지 않는다. Chrome이 알려 주는 `index`가 1인 창과 AX의 메인 창이 서로 다른 경우를 확인했다(Chrome 창이 다른 Space에 있을 때).
- AX 창 탐색 범위(2026-12-08 수정): 요소 번호는 Chrome을 쓰는 동안 계속 커진다. 오래 켜 둔 Chrome에서 창이 999, 1009, 1558번에 있었고, 0~999만 훑던 때는 뒤의 두 창을 못 찾았다. 찾은 번호를 기억해 먼저 확인하고, Chrome이 알려 준 창 개수만큼 못 찾았을 때만 그 뒤 4000개를, 그래도 모자라면 15초에 한 번 전체를 훑는다. 현재 Space의 창만으로 개수가 차면 훑지 않는다.
- AX 목록이 덜 읽혔을 때의 오판 방지(2026-12-08 수정): 같은 AX 창을 두고 경쟁하는 창이 AX 창보다 많으면 확정하지 않는다. 이 검사가 없을 때는 "새 탭" 창 두 개가 하나뿐인 AX 창에 함께 붙어, 다른 프로필의 창이 엉뚱한 프로필로 표시됐다.
- 확정하지 못한 창은 "프로필 미상" 섹션에 두고 다음 폴링에서 다시 시도한다. 1px 이동으로 짝짓기는 실패하면 20초 뒤 다시 시도한다.
- 손쉬운 사용 권한은 읽기와 알림 수신에 쓰고, 동작은 닫힌 프로필을 여는 메뉴 항목 누르기 하나뿐이다(5.8절). AX로 창을 움직이거나 클릭을 합성하지 않는다(8절 3번의 보강이 필요해질 때만 `AXRaise` 추가).

## 6. 보안

### 6.1 위협 모델

지키는 것: 탭 제목·URL(쿼리의 토큰·사내 주소 포함), Chrome을 조작하는 능력, 앱에 부여된 TCC 권한.

| 위협 | 평가 |
|---|---|
| 같은 사용자로 도는 다른 프로세스가 소켓에 붙어 탭 목록을 읽거나 명령을 보냄 | **주된 위협.** AppleScript로 같은 일을 하려면 자동화 권한 프롬프트를 거쳐야 하는데, 소켓은 그 문을 우회한다 |
| 웹 페이지가 제목·URL에 악의적 문자열을 넣음 | 표시·로그·스크립트 조립 경로에서 차단 |
| 다른 확장이 우리 호스트를 호출 | `allowed_origins` 고정 ID로 차단 |
| 파비콘 등으로 방문 기록이 네트워크에 노출 | 앱이 네트워크를 쓰지 않도록 설계 |
| 탭 정보가 디스크에 남음 | 메모리에만 보관 |
| 파비콘 요청으로 방문 사실이 드러남 | 요청은 이미 접속 중인 사이트 자신에게만 가므로 새로 알게 되는 제3자는 없다. 다만 사내 서버·프록시 로그에는 브라우저가 아닌 프로그램의 요청으로 남는다 |
| 사이트가 보낸 조작된 이미지 | 크기 제한 후 ImageIO로만 해석한다(브라우저와 같은 수준의 노출) |
| 같은 사용자 권한의 악성코드가 바이너리·매니페스트를 교체 | 범위 밖. 개인 키로 서명하지 않는 한 막을 수 없고, 그 수준의 공격자는 이미 프로필 데이터를 직접 읽을 수 있다 |

### 6.2 통제 항목

| 영역 | 통제 |
|---|---|
| 소켓 위치 | `~/Library/Application Support/ChromeProTab/ipc.sock`. 디렉터리 `0700`, 소켓 `0600`. `/tmp` 사용 금지 |
| 소켓 피어 검증 | `LOCAL_PEERCRED`로 uid가 자신과 같은지, `LOCAL_PEERPID` + `proc_pidpath`로 피어 실행 파일이 설치된 `chromeprotab-host` 경로인지 확인. 다르면 즉시 끊는다 |
| 단일 인스턴스 | 잠금 파일 `flock` 획득 후에만 기존 소켓을 지우고 새로 연다 |
| 입력 검증 | 양방향 프레임 길이 상한(5.3절). `Codable`로 엄격히 디코드하고 모르는 type은 버린다. 디코드 실패 시 연결 종료 |
| 명령 표면 | 앱 → 확장 명령 5종 고정. URL 열기·스크립트 실행 명령 없음 |
| 확장 권한 | 5.2절의 6개. `host_permissions`·콘텐츠 스크립트 없음. 시크릿 모드 허용은 켜지 않는다 |
| 호스트 매니페스트 | `path` 절대 경로, `allowed_origins`에 고정 ID 1개, 파일 권한 `0644`·실행 파일 `0755`(쓰기는 소유자만) |
| 확장 키 | 개인키(`.pem`)는 생성 후 폐기하거나 저장소 밖에 둔다. `.gitignore`에 `*.pem` |
| 표시 | 제목·URL은 일반 텍스트로만 렌더링, 길이 제한(제목 512자, URL 2048자) |
| 로그 | 탭 제목·URL은 로그에 쓰지 않는다. 필요하면 `os_log`의 `privacy: .private` |
| 저장 | 탭 데이터는 메모리에만. 디스크에는 설정(패널 위치·폭, 접기 상태, 정렬 옵션)만 |
| 네트워크 | 파비콘 요청만 보낸다. 사이트당 첫 페이지 HTML 1번(경로·쿼리 없이 `/`, 512KB·`</head>`까지) + 아이콘 최대 3번 + `/favicon.ico` 1번이다(2026-12-09 사용자 결정으로 첫 페이지 요청 추가). 이전 설명: 파비콘 요청 한 가지만 보낸다(2026-12-08 사용자 결정으로 "네트워크 미사용" 원칙을 완화). 탭이 열려 있는 사이트 자신의 `https://<호스트>/favicon.ico`만 요청하고 제3자 서비스는 쓰지 않는다. 경로·쿼리는 보내지 않고, 쿠키·인증·디스크 캐시를 쓰지 않는다. http 페이지, `chrome://` 등 브라우저 페이지, localhost·점 없는 호스트·`.local`·사설 IP·IPv6 주소는 요청하지 않는다. 리다이렉트는 같은 규칙을 통과하는 https로 3회까지만 따른다. 응답은 200KB까지만 받아 ImageIO로 32px 비트맵으로 줄이고 원본은 버린다. 네트워크 코드는 `FaviconStore.swift` 한 파일에만 둔다. 숨긴 프로필의 탭은 수집 단계에서 버려지므로 요청도 나가지 않는다 |
| 프로세스 실행 | `open`은 인자 배열로 실행, 프로필 디렉터리는 화이트리스트. Chrome 스위치(`--…`)가 섞일 수 있는 자유 입력 인자 금지 |
| AppleScript | 소스는 컴파일 타임 상수, 가변 값은 정수 ID뿐. `execute javascript`는 쓰지 않고 Chrome의 "Apple Events의 JavaScript 허용"도 켜지 않는다 |
| 의존성 | 서드파티 패키지 0개(Swift 표준 라이브러리·AppKit, 순수 JS) |
| 시크릿 창 | 확장 경로에서는 보이지 않는다. AppleScript 경로에서는 `mode = incognito` 창을 걸러낸다 |

### 6.3 TCC 권한

| 권한 | 용도 | 기간 |
|---|---|---|
| 자동화(Apple Events → Chrome) | 탭 목록 읽기, 탭 활성화, 창 프레임 설정, 탭 닫기 | 상시 |
| 손쉬운 사용 | 창 제목의 프로필 이름 읽기, 창 이벤트 알림 | 상시 |

회사 프로필이 확장을 못 쓰므로 두 권한은 계속 필요하다.

- `Info.plist`에 `NSAppleEventsUsageDescription`을 넣는다. 없으면 프롬프트 없이 거부된다.
- ad-hoc 서명은 빌드마다 코드 해시가 바뀌어 TCC 승인이 풀린다. 보유한 서명 인증서로 항상 서명한다. 승인이 서명 주체에 묶이므로, 인증서 없이 바꿔치기한 바이너리는 권한을 이어받지 못한다. (배포용 서명·공증은 여전히 범위 밖이다.)
- 손쉬운 사용 권한을 가진 앱은 다른 앱을 조작할 수 있는 위치에 있다. 앱은 AX를 읽기·알림에만 쓰고, 외부 입력(소켓·네트워크·파일)으로 AX 동작이 일어나는 경로를 만들지 않는다.
- 앱 번들은 `~/Applications`에 두고 소유자만 쓸 수 있게 한다.

### 6.4 회사 프로필

`Profile 2`는 회사 도메인의 관리 대상 프로필이고 확장 설치가 정책으로 차단된다. 이 정책을 우회하는 방법(실행 스위치, 정책 파일 수정 등)은 쓰지 않는다.

AppleScript/AX 경로는 프로필에 아무것도 설치하지 않고 macOS 권한으로 창·탭 목록을 읽는다. 업무 탭의 제목·URL이 이 앱의 메모리에 올라오지만 디스크·로그·네트워크로는 나가지 않는다. 사내 정책상 이것도 곤란하면 Phase 3의 "프로필별 숨김"으로 `Profile 2`를 패널에서 뺀다(이 경우 수집 단계에서 해당 창을 버린다).

## 7. 진행 단계

회사 프로필이 확장을 못 쓰므로 AppleScript/AX 경로를 먼저 제품 수준으로 완성하고, 확장 경로는 마지막에 선택 사항으로 둔다. 각 단계는 통과 기준을 확인한 뒤 다음으로 넘어간다.

### Phase 0 — 패널 + AppleScript/AX 수집 + 클릭 전환

산출물: SwiftPM 패키지, `scripts/build-app.sh`(서명 포함), 패널 UI, `TabSource` 프로토콜, `AppleScriptTabSource`.

- 폴링은 일괄 조회로 한다(`title of tabs of windows`, `URL of tabs of windows`처럼 Apple Event 몇 개로 전부). 탭마다 반복 호출하지 않는다.
- 프로필은 AX 제목 접미사로 붙이고 창 ID별로 캐시한다(5.9절).
- 시크릿 창(`mode = incognito`)은 걸러낸다.

구현 메모 (2026-12-08):

- AppleScript 소스를 실행하지 않고 Apple Event를 직접 보낸다(`ChromeEvents.swift`). 백그라운드 스레드에서 안전하게 보낼 수 있고, 스크립트 문자열을 조립하지 않는다. 이후 문서의 "AppleScript 경로"는 이 방식을 가리킨다.
- 탭 12개에서 수집 1회가 60~80ms였다(Apple Event 10회, 백그라운드 큐). 탭 200개 기준은 아직 재지 못했다.
- 서명은 현재 ad-hoc이다. 전용 인증서 `ChromeProTab Local Signing`을 만들면 `build-app.sh`가 자동으로 쓴다.

통과 기준:

- [x] 단위 테스트 18개 통과(`scripts/test.sh`), 실제 Chrome에서 세 프로필의 창이 각각 정확한 프로필로 수집됨.
- [x] 프로필 2개 이상의 창을 띄우고 `scripts/probe/run.sh`를 돌렸을 때 각 AX 창의 `profile`이 1개이고 `AS일치(제목+프레임+URL)`가 1개씩이다. (2026-12-08 확인)
- [ ] Chrome 창이 다른 Space에 있어도 패널의 프로필 구분이 유지된다.
- [ ] 패널을 클릭해도 Chrome 주소창·페이지의 입력 포커스가 유지된다.
- [ ] 탭 클릭 시 해당 창이 앞으로 오고 탭이 활성화된다(다른 Space의 창, 최소화된 창 포함).
- [ ] 탭 200개에서 폴링 1회가 150ms 이하, 1.5초 주기에서 앱 CPU가 평균 2% 이하다.
- [ ] Chrome이 맨 앞일 때만 패널이 보이고, 앱을 오갈 때 깜빡이지 않는다.

### Phase 1 — 이벤트 기반 갱신

산출물: `AXObserver` 연동, 창–프로필 캐시.

- Chrome 프로세스에 `AXObserver`를 걸어 창 제목 변경·창 생성·소멸·포커스 창 변경 알림이 오면 즉시 한 번 폴링한다. 활성 탭 전환과 활성 탭의 제목 변경은 창 제목을 바꾸므로 이 경로로 바로 잡힌다.
- 백그라운드 탭의 변화는 창 제목에 드러나지 않으므로 주기 폴링(3초)을 함께 유지한다.
- 패널이 숨겨진 동안(Chrome이 앞이 아닐 때)은 폴링을 멈추고, 다시 보일 때 한 번 폴링한다.

구현 메모 (2026-12-08):

- 알림은 Chrome 애플리케이션 요소 하나에만 등록해도 창의 알림이 온다(`AXTitleChanged`, `AXWindowMoved` 수신 확인).
- 알림 후 50ms 모아서 갱신하고, 제목이 계속 바뀌는 페이지에 대비해 이벤트 갱신은 250ms에 한 번으로 제한한다.
- `--watch`로 측정: 뒤에 있는 창의 활성 탭을 바꾸면 약 100ms 뒤 반영됐다(4회, 주기 폴링 없이).

통과 기준:

- [x] 활성 탭 전환이 200ms 안에 반영된다. (약 100ms, 2026-12-08 측정)
- [ ] 새 창·창 닫기가 200ms 안에 패널에 반영된다.
- [ ] 백그라운드 탭 변화는 3초 안에 반영된다.
- [ ] Chrome을 종료했다 다시 켜도 옵저버가 다시 붙는다.

### Phase 2 — 창 정렬

산출물: 정렬 엔진(5.7절), 좌표 변환 단위 테스트, 정렬 on/off와 "다시 끌어오기" 설정.

구현 메모 (2026-12-08):

- 판단은 `AlignmentEngine`(순수 로직, 테스트 14개), 이동은 Apple Event `set bounds`로 한다. 요청한 프레임이 그대로 적용되는 것을 확인했다(1px 이동·복원).
- 정렬을 켜면 패널은 화면의 가까운 쪽 가장자리에 전체 높이로 붙고 폭만 조절된다. 패널 폭을 바꾸거나 다른 디스플레이로 옮기면 손을 뗀 뒤 창들이 새 영역으로 따라온다.
- 대상은 패널이 있는 디스플레이의 창 중 목표 크기의 60% 이상인 창이다. 그보다 작은 창은 팝업 같은 보조 창으로 보고 건드리지 않는다. Apple Event로는 팝업·DevTools 창을 구분할 수 없어서 크기로 가른다. 크게 띄운 DevTools 창은 한 번 정렬되며, 끌어서 옮기면 그 뒤로는 건드리지 않는다.
- 사용자가 옮긴 창은 "분리"로 표시하고 그대로 둔다(패널 위쪽 안내 줄 또는 메뉴에서 다시 정렬). 직접 제자리에 돌려놓으면 다시 정렬 상태가 된다. 분리 상태는 앱을 다시 실행하면 초기화된다.
- 마우스를 누르고 있는 동안에는 창을 옮기지 않는다.
- 내가 요청한 이동이 반영되기 전의 스냅샷으로 판단하지 않도록 프레임 설정에 순번을 붙였다.
- 화면 전체를 덮은 창은 전체화면으로 보고 건드리지 않는다.
- 새 창 빠른 경로(2026-12-08 추가): Chrome은 새 창을 정렬된 자리에서 어긋나게 띄운다(측정: 15~22px, 프로필에 열린 창이 없으면 저장된 위치). 창이 열리는 애니메이션 도중에 옮겨져 깜빡여 보이므로, `AXWindowCreated` 알림을 받으면 지연 없이 별도 큐에서 창 ID·프레임만 읽어 새 창을 바로 제자리에 놓는다. 전체 수집 뒤에 줄을 서던 때는 처음 관측 후 140~270ms였고, 지금은 40~130ms다(AppleScript로 창을 만든 측정이라 Chrome이 그 명령을 처리하는 시간이 섞여 있다). 정렬 대상 판정은 엔진과 같은 `AlignmentEngine.isAlignable`을 쓴다. 어긋남 자체는 Chrome이 정하는 것이라 없앨 수 없다.
- Stage Manager(2026-12-09 확정): 이 맥은 Stage Manager가 켜져 있다. 제목 표시줄이 있는 패널은 Stage Manager가 앱 창으로 다뤄, 화면 왼쪽 가장자리(앱 목록 자리)에 붙이면 124~244pt 밀어냈고 정렬이 다시 당기며 깜빡였다. 앱 번들 안에서 조합별로 시험한 결과 제목 표시줄 없는(borderless) 패널만 밀리지 않았다(`.auxiliary`, `.floating`, `.statusBar`, `.popUpMenu` 레벨은 제목 표시줄이 있으면 소용없었다. 번들이 아닌 스크립트 프로세스에서는 결과가 달라 번들로 시험해야 한다). 사용자는 패널이 Stage Manager 앱 목록 위, 화면 끝에 뜨기를 원한다. 그래서 패널은 `.borderless` + `.floating`이고, 둥근 모서리(마스크 이미지)·그림자·폭 조절 손잡이(Chrome 쪽 가장자리)·높이 조절 손잡이(아래)를 직접 붙였다. 한때 넣었던 "밀려난 거리 학습"은 지웠다.
- 패널 레벨은 `.floating`이다. 다른 앱으로 넘어갈 때는 비활성화 신호로 바로 숨긴다.
- 창–프로필 대응은 Chrome 프로세스 번호와 함께 저장해, Chrome이 그대로 켜져 있으면 앱을 다시 켤 때 1px 이동 없이 되살린다. 창 ID와 프로필 이름만 저장한다.
- 시작할 때는 첫 수집 결과로 디스플레이와 가장자리를 정한 뒤에 패널을 띄운다. 저장된 위치에 한 번 떴다가 옮겨지는 깜빡임을 막는다. 그 뒤의 표시·숨김은 바로 한다.
- 크기 조절은 손잡이로만 한다(제목 표시줄 없는 패널이라 가장자리를 끌 수 없다). 높이는 아래쪽 가운데 손잡이(위쪽 가장자리는 고정), 폭은 Chrome 쪽 가장자리 8pt 영역(마우스를 올리면 세로 막대가 보인다). 이 앱은 활성 앱이 아니어서 커서 모양은 바뀌지 않는다. 패널을 위아래로 옮길 곳은 맨 위 6pt뿐이다.
- `CHROMEPROTAB_TRACE=1`로 실행하면 알림과 창 이동 시각을 표준 오류로 찍는다.

통과 기준:

- [x] 세 프로필의 창이 같은 프레임으로 맞춰진다. (2026-12-08, 창 3개 모두 동일 프레임 확인)
- [ ] 서로 다른 프로필의 탭을 오가도 창 프레임이 1pt도 움직이지 않는다. (프레임이 같으므로 성립할 것으로 보나, 설치된 앱에서 눈으로 확인 필요)
- [ ] 전체화면·최소화 창과 팝업·DevTools 창은 그대로다. (로직 테스트만 통과, 실제 팝업 창으로는 미확인)
- [x] 사용자가 옮긴 창을 그대로 둔다. (2026-12-08, 옮긴 창이 4초 뒤에도 그대로이고 안내 줄 표시 확인. "다시 끌어오기" 옵션은 로직 테스트만 통과)
- [ ] 같은 프레임에 겹친 상태에서도 창–프로필 대응이 틀리지 않는다.
- [ ] 외장 디스플레이를 뽑았다 꽂아도 패널과 창이 유효한 위치로 돌아온다.

### Phase 3 — 편의 기능

검색 필터, 탭 닫기, 닫힌 프로필 열기, 패널 폭 설정, 프로필별 숨김, 로그인 시 실행(`SMAppService`).

구현 메모 (2026-12-08):

- 검색(2026-12-08 사용자 요청으로 패널에서 제거. 필터 로직은 Core에 남아 있다): 패널 맨 위 검색창. 공백으로 나눈 모든 단어가 제목이나 URL에 들어 있는 탭만 남기고(대소문자 무시), 접힌 프로필도 펼쳐 보여 준다. Enter는 첫 결과로 전환, Esc는 지우기. 검색창을 누를 때만 패널이 키 입력을 받고, 탭으로 전환하거나 Esc를 누르면 키 입력을 Chrome에 돌려준다.
- 탭 닫기: 탭 줄에 마우스를 올리면 나오는 ✕ 버튼, 또는 우클릭 메뉴. Apple Event `close`를 창 ID·탭 ID로 지정해 보낸다.
- 프로필 숨김: 프로필 이름 우클릭 → 숨기기. 숨긴 프로필의 창은 수집 직후 버려서 패널·정렬 어디에도 쓰이지 않는다. 메뉴바 아이콘의 "숨긴 프로필"에서 되돌린다. 식별자가 표시 이름이라 프로필 이름을 바꾸면 다시 보인다.
- 닫힌 프로필 열기(5.8절)와 패널 폭 조절은 앞 단계에서 이미 들어갔다.
- 로그인 시 실행: 메뉴바 아이콘의 토글(`SMAppService.mainApp`).
- 프로필 구분(2026-12-08 추가):
  - 이름: Chrome 표기가 `<계정 이름> (<프로필 이름>)`이면 괄호 안의 이름만 보여 준다. 줄인 이름이 서로 겹치면 줄이지 않는다. 프로필 이름 우클릭 → "이름 바꾸기…"로 별칭을 붙일 수 있다(40자까지).
  - 색: 프로필마다 색 하나. 처음 보는 프로필에 안 쓰인 색을 자동 배정해 저장하고, 우클릭 → "색"에서 10가지 중에 바꾼다. 프로필 이름 앞의 점, 그 프로필 구간 왼쪽에 이어지는 띠, 맨 앞 탭의 강조에 쓴다. Chrome에 설정된 프로필 색은 읽을 수 없어(데이터 폴더 차단) 맞추지 않는다.
  - 현재 프로필: Chrome 창과 맞닿는 가장자리에서 패널 안쪽으로 퍼지며 사라지는 그 프로필 색으로만 보여 준다(2026-12-09 사용자 요청으로 패널 맨 위의 색 띠와 이름은 뺐다).
  - 색은 옅게 쓴다(사용자 요청). 맨 위 표시와 맨 앞 탭 강조는 왼쪽에서 오른쪽으로 사라지는 그라데이션, 가장자리 색은 Chrome 창과 맞닿는 쪽에서 패널 안쪽으로 패널 폭의 절반까지 퍼지며 사라지는 그라데이션(클릭은 통과), 구간 띠는 2pt 반투명이다.
  - 패널 높이와 세로 위치는 조절할 수 있다. 가로로는 화면 가장자리에 붙는 것만 유지한다. Chrome 창의 정렬 영역은 패널 높이와 무관하게 화면 전체 높이를 쓴다.
  - 패널은 Chrome 창이 있는 디스플레이를 따라간다. 시작할 때는 맨 앞 Chrome 창의 디스플레이로 가고, 그 뒤로는 패널 쪽 디스플레이에 Chrome 창이 하나도 없을 때만 옮긴다(붙는 쪽과 폭은 유지). 저장된 위치가 다른 디스플레이여서 시작할 때 Chrome 옆에 뜨지 않던 문제를 고친 것이다(2026-12-08, 노트북 화면에 저장된 패널이 외장 디스플레이로 옮겨 가는 것 확인).
  - 패널이 화면 전체 높이를 쓰는지를 따로 기억한다. 디스플레이가 바뀌며 높이가 줄어도 전체 높이로 돌아온다.
  - 별칭과 색은 프로필의 표시 이름을 키로 `UserDefaults`에 저장한다.
- 시크릿 창(2026-12-08 추가, 사용자 요청): 패널 맨 아래에 "시크릿 창 N개 · 탭 M개" 한 줄만 보여 준다. 탭의 제목과 주소는 Chrome에서 다른 창과 함께 읽히지만 창 ID·탭 개수·최소화 여부만 남기고 바로 버리며, 파비콘 요청도 나가지 않는다. 줄을 누르면 시크릿 창을 차례로 앞으로 가져온다. 프로필 구분, 창 정렬, 검색 대상에는 넣지 않는다. 13절의 "시크릿 창 표시는 범위 밖"은 이 개수 표시만 예외로 한다. Chrome에서 프로필 이름을 바꾸면 새 프로필로 취급된다.
- 파비콘(2026-12-09 개선): Chrome처럼 사이트 첫 페이지(`https://<호스트>/`)의 HTML에서 `<link rel="icon">`을 찾아 그 아이콘을 받고(32px에 가까운 것 우선, SVG 제외, base64 data URL 지원, 최대 3개 시도), 없으면 `/favicon.ico`를 받는다. HTML은 `</head>`까지, 최대 512KB만 받고 정규식으로 태그만 읽는다. 로그인 페이지로 넘어가는 사이트는 그 페이지에 아이콘 태그가 없으면 실패한다(쿠키를 보내지 않으므로 로그인 뒤 스크립트가 바꾸는 아이콘은 받을 수 없다). 2026-12-09 확인: 열린 사이트 3곳 중 1곳이 아이콘 태그로 받아졌고, 2곳은 다른 서버의 로그인 페이지로 넘어가 실패했다. `--favicons`로 출처별 개수를 볼 수 있다. 원래 설명: 사이트 자신의 `/favicon.ico`를 앱이 직접 받는다(6.2절 네트워크 항목). 모든 프로필에 적용한다. `/favicon.ico`가 없거나 요청 대상이 아닌 사이트는 주소 첫 글자와 주소별 고정 색으로 만든 글자 아이콘을 쓴다. 페이지 HTML의 `<link rel="icon">`은 읽지 않으므로 아이콘 경로를 따로 지정한 사이트는 글자 아이콘으로 나온다. 사이트(출처)마다 한 번만 받는다. 성공·실패 모두 앱이 켜져 있는 동안 기억하고 다시 요청하지 않는다(2026-12-09 사용자 요청으로 10분 뒤 재시도를 없앴다). 앱을 다시 켜면 새로 받는다.

통과 기준:

- [x] 검색·숨김·파비콘 대상 판정·프로필 이름과 색 배정 단위 테스트 통과(전체 48개).
- [x] 프로필 색·현재 프로필 표시가 화면에 나온다. (2026-12-08 캡처 확인. 이름 바꾸기·색 바꾸기 메뉴는 직접 눌러 보지 못함)
- [x] 파비콘이 실제로 받아져 표시된다. (2026-12-08, 공개 사이트 여러 곳에서 확인. 사내 주소 일부는 글자 아이콘)
- [x] 탭 닫기가 지정한 탭만 닫는다. (2026-12-08, 빈 탭을 만들어 닫은 뒤 그 창의 탭 구성이 원래대로인 것 확인)
- [ ] 검색창 입력·Enter·Esc와 키 입력 반환이 설치된 앱에서 동작한다. (화면 표시만 확인)
- [ ] ✕ 버튼, 우클릭 메뉴, 프로필 숨김·되돌리기, 로그인 시 실행이 설치된 앱에서 동작한다. (직접 눌러 보지 못함)

### Phase 4 (선택) — 확장 경로

개인 프로필(`Default`, `Profile 1`)에만 해당한다. Phase 1 이후에도 백그라운드 탭 반영 지연(최대 3초)이 불편할 때 진행한다. 진행하지 않으면 5.2~5.4절과 소켓 관련 보안 통제는 구현하지 않는다.

산출물: `extension/`, `chromeprotab-host`, `ExtensionTabSource`, `scripts/install-host.sh`, 프로토콜 코덱 단위 테스트.

순서: ⓪ `extension-check/`로 프로필별 사용 가능 여부 확인(아래) → ① `Default`에 설치해 8절의 Phase 4 항목 검증 → ② 프로토콜·소켓·피어 검증 구현 → ③ `Profile 1` 설치.

검사용 확장(`extension-check/`): 본 확장과 같은 `key`·같은 권한을 쓰는 더미다. 로드하면 검사 페이지가 열려 확장 로드·서비스 워커·`tabs`·`windows`·gaia id·`storage`·네이티브 메시징 왕복을 확인하고 "사용 가능/불가"를 표시한다. 탭 제목·URL은 표시하지 않는다.

1. `scripts/check-host/install.sh` 실행(검사용 호스트 매니페스트 설치, 한 번만).
2. 확인할 프로필의 창에서 `chrome://extensions` → 개발자 모드 켜기 → "압축해제된 확장 프로그램을 로드합니다" → `extension-check` 폴더 선택.
3. 검사 페이지의 판정을 확인한다.
4. 확인이 끝나면 확장을 제거하고 `scripts/check-host/install.sh --uninstall`을 실행한다. 본 확장과 ID가 같아서 한 프로필에 둘을 함께 둘 수 없다.

통과 기준:

- [ ] 탭 이벤트 후 패널 반영이 200ms 이하다.
- [ ] 앱 재시작, Chrome 재시작, 확장 재로드, 맥 잠자기 후 복귀 각각에서 30초 안에 목록이 복구된다.
- [ ] 다른 실행 파일로 소켓에 붙으면 거부된다.
- [ ] 한 프로필의 창이 두 경로에서 중복 표시되지 않는다.

## 8. 검증 항목

확인 완료:

| 항목 | 결과 |
|---|---|
| 프로필 여러 개의 창이 동시에 떠 있을 때 AX 제목으로 구분되는가 | **된다.** 2026-12-08 세 프로필의 창 3개가 각각 한 프로필로 확정됐고 AppleScript 창과도 1:1로 대응됐다(창이 다른 Space에 있는 상태에서 확인) |
| `Profile 2`(회사)에 압축해제 확장을 로드할 수 있는가 | **불가.** 2026-12-08 `extension-check` 로드 시 "Extension installation is blocked by policy." 정책을 우회하지 않고 AppleScript/AX 경로를 쓴다 |

남은 항목:

| # | 항목 | 단계 | 방법 | 틀렸을 때 |
|---|---|---|---|---|
| 1 | 제목·프레임·URL이 모두 같은 창이 둘일 때 AppleScript `index`와 AX 쪽 앞뒤 순서로 맞출 수 있는가 | 0 | 같은 프레임에 새 탭 창 2개를 띄우고 프로브 실행 | 그 창들만 "프로필 미상"으로 두고 제목이 달라질 때 확정 |
| 2 | 계정 이름이 겹치는 프로필이 생겨도 표시 이름 규칙이 5.5절 계산과 같은가 | 0 | 프로브의 `profile` 결과가 창마다 1개인지 확인 | 후보 집합을 넓히고 미확정 창은 "프로필 미상" |
| 3 | `set active tab index` + `set index of window` + `activate`가 다른 Space·최소화 창에서도 창을 올리는가 | 0 | 수동 재현 | AX `AXRaise`·`AXMinimized` 해제를 보강 |
| 4 | `AXObserver`가 창 생성·포커스 창 변경·크기 변경 알림도 주는가(제목 변경·이동은 확인 완료) | 1~2 | 새 창을 열고 닫으며 `--watch` 확장 | 해당 변화만 3초 폴링에 맡긴다 |
| 6 | 같은 프레임·같은 제목(새 탭 2개 등)의 창에서 캐시가 대응을 유지하는가 | 2 | 수동 재현 | `AXDocument`(URL)와 창 순서로 보강 |
| 7 | AppleScript의 창·탭 ID가 확장의 `windowId`·`tabId`와 같은가 | 4 | 검사 페이지 값과 프로브 출력 비교 | 프로필 단위로만 경로를 나누고 ID를 교차 사용하지 않는다 |
| 8 | 사용자 단위 호스트 매니페스트가 개인 프로필 2개에서 인식되는가 | 4 | 검사 페이지 | 사실상 확실(기존 타사 호스트가 그렇게 동작) |
| 9 | `getProfileUserInfo({accountStatus:'ANY'})`가 `Profile 1`에서 gaia id를 주는가 | 4 | 검사 페이지 | 5.5절 2·3순위(저장값·수동 지정) |
| 10 | 포트가 열려 있는 동안 서비스 워커가 몇 시간 유지되는가 | 4 | 반나절 방치 후 릴레이 PID 확인 | 알람 주기 재연결(이미 설계에 포함) |
| 11 | 프로필의 마지막 창을 닫으면 포트·릴레이가 끝나는가 | 4 | 창 닫고 릴레이 프로세스 확인 | 창이 0개면 "창 없음 — 열기"로 표시 |

## 9. 리스크

| 리스크 | 가능성 | 대비 |
|---|---|---|
| Chrome 업데이트로 AX 제목 형식 변경 | 중 | 프로필 구분이 깨진다. 접미사 매칭을 한 함수에 격리하고 실패 시 "프로필 미상"으로 표시해 목록·전환은 계속 쓸 수 있게 한다 |
| 비공개 AX API(`_AXUIElementGetWindow`, `_AXUIElementCreateWithRemoteToken`)가 macOS 업데이트로 사라짐 | 낮음~중 | 두 호출을 한 파일에 격리하고 `dlsym` 실패 시 공개 API만으로 동작(현재 Space의 창만 프로필 확정) |
| Chrome이 AppleScript 지원을 축소 | 낮음 | 개인 프로필은 확장 경로(Phase 4)로 옮길 수 있다. 회사 프로필은 대안이 없다 |
| 프로필 표시 이름 중복·변경 | 낮음 | `Local State` 변경 감시로 이름 목록을 갱신하고, 중복이면 경고 표시 |
| 개발자 모드 확장에 대한 Chrome의 제한 강화 | 낮음~중 | 확장이 두 파일뿐이라 조직 내부 게시 등으로 옮기기 쉽다 |
| 창을 겹쳐 두는 UX가 Mission Control·`Cmd+\``에서 어색함 | 중 | 정렬은 설정으로 끌 수 있게 한다. Phase 2 후 실제 사용감으로 판단 |
| 패널 표시·숨김이 앱 전환 때 깜빡임 | 낮음 | 숨김 150ms 지연(5.1절) |
| 서비스 워커가 예상보다 자주 종료됨 | 낮음 | 최상위 리스너 + 알람 재연결 + 연결 시 전체 스냅샷이라 상태 손실 없음 |

## 10. 결정 사항 (2026-12-08 확정)

| # | 항목 | 결정 |
|---|---|---|
| 1 | 패널 표시 범위 | Chrome이 맨 앞 앱일 때만 표시한다(5.1절) |
| 2 | 대상 디스플레이 | Chrome 창이 있는 외장 디스플레이의 왼쪽 가장자리. 다른 디스플레이의 창은 건드리지 않는다 |
| 3 | 전체화면 | 쓰지 않는다. Phase 2는 5.7절대로 진행하고, 전체화면 창이 생기면 건드리지 않는 방어 처리만 둔다 |
| 4 | 회사 프로필 | 확장 설치가 정책으로 차단됨을 확인했다. AppleScript/AX 경로로 표시한다 |
| 5 | 경로 우선순위 | AppleScript/AX 경로를 주 경로로 먼저 완성하고, 확장 경로는 개인 프로필용 선택 단계(Phase 4)로 미룬다 |

확장을 못 까는 프로필도 쓸 수 있다. AppleScript는 프로필과 무관하게 Chrome의 모든 창·탭을 읽으므로 목록 표시·탭 전환·창 정렬이 모두 된다. 차이는 다음과 같다.

| | 확장 경로 | AppleScript/AX 경로 |
|---|---|---|
| 갱신 | 이벤트 즉시(200ms 이내) | 활성 탭·창 변화는 즉시, 백그라운드 탭은 3초 이내 |
| 권한 | 없음 | 자동화 + 손쉬운 사용(앱에 계속 부여) |
| 프로필 식별 | gaia id | 창 제목의 프로필 표시 이름 |
| 사용자가 옮긴 창 감지 | 즉시 | 다음 폴링 때 |
| 탭 닫기 | 가능 | 가능(AppleScript `close`) |

이름 확인: 프로젝트명은 `ChromeProTab`인데 폴더는 `ChromeProTap`이다. 식별자(번들 ID `local.chromeprotab`, 호스트 이름 `local.chromeprotab.host`)는 `ChromeProTab`으로 통일한다.

## 11. 디렉터리와 빌드

```
Package.swift
Sources/
  ChromeProTabCore/    순수 로직 (모델, Local State 해석, 창–프로필 대응, 패널 행 구성)
  ChromeProTab/        앱 (패널, TabSource, Apple Event·AX 수집)
  chromeprotab-host/   릴레이 (Phase 4)
Tests/ChromeProTabCoreTests/
extension/             manifest.json, sw.js
extension-check/       검사용 더미 확장 (본 확장과 같은 key·권한)
scripts/
  build-app.sh         swift build -c release → .app 번들 조립 → codesign (--install 로 설치·실행)
  test.sh              Xcode 없이 Swift Testing 실행 (`swift test` 단독으로는 모듈을 못 찾는다)
  install-host.sh      호스트 매니페스트 설치/제거
  check-host/          검사용 호스트(host.py)와 설치 스크립트
  probe/               가정 검증 스크립트
docs/PLAN.md
```

- 설치 위치: `~/Applications/ChromeProTab.app`, 릴레이는 번들 안 `Contents/MacOS/chromeprotab-host`. 호스트 매니페스트의 `path`가 이 절대 경로를 가리킨다.
- 제거: `install-host.sh --uninstall`이 매니페스트를 지우고, 앱 번들과 `~/Library/Application Support/ChromeProTab/`을 삭제하면 흔적이 남지 않는다.

## 12. 구조를 택한 이유 (다시 검토하지 않을 것)

| 제약 | 결과 |
|---|---|
| Chrome 창 하나는 프로필 하나에 묶인다 | 한 창에 여러 프로필 탭을 섞을 수 없다 |
| macOS는 다른 앱의 창을 내 창 안에 끼워 넣지 못한다 | 패널 + 창 위치 맞추기로 흉내 낸다 |
| 확장은 설치된 프로필의 탭만 볼 수 있다 | 프로필마다 확장을 설치하고 맥 앱이 모은다 |
| Chrome 136부터 기본 데이터 디렉터리에서는 `--remote-debugging-port`가 무시된다 | CDP로 실사용 프로필을 제어하지 않는다 |
| 자체 브라우저(Electron, WKWebView)는 기존 프로필의 로그인·확장·동기화를 못 쓴다 | 쓰지 않는다 |

## 13. 범위 밖

- Chrome 창 자체의 탭바를 숨기거나 덮는 것
- 로그인 상태를 유지한 채 탭을 다른 프로필로 옮기는 것
- Chrome 이외의 브라우저, Chrome Beta/Canary
- 배포, 공증, 자동 업데이트
- 시크릿 창·게스트 프로필 표시

## 14. 참고 자료

- 네이티브 메시징: https://developer.chrome.com/docs/extensions/develop/concepts/native-messaging
- 서비스 워커 수명: https://developer.chrome.com/docs/extensions/develop/concepts/service-workers/lifecycle
- `chrome.windows`: https://developer.chrome.com/docs/extensions/reference/api/windows
- `chrome.identity`: https://developer.chrome.com/docs/extensions/reference/api/identity
- manifest `key`: https://developer.chrome.com/docs/extensions/reference/manifest/key
- 원격 디버깅 스위치 변경(Chrome 136): https://developer.chrome.com/blog/remote-debugging-port
- Profilissimo: https://github.com/lectops/profilissimo
- Tab Switcher: https://github.com/nechemyaspitz/tab-switcher
- Chrome Profile Links: https://www.raycast.com/h-tadashi/chrome-profile-links
