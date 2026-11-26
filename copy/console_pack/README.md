# 콘솔 자동화 팩 (선택 기능)

App Store Connect 와 Google Play 콘솔의 **심사 단계 조회**와 **입력 작업**을 크롬으로 자동화하는 묶음입니다.
정리판의 핵심(빌드·검사·폰 테스트·아카이브)과 따로 두었습니다. 쓰지 않으면 아무 영향이 없습니다.

- 기본은 **모의 실행**입니다. 크롬을 건드리지 않고, 실제와 같은 ✅ ⚠ ❌ 형식으로 결과만 보여 줍니다. 목록 csv 한 개만 있으면 돌아갑니다.
- **실제 실행**은 macOS + Google Chrome 에서만 됩니다. 계정과 입력값만 바꿔 쓰는 구조입니다.
- 제출·게시 버튼은 어디에서도 누르지 않습니다. 사람이 마지막에 직접 누릅니다.

## 1. 3분 시작 (모의 실행)

```
cd copy
DEPLOY_CONFIG=$PWD/config.env bash console_pack/console.sh list                       # 기능 목록
DEPLOY_CONFIG=$PWD/config.env bash console_pack/console.sh ios_category greenbasket01 sunnyfarm03 nope99
```
성공 기준: 샵마다 ✅ ⚠ ❌ 한 줄과 맨 아래 `요약 … (모의 실행)` 이 나옵니다.
샘플에서는 `greenbasket01` 이 ✅, 안드만 배포하는 `sunnyfarm03` 이 ⚠(iOS 건너뜀), 없는 샵 `nope99` 가 ❌ 로 나옵니다.

화면에서 쓰려면 `config.env` 에 `CONSOLE_PACK=1` 을 적습니다(⚙ 설정에서도 됩니다). 그러면 **🌐 콘솔 자동화(선택)** 단계가 생깁니다.
결과를 바꿔 보려면: `CONSOLE_MOCK_RESULTS="greenbasket01:ios_age=fail,blueharbor02:ios_china=warn"` 를 앞에 붙입니다.

## 2. 기능

| 기능 | 종류 | 하는 일 | 필요한 목록 칸 |
|---|---|---|---|
| `android_status` | 읽기 | Play 콘솔 게시 개요에서 심사 단계를 표로 | shop_id, ig_존재여부 |
| `ios_status` | 읽기 | App Store Connect 버전 상태를 표로 | shop_id, ig_존재여부, App Store 링크 |
| `store_verify_asc` | 읽기 | 올리려던 버전이 '심사 완료' 인지 | shop_id, App Store 링크 |
| `store_verify_ios` | 읽기 | 올리려던 버전이 공개 App Store 에 나왔는지 (콘솔 아님, 공개 조회) | ios_store_id, app_name(최종) |
| `ios_prep` | 입력 | 새 버전 만들기, 빌드 선택, 수출 규정, 출시 방식 확인 | App Store 링크 |
| `ios_age` | 입력 | 연령 등급 질문 입력 후 [심사에 추가] 직전까지 | App Store 링크 |
| `ios_age_ads` | 입력 | 연령 등급의 광고 질문만 '예' | App Store 링크 |
| `ios_china` | 입력 | 중국 본토 규정 질문 2개 | App Store 링크 |
| `ios_category` | 입력 | 기본 카테고리 | App Store 링크 |
| `ios_privacy_price` | 입력 | 앱 개인정보, 가격, 사용 가능 국가 | App Store 링크 |
| `ios_new_info` | 입력 | 설명, 키워드, 지원·마케팅 URL, 저작권 | App Store 링크 + 설명 txt |
| `ios_review_info` | 입력 | 심사 연락처를 기준 샵에서 대상 샵으로 복사 | App Store 링크 |
| `play_prep` | 입력 | 새 버전 만들고 aab 올리기, 출시 노트 | Play 링크 |
| `play_setup` | 입력 | 신규 앱 선언과 스토어 등록정보 | Play 링크 + 설명 txt |
| `play_countries` | 입력 | 프로덕션 국가를 모두 선택 | Play 링크 |

실행: `bash console_pack/console.sh <기능> <샵아이디 ...>`. 인자 형식이 다른 기능은 `console.sh list` 에 적혀 있습니다.

## 3. 값 설정 (console_values.env)

