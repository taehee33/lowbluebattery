# lowbluebattery

책상 위 무선 기기의 배터리를 macOS 메뉴바와 위젯에 표시합니다. macOS 14 이상이 필요합니다.

- 빌드: `./build.sh` → `dist/lowbluebattery.app` (Developer ID 또는 `SIGN_IDENTITY`로 지정한 팀 인증서 필요)
- 테스트: `swift test`

## 배터리를 읽는 곳

| 대상 | 경로 |
|---|---|
| 블루투스 기기(제조사 무관) | macOS IOKit 전원 정보 |
| LIGHTSPEED 등 G HUB 기기 | G HUB의 로컬 WebSocket `127.0.0.1:9010` (G HUB 실행 필요) |

둘 다 공식 문서가 없는 인터페이스라 업데이트로 바뀔 수 있습니다.
Logi Bolt 수신기로만 연결된 기기는 아직 지원하지 않습니다.

충전 여부를 알려주지 않는 블루투스 기기는 잔량이 30분 안에 2%p 이상 오르면 "충전 중(추정)"으로 표시합니다.
