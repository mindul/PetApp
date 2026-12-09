#!/bin/zsh
# 왕감자.app 을 빌드한다.
#   ./build.sh          빌드만
#   ./build.sh run      빌드 후 build/ 에서 바로 실행 (개발용)
#   ./build.sh install  ~/Applications 에 설치 후 실행 (로그인 시 자동 실행용)
set -euo pipefail
cd "$(dirname "$0")"

APP="build/왕감자.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS"
cp Info.plist "$APP/Contents/Info.plist"

# 툴체인 기본 대상이 현재 OS보다 높을 수 있어 최소 버전을 명시한다 (Info.plist 와 맞춤)
swiftc -O -target "$(uname -m)-apple-macos13.0" -o "$APP/Contents/MacOS/Ttangkong" Sources/*.swift

codesign --force --sign - "$APP" >/dev/null 2>&1 || true
echo "빌드 완료: $APP"

case "${1:-}" in
  run)
    pkill -x Ttangkong 2>/dev/null || true
    open "$APP"
    ;;
  install)
    # 로그인 항목은 앱 위치를 기억하므로 고정된 곳에 설치해서 실행한다
    DEST="$HOME/Applications/왕감자.app"
    pkill -x Ttangkong 2>/dev/null || true
    mkdir -p "$HOME/Applications"
    rm -rf "$DEST"
    cp -R "$APP" "$DEST"
    echo "설치 완료: $DEST"
    open "$DEST"
    ;;
esac
