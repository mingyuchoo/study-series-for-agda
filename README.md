# study-series-for-agda

[Agda](https://github.com/agda/agda)를 학습하며 만든 예제 프로젝트를 모은 저장소입니다.

## 프로젝트

| 분류 | 프로젝트 | 설명 |
| --- | --- | --- |
| CLI | [hello-world](CLI/hello-world/) | 표준 라이브러리의 `IO` 모듈로 "Hello, World!"를 출력합니다. |

## 시작하기

실행 스크립트가 의존성 설치부터 포맷팅, 린팅, 빌드, 테스트, 실행까지 순서대로 수행합니다.

Linux, macOS:

```sh
cd CLI/hello-world
./scripts/run.sh
```

Windows:

```powershell
cd CLI\hello-world
powershell -ExecutionPolicy Bypass -File scripts\run.ps1
```

스크립트는 없는 도구만 설치합니다. Agda는 2.8, agda-stdlib는 2.4를 사용합니다. 수동 설정과 `make` 명령은 [hello-world README](CLI/hello-world/README.md)를 참고하세요.
