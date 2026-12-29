# Mac Manager

<details>
<summary>한국어 · Languages (21)</summary>

[简体中文](README.md) · [English](README.en.md) · [繁體中文](README.zh-Hant.md) · [日本語](README.ja.md) · **한국어** · [Deutsch](README.de.md) · [Español](README.es.md) · [Français](README.fr.md) · [Italiano](README.it.md) · [Português (Brasil)](README.pt-BR.md) · [Русский](README.ru.md) · [Türkçe](README.tr.md) · [فارسی](README.fa.md) · [العربية](README.ar.md) · [हिन्दी](README.hi.md) · [Bahasa Indonesia](README.id.md) · [Nederlands](README.nl.md) · [Polski](README.pl.md) · [Svenska](README.sv.md) · [ไทย](README.th.md) · [Tiếng Việt](README.vi.md)

</details>

[3.0.0](https://github.com/wenkesong-li/MacManager/releases/tag/v3.0.0) · [DMG · Apple Silicon](https://github.com/wenkesong-li/MacManager/releases/download/v3.0.0/MacManager-3.0.0.dmg) · macOS 14+ · Swift 6 · [배포 버전](https://github.com/wenkesong-li/MacManager/releases) · [중국어 그림 가이드](docs/USER_GUIDE.zh-CN.md)

개발자 [文可颂](https://github.com/wenkesong-li) · [개발자 저장소](https://github.com/wenkesong-li?tab=repositories) · [프로젝트 저장소](https://github.com/wenkesong-li/MacManager)

메뉴 막대에서 디스크 여유 공간을 확인하고 로컬 서비스를 시작하세요. 기본 윈도우에서는 개발 도구 버전을 비교하고 프로젝트별로 빌드 결과물을 정리할 수 있습니다.

![디스크 여유 공간과 CPU 및 메모리 사용량](assets/locales/ko.jpg)

## 처음 시작하기

> 이 패키지는 로컬에서 서명했으며 Apple 공증을 받지 않았습니다.

1. 이 가이드는 소스 버전 3.0.0을 기준으로 합니다. 버전, 지원 아키텍처와 서명 안내를 확인한 후 **Mac Manager.app**을 응용 프로그램 폴더로 드래그하세요.
2. 메뉴 막대의 [**M**](assets/menu_bar.png)을 클릭하면 시스템 상태와 즐겨찾기가, 두 번 클릭하면 기본 윈도우가, 우클릭하면 도구 메뉴가 열립니다.
3. 도구 목록에서 항목을 숨기거나 순서를 바꾸세요. 설정에서 세 가지 테마와 단축키를 선택하고 필요한 기능에만 권한을 허용하세요.

**앱에서 업데이트**　DMG로 1.38.28을 설치했다면 **설정 → 정보 및 업데이트 → 업데이트 확인**을 선택하세요. Mac Manager는 가능한 경우 변경된 부분만 다운로드하고 필요한 경우 전체 패키지를 받습니다. 설치 전에 서명을 확인합니다.

## 작업 공간 맞춤 설정

- M 패널의 팔레트에서 테마와 밝게, 어둡게 또는 시스템 모드를 선택합니다. 기본적으로 Mac의 선호 언어 순서를 따르며 설정에서 21개 언어 중 하나를 지정할 수 있습니다. 일부 세부 정보는 영어로 표시됩니다.
- 디스크를 클릭하면 저장 공간을 확인할 수 있습니다. CPU나 메모리를 클릭하면 사용량순으로 프로세스가 표시됩니다. 홈에서 바꾼 이름은 M 패널에도 반영됩니다.
- 최근 14일간 3번 이상 연 도구를 최대 3개까지 추천합니다. 오른쪽 클릭으로 추천을 제외할 수 있습니다. 추천을 끄면 로컬 사용 횟수는 삭제되고 고정한 도구는 유지됩니다.

<img src="assets/tray-theme.png" width="340" alt="작업 공간 맞춤 설정">

## 기능 찾기

| 영역 | 할 수 있는 일 |
| --- | --- |
| **정리** | 캐시, 로그, 휴지통과 악성 소프트웨어 검사 결과를 검토합니다. 성능 화면에서 프로세스와 로그인 항목을 확인합니다. |
| **앱 및 개인 정보 보호** | 삭제할 앱과 확장 프로그램을 검토하고 업데이트 및 앱 권한을 확인합니다. |
| **파일** | 중복 파일과 대용량 파일을 찾고, 폴더를 나란히 보거나 압축 파일과 Finder 우클릭 메뉴를 관리합니다. |
| **일상 도구** | [영역을 지정](assets/capture.png)해 주석 추가, 문자 인식, 번역, 녹화를 할 수 있습니다. [이미지 자르기와 회전](assets/viewer.png), 클립보드 기록 검색도 지원합니다. |
| **잠자기 방지** | [타이머를 설정](assets/awake.png)합니다. 덮개를 닫고 계속 실행하려면 전원을 연결하고 보조 프로그램을 승인해야 합니다. |

## 로컬 개발 환경

**Developer → Environments → Quick scan**을 여세요. 누락된 도구가 있으면 설치 폴더를 추가하고, 시작하기 전에 버전과 실행 파일 경로를 확인하세요.

![검색된 서비스의 버전과 실행 상태](assets/environment.png)

- 호환되는 MySQL, Redis, Nginx, MinIO, Nacos를 [시작하거나 재시작](assets/service-start.png)하세요. 로그인할 때 앱이나 독립 서비스를 실행하려면 먼저 Mac Manager의 자동 실행을 켜세요.
- [포트를 변경](assets/service-ports.png)하기 전에 관리 중인 서비스를 중지하세요. 암호 옵션은 서비스에 따라 다릅니다. 구성 변경 후 자동 실행 설정을 다시 확인하세요.
- [버전 목록](assets/versions.png)에서 설치된 JDK, Node.js, Python과 공식 버전을 비교하고 지원하는 버전을 설치하세요. 기본 버전 변경은 새 터미널에만 적용됩니다.
- Homebrew로 패키지를 설치하거나 로컬 Docker로 지원하는 MySQL, PostgreSQL, Redis 컨테이너를 배포하세요.
- Skill 일괄 업데이트 전에 출처를 확인하세요. [AI 캐시 및 빌드](assets/ai-builds.png)에서 프로젝트와 버전별로 이전 결과물을 살펴보고 휴지통으로 옮기기 전에 Finder에서 확인하세요.

> Mac Manager를 종료하면 앱이 직접 시작한 독립 서비스도 중지됩니다. Homebrew 서비스는 자체 설정을 따릅니다. 영구 삭제 전에 빌드를 중지하고 중요한 파일을 백업하세요.

## 소스에서 빌드

Apple Silicon Mac에서 Git, Swift 6, Python 3을 준비하세요. DMG를 만들려면 `--app-only`를 빼세요. 서명된 업데이트에는 [추가 설정](docs/IN_APP_UPDATES.md)이 필요합니다.

```bash
git clone https://github.com/wenkesong-li/MacManager.git
cd MacManager
BUILD_ARCHS="--arch arm64" bash scripts/build-dmg.sh --app-only
open ".build/dmg/Mac Manager.app"
```

<details>
<summary>텔레메트리 없음을 직접 확인하기</summary>

버전 조회와 패키지 설치 과정에서 배포 서버에 접속할 수 있습니다. 아래 명령은 설치된 앱 번들을 검사합니다.

업데이트를 확인하거나 Skill을 검색할 때 배포 서버에 연결할 수 있습니다. MinIO와 Nacos를 시작한 뒤에는 로컬 루프백 주소로 응답을 확인합니다.

MalwareBazaar 탐지 데이터 다운로드는 선택 사항입니다. 서명된 파일의 해시가 탐지 데이터와 일치하면 macOS가 OCSP를 통해 Apple에 서명 인증서가 폐기되었는지 문의할 수 있습니다.

앱을 연 상태에서 다음 명령을 실행하면 앱 번들에 속한 프로세스의 현재 네트워크 연결을 확인할 수 있습니다. 이미 종료된 연결은 표시되지 않습니다.

```bash
(
  app=$(cd "/Applications/Mac Manager.app" && pwd -P) || exit 1
  pids=$(ps -ww -axo pid=,comm= | awk -v prefix="$app/" '
    { pid=$1; sub(/^[[:space:]]*[0-9]+[[:space:]]+/, "")
      if (index($0, prefix) == 1) print pid }' | paste -sd, -)
  if [ -n "$pids" ]; then
    ps -p "$pids" -o pid=,comm=
    lsof -nP -a -p "$pids" -i
  else
    echo "실행 중인 Mac Manager 프로세스가 없습니다."
  fi
)
```

저장소 최상위 폴더에서 다음 명령을 실행하면 앱과 업데이트 구성 요소(`Sparkle.framework`, `Autoupdate`, `Updater.app`, `Downloader.xpc`, `Installer.xpc`)에 포함된 네트워크 API 및 URL을 확인할 수 있습니다.

```bash
bash scripts/check-network-surface.sh "/Applications/Mac Manager.app"
```

</details>

## 이용 조건

Mac Manager 3.0에서 새롭게 제공하는 독창적인 콘텐츠는 비상업적 용도로만 사용할 수 있습니다. 제3자 코드와 기존 코드에는 원래 라이선스가 계속 적용됩니다. [LICENSE](LICENSE) · [개인정보 보호 및 보안](SECURITY.md)
