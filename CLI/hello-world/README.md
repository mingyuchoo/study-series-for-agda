# hello-world

"Hello, World!"를 출력하는 Agda 프로젝트입니다. Agda 표준 라이브러리(agda-stdlib)의 `IO` 모듈을 사용합니다.

필요 도구: Agda 2.8, GHC, agda-stdlib 2.4

## 한 번에 실행

의존성 설치, 포맷팅, 린팅, 빌드, 테스트, 실행을 순서대로 수행합니다. 없는 도구만 설치하며, 한 단계라도 실패하면 중단합니다.

```sh
./scripts/run.sh                                          # Linux, macOS
powershell -ExecutionPolicy Bypass -File scripts\run.ps1  # Windows
```

## 표준 라이브러리 수동 설정 (최초 1회)

```sh
git clone --depth 1 --branch v2.4 https://github.com/agda/agda-stdlib.git \
  ~/.local/share/agda/agda-stdlib-2.4
mkdir -p "$(agda --print-agda-app-dir)"
echo ~/.local/share/agda/agda-stdlib-2.4/standard-library.agda-lib \
  >> "$(agda --print-agda-app-dir)/libraries"
```

## 사용법

```sh
make run    # 컴파일 후 실행
make check  # 타입 검사만
make clean  # 빌드 결과물 삭제
```
