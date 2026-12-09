<p align="center">
  <img src="docs/images/icon.png" width="128" height="128" alt="ChromeProTab 앱 아이콘">
</p>

<h1 align="center">ChromeProTab</h1>

<p align="center">여러 Chrome 프로필의 창과 탭을 화면 가장자리의 세로 패널 하나에 모아 보여 주는 macOS 메뉴바 앱입니다.</p>

Chrome은 프로필마다 창이 따로 뜨고, 다른 프로필의 탭을 보려면 창을 찾아 오가야 합니다. ChromeProTab은 모든 프로필의 탭을 **프로필 → 창 → 탭** 순서로 한곳에 보여 주고, 클릭 한 번으로 그 탭으로 전환합니다. Chrome 창들을 패널 옆 같은 자리에 겹쳐 두기 때문에, 탭을 바꾸면 창이 바뀌는 대신 내용만 바뀌는 것처럼 보입니다.

![왼쪽 패널에 프로필별로 묶인 탭 목록이 있고, 오른쪽에 Chrome 창이 패널 옆으로 맞춰져 있는 화면](docs/images/screenshot.png)

Chrome 자체는 건드리지 않습니다. 확장 프로그램을 설치하지 않으므로, 확장 설치가 정책으로 막힌 회사 관리 프로필에서도 동작합니다.

## 기능

- **통합 탭 목록**: 실행 중인 모든 프로필의 창과 탭을 한 패널에 보여 줍니다. 닫힌 프로필은 "열기" 항목으로 나옵니다.
- **클릭 전환**: 탭을 누르면 그 프로필의 창이 앞으로 오고 해당 탭이 활성화됩니다. 패널을 눌러도 Chrome의 입력 포커스는 유지됩니다.
- **즉시 반영**: 탭 전환, 창 열기·닫기 같은 변화를 창 이벤트로 받아 약 0.1초 안에 반영합니다. 뒤쪽 탭의 변화는 3초 주기로 따라갑니다.
- **창 정렬**: Chrome 창들을 패널 옆 같은 위치·크기로 맞춥니다. 직접 옮긴 창은 그대로 두며, 원하면 다시 정렬할 수 있습니다.
- **프로필 구분**: 프로필마다 색을 정하고 별칭을 붙일 수 있습니다. 지금 앞에 있는 창의 프로필 색이 패널 가장자리에 은은하게 표시됩니다.
- **파비콘**: 사이트의 아이콘을 보여 주고, 받지 못하면 글자 아이콘으로 대신합니다.
- **시크릿 창**: 제목과 주소는 읽지 않고 창 개수와 탭 개수만 표시합니다.
- **탭 닫기, 프로필 숨기기, 로그인 시 실행**
- **Chrome이 앞일 때만 표시**: 다른 앱으로 넘어가면 패널이 숨습니다. 듀얼 모니터에서 다른 화면의 앱이 포커스를 가져가도, Chrome이 보이는 화면의 패널은 유지됩니다.
- **Stage Manager 지원**: Stage Manager가 켜져 있어도 패널이 화면 끝, 앱 목록 위에 뜹니다.

## 요구 사항

- macOS 13 이상 (macOS 27.2, Apple Silicon에서 개발·확인)
- Google Chrome (Chrome 158에서 확인)
- Swift 6 툴체인 — Xcode 또는 Command Line Tools (`xcode-select --install`)

## 설치

배포용 빌드는 없습니다. 소스에서 빌드합니다.

```sh
git clone https://github.com/GJAlter/ChromeProTab.git
cd ChromeProTab
./scripts/build-app.sh --install
```

`~/Applications/ChromeProTab.app`에 설치하고 바로 실행합니다. Dock 아이콘 없이 메뉴바에 아이콘이 생깁니다. `--install` 없이 실행하면 `build/ChromeProTab.app`만 만듭니다.

### 권한

처음 실행하면 두 가지 권한이 필요합니다.

| 권한 | 용도 | 허용 방법 |
|---|---|---|
| 자동화 (Google Chrome) | 창·탭 목록 읽기, 탭 전환, 창 위치 맞추기, 탭 닫기 | Chrome을 앞으로 가져오면 뜨는 요청 창에서 허용 |
| 손쉬운 사용 | 창 제목에서 프로필 이름 읽기, 창 이벤트 받기, 닫힌 프로필 열기 | 패널 위쪽의 주황색 안내 줄을 누르거나, 시스템 설정 → 개인정보 보호 및 보안 → 손쉬운 사용에서 켜기 |

### 코드 서명