```
cp console_pack/console_values.example.env console_pack/console_values.env     # 복사해서 고침
```
회사나 앱의 정책이 담긴 값은 코드가 아니라 이 파일에 둡니다. 환경변수가 있으면 파일보다 우선합니다. 칸 설명은 `docs/필요한_데이터.md` 6절.

| 키 | 뜻 | 기본값 |
|---|---|---|
| `CONSOLE_MOCK` | 1 모의, 0 실제 | 1 |
| `CONSOLE_PRIVACY_PATH` | 개인정보 처리방침 주소 = 대표 도메인 + 이 값 | /privacy |
| `CONSOLE_COPYRIGHT_HOLDER` | 저작권 표기 "<올해> 이 값" | Example Co. |
| `CONSOLE_RELEASE_NOTE` | 새 버전 설명 기본 문구 | 앱 안정화 업데이트 |
| `CONSOLE_CONTENT_EMAIL` | Play 콘텐츠 등급 담당자 이메일 | demo@example.com |
| `CONSOLE_PLAY_USER_INDEX` | Play 콘솔 주소의 /u/번호/ | 0 |
| `CONSOLE_IOS_CATEGORY` | 기본 카테고리 코드 | SHOPPING |
| `CONSOLE_STORE_COUNTRY` | 공개 스토어 조회 국가 | us |
| `CONSOLE_LISTING_DIR`, `CONSOLE_LISTING_PREFIX` | 스토어 설명 txt 폴더의 위치와 이름 앞부분 | 다운로드 폴더, [LISTING] |

계정(아이디·비밀번호)은 어디에도 적지 않습니다. **크롬에 이미 로그인된 세션**을 그대로 씁니다.

## 4. 실제 실행 (macOS + Google Chrome)

준비 (한 번만):
1. 크롬 메뉴 **보기 > 개발자 > Apple 이벤트의 JavaScript 허용** 을 켭니다.
2. 시스템 설정 > 개인정보 보호 및 보안 > **자동화** 에서 터미널(또는 쓰는 앱)이 Google Chrome 을 제어하도록 허용합니다.
3. 크롬에서 App Store Connect 와 Play 콘솔에 **먼저 로그인**해 둡니다. 2단계 인증도 사람이 합니다. 로그인 창이 열려 있으면 같은 프로필에 작업 창을 엽니다.
   프로필이 여러 개면 `CHROME_PROFILE=프로필이름` 으로 지정합니다 (지정하지 않으면 로그인 탭이 있는 창의 프로필, 없으면 첫 프로필).
4. 콘솔 화면 언어를 **한국어**로 둡니다. 버튼 글자('저장', '심사에 추가' 등)를 한국어로 찾습니다.
5. `console_values.env` 에 `CONSOLE_MOCK=0`, 값들을 고칩니다. 아래 5절 표를 읽고 내 앱에 맞는지 확인합니다.

실행: `CONSOLE_ACK=1 bash console_pack/console.sh ios_category demoshop01` (먼저 샵 1개로 해 보세요).
`CONSOLE_ACK=1` 이 없으면 5절의 답 목록만 보여 주고 멈춥니다.

크롬 확장이나 디버그 포트는 쓰지 않습니다. macOS 의 AppleScript 로 크롬 탭의 자바스크립트를 실행하는 방식입니다.

## 5. 코드에 들어 있는 답 (설정이 아니라 스크립트 안에 있음)

값 파일로 뺀 것은 3절의 항목뿐입니다. 아래 답은 쇼핑몰 앱을 전제로 스크립트 안에 들어 있습니다. **내 앱에 다르면 그 기능을 쓰지 말거나 스크립트를 고치세요.**
틀린 답이 스토어에 저장되면 심사 거절이나 정책 문제가 될 수 있습니다.

| 기능 | 코드에 들어 있는 답 |
|---|---|
| `ios_age` | 연령 질문 전부 '아니요/없음', 광고만 '예', 계산된 등급이 4+ 인지 확인(아니면 멈춤) |
| `ios_age_ads` | 광고 질문 '예', 비어 있는 질문은 '아니요/없음'. 이미 답한 질문은 안 바꿈 |
| `ios_china` | 중국 본토 질문 2개(보안 평가 필요 기능, AIGC 서비스) 모두 '아니요'. 다른 질문이 뜨면 멈춤 |
| `ios_privacy_price` | 데이터 수집 '예', 기기 ID, 타사 광고·기타 목적, 신원 연결 '아니요', 추적 '예', 가격 0(기준 국가 KRW), 모든 국가 |
| `ios_prep` | 수출 규정 '해당하지 않음', 출시 방식 '수동으로 버전 출시' |
| `play_setup` | 광고 없음, 앱 액세스 제한 없음, 전체이용가, 타겟 13세 이상, 데이터 수집 안 함, 광고 ID 사용, 정부 앱 아님, 금융 기능 '기타', 건강 기능 없음 |
| `play_countries` | 모든 국가/지역 |

