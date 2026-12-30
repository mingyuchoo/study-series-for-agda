#!/usr/bin/env bash
#
# 의존성 설치 → 포맷팅 → 린팅 → 빌드 → 테스트 → 실행을 순서대로 수행합니다.
# 한 단계라도 실패하면 즉시 중단합니다. (Windows에서는 scripts/run.ps1 사용)
#
# 사용법: ./scripts/run.sh
set -euo pipefail

AGDA_SERIES=2.8
AGDA_VERSION=2.8.0.2
GHC_VERSION=9.10.3
STDLIB_VERSION=2.4
FIX_WHITESPACE_VERSION=0.1
EXPECTED_OUTPUT='Hello, World!'

ROOT=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
GHCUP_BIN="${GHCUP_INSTALL_BASE_PREFIX:-$HOME}/.ghcup/bin"
CABAL_BIN="${CABAL_DIR:-$HOME/.cabal}/bin"
STDLIB_DIR="${XDG_DATA_HOME:-$HOME/.local/share}/agda/agda-stdlib-$STDLIB_VERSION"

# 이미 PATH에 있는 도구를 우선하고, 새로 설치한 도구는 뒤에서 찾습니다.
export PATH="$PATH:$GHCUP_BIN:$CABAL_BIN"

AGDA=agda
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

step() { printf '\n==> %s\n' "$*"; }
die() { printf '오류: %s\n' "$*" >&2; exit 1; }
have() { command -v "$1" >/dev/null 2>&1; }

ensure_ghcup() {
  have ghcup && return
  have curl || die 'ghcup 설치에 curl이 필요합니다.'
  echo 'ghcup 설치 중...'
  curl --proto '=https' --tlsv1.2 -fsSL https://get-ghcup.haskell.org -o "$TMP/ghcup.sh"
  BOOTSTRAP_HASKELL_NONINTERACTIVE=1 BOOTSTRAP_HASKELL_MINIMAL=1 sh "$TMP/ghcup.sh"
  have ghcup || die 'ghcup을 설치했지만 찾을 수 없습니다.'
}

ensure_haskell() {
  if ! have ghc; then
    ensure_ghcup
    ghcup install ghc "$GHC_VERSION" --set
  fi
  if ! have cabal; then
    ensure_ghcup
    ghcup install cabal recommended --set
  fi
}

ensure_agda() {
  if have agda; then
    case "$(agda --numeric-version)" in
      "$AGDA_SERIES" | "$AGDA_SERIES".*) return ;;
    esac
  fi
  # 다른 버전의 agda가 이미 있으면 기본값을 바꾸지 않고 전체 경로로 사용합니다.
  ensure_ghcup
  if ! ghcup whereis agda "$AGDA_VERSION" >/dev/null 2>&1; then
    ghcup config add-release-channel 3rdparty
    ghcup install agda "$AGDA_VERSION" --no-set
  fi
  AGDA=$(ghcup whereis agda "$AGDA_VERSION")
}

# 빈 모듈을 검사해 Agda가 표준 라이브러리를 찾을 수 있는지 확인합니다.
stdlib_registered() {
  echo 'module Probe where' >"$TMP/Probe.agda"
  (cd "$TMP" && "$AGDA" -i . -l "standard-library-$STDLIB_VERSION" Probe.agda)
}

ensure_stdlib() {
  stdlib_registered >/dev/null 2>&1 && return
  local lib="$STDLIB_DIR/standard-library.agda-lib" app_dir libraries
  if [ ! -f "$lib" ]; then
    have git || die 'agda-stdlib 설치에 git이 필요합니다.'
    git -c advice.detachedHead=false clone --quiet --depth 1 --branch "v$STDLIB_VERSION" \
      https://github.com/agda/agda-stdlib.git "$STDLIB_DIR"
  fi
  app_dir=$("$AGDA" --print-agda-app-dir)
  libraries="$app_dir/libraries"
  mkdir -p "$app_dir"
  if ! grep -qxF "$lib" "$libraries" 2>/dev/null; then
    # 마지막 줄에 개행이 없으면 기존 항목과 붙지 않도록 개행을 먼저 추가합니다.
    if [ -s "$libraries" ] && [ -n "$(tail -c 1 "$libraries")" ]; then
      echo >>"$libraries"
    fi
    echo "$lib" >>"$libraries"
  fi
  stdlib_registered || die "agda-stdlib $STDLIB_VERSION 설정에 실패했습니다."
}

ensure_formatter() {
  have fix-whitespace && return
  echo 'fix-whitespace 설치 중... (처음 한 번만, 몇 분 걸릴 수 있습니다)'
  local package="fix-whitespace-$FIX_WHITESPACE_VERSION"
  cabal info "$package" >/dev/null 2>&1 || cabal update
  (cd "$TMP" && cabal install "$package" --installdir="$CABAL_BIN" \
    --install-method=copy --overwrite-policy=always)
}

cd "$ROOT"

step '1/6 의존성 설치'
ensure_haskell
ensure_agda
ensure_stdlib
ensure_formatter
"$AGDA" --version | head -n 1
ghc --version

sources=()
while IFS= read -r -d '' file; do
  sources+=("$file")
done < <(find src -name '*.agda' -print0)
[ "${#sources[@]}" -gt 0 ] || die 'src에 .agda 파일이 없습니다.'

step '2/6 포맷팅'
fix-whitespace "${sources[@]}"

step '3/6 린팅 (모든 경고를 오류로 처리)'
for file in "${sources[@]}"; do
  echo "$file"
  "$AGDA" -W error "$file"
done

step '4/6 빌드'
"$AGDA" --compile --compile-dir=build src/Main.agda

step '5/6 테스트'
actual=$(./build/Main)
[ "$actual" = "$EXPECTED_OUTPUT" ] ||
  die "출력이 다릅니다. 기대: '$EXPECTED_OUTPUT', 실제: '$actual'"
echo '통과: 프로그램 출력이 기대값과 같습니다.'

step '6/6 실행'
./build/Main