권한 승인은 앱의 서명에 묶입니다. 기본값인 임시(ad-hoc) 서명으로 빌드하면 **다시 빌드할 때마다 두 권한을 다시 허용해야 합니다.** 로컬 서명 인증서가 있으면 빌드 스크립트가 그것으로 서명해 승인이 유지됩니다.

```sh
# 키체인에 "ChromeProTab Local Signing" 이름의 코드 서명 인증서가 있으면 자동으로 사용
./scripts/build-app.sh --install

# 다른 인증서를 쓰려면
CODESIGN_IDENTITY="인증서 이름" ./scripts/build-app.sh --install
```

자체 서명 인증서는 키체인 접근 → 인증서 지원 → 인증서 생성에서 "코드 서명" 유형으로 만들 수 있습니다.

## 사용법

- **탭 클릭**: 그 탭으로 전환합니다.
- **탭에 마우스 올리기**: 오른쪽에 ✕가 나오며, 누르면 탭을 닫습니다.
- **프로필 이름 클릭**: 접기·펴기. 닫힌 프로필이면 그 프로필을 엽니다.
- **프로필 이름 우클릭**: 이름 바꾸기(별칭), 색 바꾸기, 숨기기
- **패널 크기**: 아래쪽 가운데 막대를 끌면 높이가, Chrome 쪽 가장자리를 끌면 폭이 바뀝니다.
- **패널 위치**: 화면의 가까운 쪽 가장자리에 붙습니다. 처음 실행하면 Chrome 창이 있는 디스플레이의 왼쪽에 뜹니다.

메뉴바 아이콘에서 다음을 설정합니다.

- 패널 사용
- Chrome 창을 패널 옆에 정렬 / 직접 옮긴 창도 다시 끌어오기 / 옮긴 창 지금 다시 정렬
- 숨긴 프로필 다시 표시
- 메뉴바 아이콘에 색 표시 (끄면 macOS 기본 단색 아이콘)
- 로그인 시 실행
- 권한 상태 확인

## 동작 방식

```
Google Chrome (프로세스 1개, 모든 프로필)
   ├─ Apple Event ─────── 창·탭 목록, 탭 전환, 창 위치 (자동화 권한)
   └─ 손쉬운 사용 API ─── 창 제목 끝의 프로필 이름, 창 이벤트 (손쉬운 사용 권한)
             │
             ▼
   ChromeProTab.app (메뉴바 상주, 테두리 없는 NSPanel)
```

- Chrome은 프로필이 달라도 프로세스가 하나라서, Apple Event로 모든 프로필의 창과 탭을 한 번에 읽습니다.
- Apple Event에는 프로필 정보가 없습니다. 대신 손쉬운 사용 API로 보이는 창 제목 끝에 Chrome이 프로필 이름을 붙이므로(`<탭 제목> - Chrome - <프로필 이름>`), 이것으로 창의 프로필을 정합니다. 프로필 목록은 Chrome의 "프로필" 메뉴에서 읽습니다.
- 제목·주소·위치가 모두 같은 창(예: 프로필마다 겹쳐 둔 "새 탭" 창)은 구분할 단서가 없어서, 그 창만 1px 옮겼다가 바로 되돌려 짝을 찾습니다.
- 다른 Space에 있는 창도 찾기 위해 비공개 API 두 개(`_AXUIElementGetWindow`, `_AXUIElementCreateWithRemoteToken`)를 씁니다. 없으면 현재 Space의 창만 프로필을 구분합니다.

설계 배경, 검토한 대안, 실험 결과는 [`docs/PLAN.md`](docs/PLAN.md)에 있습니다.

## 개인정보와 보안

- **탭 정보는 저장하지 않습니다.** 탭 제목과 주소는 메모리에만 두고, 디스크나 로그에 쓰지 않습니다. 디스크에는 패널 위치·크기, 프로필 별칭·색, 숨긴 프로필, 창–프로필 대응(창 ID와 프로필 이름)만 저장합니다.
- **네트워크는 파비콘에만 씁니다.**
  - 탭이 열려 있는 사이트 자신에게만 요청하고, 제3자 서비스는 쓰지 않습니다.
  - 탭의 실제 주소(경로·쿼리)는 보내지 않습니다. 사이트 첫 페이지(`/`)의 아이콘 태그와 `/favicon.ico`만 요청합니다.
  - 쿠키·인증 정보·디스크 캐시를 쓰지 않고, 사이트마다 한 번만 요청합니다.
  - http 페이지, localhost, 사설 IP, 점 없는 호스트명에는 요청하지 않습니다.
- **시크릿 창**의 제목과 주소는 읽자마자 버리고 개수만 셉니다.
- **스크립트 실행 없음**: AppleScript 소스를 조립하지 않고 Apple Event를 직접 보내며, Chrome의 "Apple Events의 JavaScript 허용"은 쓰지 않습니다.
- **서드파티 의존성 없음**: Swift 표준 라이브러리와 AppKit만 씁니다.