## 6. 설명 txt 형식 (ios_new_info, play_setup)

`CONSOLE_LISTING_DIR` 아래에 폴더 `<CONSOLE_LISTING_PREFIX>…(<샵아이디>)` 가 있고 그 안에 txt 가 하나 있어야 합니다. 예: `[LISTING] 신규-데모샵(demoshop01)/설명.txt`
txt 안에서 이렇게 찾습니다.
```
앱 요약 설명: 한 줄 요약            ← play_setup (간단한 설명). "1) 요약설명" 다음 줄 형식도 읽음
앱 상세 설명:
여러 줄 설명
2. 검색 키워드                       ← 이 줄 앞까지가 상세 설명 (ios_new_info)
키워드1,키워드2                      ← 한 줄, 100자 이하
```
못 찾으면 그 샵은 ⚠ 로 건너뜁니다.

## 7. 한계

- **화면이 바뀌면 깨집니다.** 버튼 글자, 입력창 이름, 화면 구조를 찾아서 누르는 방식이라 Apple·Google 이 화면을 바꾸면 ⚠ 가 나거나 멈춥니다. 이때는 그 탭에서 직접 하고 스크립트를 고쳐야 합니다. 예상과 다르면 건드리지 않고 멈추도록 만들어져 있습니다.
- 콘솔 화면 언어가 한국어여야 합니다.
- 두 번 돌려도 안전하게 만들었지만(이미 된 칸은 건너뜀), 처음에는 샵 1개로 결과를 눈으로 확인하세요.
- macOS 와 Google Chrome 전용입니다. 윈도우와 리눅스에서는 모의 실행만 됩니다.
- 화면을 사람이 보며 쓰는 도구입니다. 작업 중인 크롬 창을 건드리므로 돌리는 동안 같은 창을 쓰지 마세요.
- `play_prep` 은 aab 를 크롬에 넘기려고 이 컴퓨터에 임시 로컬 서버(127.0.0.1)를 잠깐 엽니다.
- 회사나 기관의 보안 정책이 브라우저 자동화를 막을 수 있습니다. 쓰기 전에 확인하세요. 스토어 약관도 본인 책임입니다.

## 8. 넣지 않은 것과 그 이유

| 뺀 것 | 이유 |
|---|---|
| 심사용 로그인 아이디·비밀번호를 읽고 쓰는 기능 | 비밀번호를 다루는 기능은 넣지 않음 |
| SA(별도 관리자 시스템) 로그인, 푸시 준비·사전점검, 애플 로그인 켜기·Service ID 등록 | 특정 조직의 계정·시스템에 묶임 |
| 심사 정보를 직접 읽어 쓰는 보조 도구 | 위와 같은 이유 (심사 계정 취급) |

이 팩에 넣은 15개 스크립트에는 **비밀번호를 읽거나 입력하는 부분이 없었습니다**(원본 머리말에도 '비밀번호·인증은 입력하지 않음'). 그래서 부분 제외는 없습니다.
다만 `ios_review_info` 는 심사 연락처(이름, 전화, 이메일)를 한 샵에서 읽어 다른 샵에 입력합니다. 개인정보를 다루니 대상 샵이 맞는지 확인하고 쓰세요. 읽은 값은 화면 출력과 보고서(md)에 남기지 않도록 고쳐 두었습니다(저장 확인이 실패해도 값은 찍지 않음).

## 9. 폴더

```
console_pack/
  console.sh                 입구 (모의/실제 선택, 실제 모드 안전장치)
  _pack_env.sh               경로·값 설정 읽기 (../scripts/_config.sh 규칙 + console_values.env)
  console_values.example.env 값 파일 예시
  mock/mock_console.py       모의 실행 (파일을 쓰지 않음)
  real/                      실제 크롬 조작 스크립트 15개 + 크롬 창 도우미 (macOS 전용)
```
