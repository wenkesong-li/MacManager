<p align="center"><img src="assets/app_icon.png" alt="" width="100"></p>
<h1 align="center">Mac Manager</h1>

<p align="center"><a href="README.md">简体中文</a> · <a href="README.en.md">English</a> · <a href="https://github.com/wenkesong-li/MacManager/releases/latest">GitHub Releases</a></p>

Mac Manager는 macOS 메뉴 막대에서 시스템과 개발 환경을 관리하는 앱입니다. **M**을 클릭하면 CPU와 메모리 사용량, 디스크 여유 공간이 표시됩니다. 이중 클릭하면 메인 창이 열리고, 오른쪽 클릭하면 도구 목록이 열립니다.

![예시 데이터가 표시된 Mac Manager 홈 화면](assets/demo.png)

## 설치

Apple Silicon을 탑재하고 macOS 14 이상이 설치된 Mac에서 [DMG](https://github.com/wenkesong-li/MacManager/releases/latest)를 엽니다. **Mac Manager**를 응용 프로그램 폴더로 드래그합니다. 화면 캡처를 위한 화면 기록 권한 등은 해당 기능을 사용할 때 허용하세요.

배포판 1.38.22에는 로컬 서명이 적용되어 있으며 Apple 공증을 받지 않았습니다. macOS에서 실행을 차단할 수 있으니 설치 전에 릴리스 노트를 확인하세요.

## 자주 쓰는 기능

- **저장 공간 정리** — 스캔 결과에서 파일 경로와 크기를 확인하고 휴지통으로 옮길 항목을 선택합니다.
- **화면 캡처 및 기록** — 영역을 지정한 뒤 주석을 달거나 텍스트를 추출하거나 동영상 녹화로 전환합니다. 이미지 파일을 남기고 싶지 않다면 클립보드 복사를 켜고 파일 저장을 끄세요.
- **작업 도구** — 자주 쓰는 기능을 고정하고, 클립보드 기록을 켜거나 작업 중 잠자기를 방지할 수 있습니다. 파일 관리자에서는 여러 폴더를 나란히 열고 파일을 압축하거나 압축을 풀 수 있습니다.

## 로컬 서비스 관리

**Developer Tools → Environment Control**에서 빠른 스캔을 실행하고 설치 경로를 확인하세요. MySQL, Redis, Nginx를 관리할 수 있습니다. 소스 버전 **1.38.23**에서는 MinIO와 Nacos 3.3.1을 직접 실행할 수 있습니다. Nacos에는 Oracle JDK 17을 사용합니다. 배포판 1.38.22의 DMG에는 두 서비스의 직접 실행 기능이 포함되지 않았습니다.

![예시 환경의 로컬 서비스 목록과 로그인 시 자동 실행 설정](assets/environment.png)

로그인할 때 서비스를 자동으로 시작하려면 Mac Manager도 로그인 시 열리도록 설정하세요. 독립 실행형 서비스는 Mac Manager에서 실행한 경우에만 앱에서 중지하거나 재시동할 수 있습니다. 다른 탭에서는 여러 Skill을 한꺼번에 업데이트하고 그룹별로 최신 빌드를 남겨 둔 채 이전 빌드를 정리할 수 있습니다.

## 텔레메트리 없음을 직접 확인하기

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

---

[개인정보 보호 및 보안](SECURITY.md) · [BSD-3-Clause](LICENSE)