## 알려진 제한

- **로그인이 필요한 사이트의 파비콘**은 대부분 받지 못하고 글자 아이콘으로 나옵니다. 쿠키를 보내지 않기 때문입니다. `chrome://` 페이지도 글자 아이콘입니다.
- **프로필 이름이 같으면** 창의 프로필을 구분할 수 없습니다. Chrome에서 프로필 이름을 바꾸면 별칭·색을 다시 지정해야 합니다.
- **Chrome 업데이트로 창 제목 형식이 바뀌면** 프로필 구분이 깨질 수 있습니다. 이때는 "프로필 미상"으로 묶이지만 목록과 전환은 계속 동작합니다.
- 뒤쪽 탭의 변화(뒤에서 열린 탭, 비활성 탭의 제목 변경)는 최대 3초 늦게 반영됩니다.
- 패널은 화면 가장자리에만 붙고, 세로 위치를 옮길 손잡이는 없습니다.
- Chrome 이외의 브라우저, Chrome Beta·Canary는 지원하지 않습니다.

## 개발

```sh
swift build                # 디버그 빌드
./scripts/test.sh          # 단위 테스트 (Swift Testing)
./scripts/build-app.sh     # 앱 번들 조립·서명 → build/ChromeProTab.app
swift scripts/make-icon.swift  # 앱 아이콘(Resources/AppIcon.icns)과 README 아이콘 이미지 다시 만들기
```

`./scripts/test.sh`는 Xcode 없이 Command Line Tools만 있을 때도 Swift Testing을 찾도록 경로를 지정합니다. Xcode가 있으면 `swift test`로도 됩니다.

### 디버깅

```sh
# 알림, 창 이동, 패널 위치 변화를 시각과 함께 표준 오류로 출력 (탭 제목·주소는 출력하지 않음)
CHROMEPROTAB_TRACE=1 build/ChromeProTab.app/Contents/MacOS/ChromeProTab

# Chrome이 앞에 없어도 패널을 띄움
build/ChromeProTab.app/Contents/MacOS/ChromeProTab --always-visible
```

확인용 명령은 실제 Chrome을 대상으로 합니다. 일부는 Chrome 창을 움직이므로 주의하세요.

| 옵션 | 하는 일 | Chrome에 미치는 영향 |
|---|---|---|
| `--dump` | 수집 결과 요약과 소요 시간 | 구분 안 되는 창을 1px 옮겼다 되돌릴 수 있음 |
| `--watch` | 창 이벤트로 반영되기까지 걸린 시간 측정 | 뒤에 있는 창의 활성 탭을 잠깐 바꿨다 되돌림 |
| `--bounds-test` | 창 위치 설정이 정확히 적용되는지 확인 | 뒤에 있는 창을 1px 옮겼다 되돌림 |
| `--close-test` | 탭 닫기가 지정한 탭만 닫는지 확인 | 빈 탭을 하나 만들었다 닫음 |
| `--favicons` | 사이트별 파비콘을 어디서 받았는지 집계 | 없음 (사이트에 파비콘 요청을 보냄) |

`swift build`로 만든 `.build/debug/ChromeProTab`은 앱 번들과 설정 저장소가 달라서, 실행하면 Chrome 창을 다른 배치로 옮길 수 있습니다. 실제 동작 확인은 `build/ChromeProTab.app`으로 하세요.

### 가정 검증 스크립트

```sh
scripts/probe/run.sh      # 프로필 여러 개의 창을 띄운 상태에서, 창 제목으로 프로필이 구분되는지 확인
```

### 구조

```
Sources/
  ChromeProTabCore/   순수 로직: 창–프로필 대응, 창 정렬 판단, 패널 행 구성, 파비콘 대상·아이콘 태그 해석
  ChromeProTab/       앱: 패널 UI, Apple Event·손쉬운 사용 수집, 창 이벤트, 파비콘 받기
Tests/ChromeProTabCoreTests/
Resources/AppIcon.icns  앱 아이콘 (scripts/make-icon.swift 로 생성)
scripts/              빌드·테스트·검증 스크립트
docs/PLAN.md          설계 문서
```

## 제거

```sh
pkill -x ChromeProTab
rm -rf ~/Applications/ChromeProTab.app
defaults delete local.chromeprotab
tccutil reset All local.chromeprotab
```

메뉴바에서 "로그인 시 실행"을 켰다면 지우기 전에 꺼 주세요.

## 라이선스

[MIT](LICENSE)
