# 맥쿨 (MacCool)

CPU·GPU의 온도와 사용량에 맞춰 맥의 팬을 조절하는 메뉴 막대 앱입니다. 끄면 macOS의 순정 팬 동작으로 돌아갑니다.

<img src="docs/menubar.png" alt="메뉴 막대에 표시된 CPU·GPU 온도와 팬 속도 게이지" width="220">

<img src="docs/widget.png" alt="메뉴 막대에서 여는 위젯" width="340">

- CPU·GPU와 코어별 온도, 사용량을 보여 줍니다.
- 팬이 두 개면 CPU 팬은 CPU, GPU 팬은 GPU를 따라 따로 돕니다.
- 세기를 고르거나(조용하게·균형·시원하게·직접 설정) 속도를 직접 정할 수 있습니다.
- 메뉴 막대에 무엇을 표시할지 고를 수 있습니다.

## 필요한 것

- Apple 칩 맥, macOS 14 이상
- 팬 조절은 팬이 있는 맥에서만 됩니다.

| 맥 | 상태 |
|---|---|
| M2 Pro 맥북 프로 16 (Mac14,10) | 확인함 |
| 다른 M1·M2 맥 | 확인하지 못함 |
| M3 이후 맥 | 확인하지 못함. 온도만 보이고 팬 조절은 안 될 수 있음 |
| Intel 맥 | 지원하지 않음 |

다른 맥에서 써 보셨다면 되는지 안 되는지 [이슈](https://github.com/neev-c5g/maccool/issues)로 알려 주세요.

## 설치

1. [최신 버전](https://github.com/neev-c5g/maccool/releases/latest)에서 `MacCool-버전.dmg`를 내려받아 엽니다.
2. MacCool을 Applications(응용 프로그램) 폴더로 끌어다 놓습니다.
3. 응용 프로그램 폴더에서 맥쿨을 엽니다. 확인할 수 없는 앱이라는 경고가 나오면 창을 닫습니다.
4. **시스템 설정 > 개인정보 보호 및 보안**을 열고, 아래로 내려 맥쿨 옆의 **그래도 열기**를 누릅니다.
5. 맥쿨에서 팬 조절을 켜고 관리자 암호를 넣어 팬 도우미를 설치합니다. 처음 한 번만 하면 됩니다.

경고가 나오는 이유는 맥쿨이 Apple의 공증을 받지 않은 개인 개발 앱이기 때문입니다. 꺼려지면 아래 방법으로 소스에서 직접 빌드하세요.

**업데이트:** 맥쿨을 종료하고 새 버전으로 덮어씁니다. 설정은 그대로 남습니다.

**삭제:** 설정에서 ‘로그인할 때 맥쿨 열기’를 끄고 팬 도우미를 제거한 다음, 맥쿨을 종료하고 휴지통에 버립니다.

> 팬 속도를 직접 바꾸는 앱입니다. 아래 안전장치가 있지만, 사용에 따른 책임은 사용자에게 있습니다.

## 팬을 정하는 방법

- CPU 팬(왼쪽)은 CPU(전체 코어의 평균 온도와 사용량), GPU 팬(오른쪽)은 GPU(온도와 사용량)를 따릅니다. 팬이 하나인 맥은 둘 중 더 센 요구를 따릅니다.
- 한쪽 팬만 돌 이유가 있으면 다른 팬은 최저 속도로 돕니다.
- 빨리 올리고 천천히 내립니다. 짧은 사용량 급증은 무시합니다.
- 충분히 식으면 팬을 macOS에 돌려줘서, 순정처럼 팬이 멈출 수 있습니다.
- 코어 하나라도 95°C를 넘으면 수동 모드에서도 모든 팬을 최대 속도로 돌립니다.

## 안전장치

- 도우미는 팬마다 정해진 최소~최대 RPM 안의 값만 씁니다.
- 앱이 종료되거나 멈추면(8초 동안 요청 없음) 도우미가 팬을 macOS에 돌려줍니다. 잠자기 전에도 돌려줍니다.
- 온도를 읽지 못하면 macOS에 맡깁니다.

## 알아 둘 점

- 코어별 온도는 M2 계열에서만 나옵니다. 다른 칩에서는 CPU 센서 전체의 평균을 씁니다.
- 코어별 온도 센서의 번호는 Stats 앱과 같은 순서입니다. Apple이 공개한 대응표는 없어서, 같은 번호의 사용량과 온도가 정확히 같은 코어인지는 보장할 수 없습니다.
- macOS는 GPU 사용량을 전체 값으로만 알려 줍니다.
- Stats나 Macs Fan Control의 팬 조절은 꺼 두세요. 함께 켜면 서로 덮어씁니다.

## 직접 빌드하기

```sh
scripts/build-app.sh            # build/MacCool.app
scripts/build-app.sh --install  # /Applications에도 복사
scripts/release.sh              # 배포용 dmg
scripts/test.sh                 # 테스트 (실제 팬은 건드리지 않음)
```

Xcode 없이 Command Line Tools만으로 빌드됩니다. macOS 27 SDK의 SwiftUI는 Xcode가 있어야 빌드되므로, Xcode가 없으면 macOS 26 SDK를 씁니다(`scripts/env.sh`).

## 구조

| 위치 | 하는 일 |
|---|---|
| `Sources/CSMC` | AppleSMC 드라이버 호출 |
| `Sources/MacCoolCore` | 센서 읽기(`SystemSampler`), 팬 세기 결정(`FanController`), 팬 쓰기(`FanDriver`) |
| `Sources/MacCoolHelper` | 팬 속도를 쓰는 루트 권한 도우미 |
| `Sources/MacCool` | 메뉴 막대 위젯과 앱 화면 |

도우미를 고치면 `HelperInfo.version`을 올려야 합니다. 그래야 앱이 설치된 도우미를 업데이트하라고 안내합니다.

## 버전 관리

버전은 `Resources/Info.plist`의 `CFBundleShortVersionString` 한 곳에서 정합니다. 새 버전을 낼 때는 다음 순서로 합니다.

1. `Info.plist`의 버전과 빌드 번호(`CFBundleVersion`)를 올리고 [CHANGELOG.md](CHANGELOG.md)에 바뀐 점을 적습니다.
2. `scripts/test.sh`를 통과시키고 `scripts/release.sh`로 `build/MacCool-버전.dmg`를 만듭니다.
3. 커밋하고 `v버전` 태그를 붙여 올린 다음, 그 태그로 릴리스를 만들어 dmg를 첨부합니다.

## 만든 사람

neev-c5g · neev-c5g
