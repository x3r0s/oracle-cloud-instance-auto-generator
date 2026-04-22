# oracle-cloud-instance-auto-generator

Oracle Cloud ARM 인스턴스 생성을 자동화합니다. 용량이 생길 때까지 주기적으로 재시도하며, 생성에 성공하면 Discord로 알림을 보냅니다.

Oracle 무료 티어 ARM 인스턴스(4 OCPU / 24GB RAM)는 "Out of host capacity" 오류 때문에 수동으로 생성하기가 매우 번거롭습니다. 이 스크립트는 설정한 간격으로 계속 시도하다가 인스턴스가 만들어지면 알려주고 종료합니다.

**[English documentation](./README.md)**

---

## 동작 방식

1. 설정한 값으로 `oci compute instance launch` 호출
2. 용량 부족이면 설정한 간격만큼 대기 후 재시도
3. 성공하면 Discord 알림 전송 후 종료
4. 모든 로그는 `logs/` 디렉토리에 날짜별로 저장

기본적으로는 포그라운드에서 실행됩니다. `--background` 인자를 넘기면 백그라운드로 분리됩니다.

---

## 필요한 것

- 다음 중 하나:
  - [OCI CLI](https://docs.oracle.com/en-us/iaas/Content/API/SDKDocs/cliinstall.htm) 직접 설치
  - [Docker](https://docs.docker.com/engine/install/) (`ghcr.io/oracle/oci-cli:latest` 이미지 사용)
- Oracle Cloud 무료 티어 계정
- `~/.oci/config`에 설정된 OCI API 키
- SSH 키 페어

---

## 설정

### 1. OCI API 키 발급

**Oracle Cloud Console → 우상단 프로필 → My profile → API keys → Add API key**

"Generate API key pair"를 선택하고 private key를 다운로드한 뒤 Add를 클릭합니다. 팝업에 표시되는 Configuration 내용을 복사해두세요.

Private key 저장:

```bash
mkdir -p ~/.oci
cp ~/Downloads/oci_api_key.pem ~/.oci/oci_api_key.pem
chmod 600 ~/.oci/oci_api_key.pem
```

`~/.oci/config` 생성:

```
[DEFAULT]
user=ocid1.user.oc1..xxxx
fingerprint=xx:xx:xx:xx:xx:xx:xx:xx:xx:xx:xx:xx:xx:xx:xx:xx
tenancy=ocid1.tenancy.oc1..xxxx
region=ap-chuncheon-1
key_file=/oracle/.oci/oci_api_key.pem
```

> **참고:** Docker 기반 OCI CLI를 사용한다면 `key_file`은 컨테이너 내부 경로인 `/oracle/.oci/oci_api_key.pem`으로 설정해야 합니다. 네이티브 OCI CLI를 사용한다면 `~/.oci/oci_api_key.pem`을 사용하세요.

### 2. .env 설정

```bash
cp .env.example .env
```

`.env`를 열고 값을 채워주세요. 최소한 아래 항목은 필수입니다:

| 변수 | 설명 |
|---|---|
| `TENANCY_ID` | 테넌시 OCID |
| `IMAGE_ID` | Ubuntu 24.04 ARM 이미지 OCID |
| `SUBNET_ID` | 인스턴스를 연결할 서브넷 OCID |
| `AVAILABILITY_DOMAIN` | 가용성 도메인 이름 |
| `PATH_TO_PUBLIC_SSH_KEY` | SSH 공개키 경로 |

`IMAGE_ID`, `SUBNET_ID`, `AVAILABILITY_DOMAIN`은 아래 헬퍼 스크립트로 조회할 수 있습니다:

```bash
./get-ids.sh
```

### 3. 실행

```bash
# 포그라운드 실행 (기본)
./create-instance.sh

# 백그라운드 실행 — logs/YYYY-MM-DD.log에 로그 기록
./create-instance.sh --background
```

출력 언어는 기본적으로 영어입니다. `--lang=ko`를 넘기면 한국어로 표시됩니다. Discord 알림 메시지도 동일하게 해당 언어로 전송됩니다.

```bash
./create-instance.sh --lang=ko --background
```

로그 실시간 확인:

```bash
tail -f logs/$(date '+%Y-%m-%d').log
```

백그라운드 프로세스 중지:

```bash
kill $(cat .pid)
```

---

## 설정 항목

모든 옵션은 `.env`에서 설정합니다. 전체 목록과 설명은 `.env.example`을 참고하세요.

| 변수 | 기본값 | 설명 |
|---|---|---|
| `TENANCY_ID` | — | 테넌시 OCID (필수) |
| `IMAGE_ID` | — | OS 이미지 OCID (필수) |
| `SUBNET_ID` | — | 서브넷 OCID (필수) |
| `AVAILABILITY_DOMAIN` | — | 가용성 도메인 (필수) |
| `PATH_TO_PUBLIC_SSH_KEY` | — | SSH 공개키 경로 (필수) |
| `INSTANCE_NAME` | `multipurpose-instance` | 인스턴스 표시 이름 |
| `SHAPE` | `VM.Standard.A1.Flex` | 컴퓨트 Shape |
| `OCPUS` | `4` | OCPU 수 |
| `MEMORY_GB` | `24` | 메모리 (GB) |
| `BOOT_VOLUME_GB` | `200` | 부트 볼륨 크기 (GB) |
| `ASSIGN_PUBLIC_IP` | `true` | 퍼블릭 IP 할당 여부 |
| `RETRY_INTERVAL` | `600` | 재시도 간격 (초) |
| `OCI_CONFIG_DIR` | `~/.oci` | OCI 설정 및 키 파일 디렉토리 |
| `OCI_DOCKER_IMAGE` | `ghcr.io/oracle/oci-cli:latest` | 네이티브 OCI CLI가 없을 때 사용할 Docker 이미지 |
| `OS_NAME` | `Canonical Ubuntu` | `get-ids.sh` 이미지 검색 필터 (OS 이름) |
| `OS_VERSION` | `24.04` | `get-ids.sh` 이미지 검색 필터 (OS 버전) |
| `DISCORD_WEBHOOK_URL` | — | Discord 웹훅 URL |
| `DISCORD_USER_ID` | — | 알림 시 멘션할 Discord 사용자 ID |

### 재시도 간격

권장 최솟값은 **600초(10분)**입니다. 이보다 짧게 설정하면 Oracle 측에서 비정상 트래픽으로 감지해 계정을 제한할 수 있습니다. 안전하게 가고 싶다면 1800초(30분)로 설정하세요.

### 무료 티어 한도

Oracle 상시 무료 티어 기준:
- ARM OCPU 최대 4개, RAM 24GB (인스턴스 1개 또는 여러 개로 나눠서 사용 가능)
- 부트 볼륨 총 200GB

인스턴스가 하나뿐이라면 `BOOT_VOLUME_GB=200`으로 설정해도 됩니다.

---

## Discord 알림

Discord 서버에서 **채널 설정 → 연동 → 웹훅 → 웹훅 만들기**로 웹훅을 생성하세요.

`.env`의 `DISCORD_WEBHOOK_URL`에 웹훅 URL을 입력합니다. `DISCORD_USER_ID`를 설정하면 이벤트 발생 시 멘션도 받을 수 있습니다. Discord 설정 → 고급 → 개발자 모드를 활성화한 뒤 자신의 프로필을 우클릭해서 사용자 ID를 복사하세요.

알림이 전송되는 시점:
- 스크립트 시작
- 매 재시도 (전체 에러 내용 포함)
- 인증 실패
- 한도 초과
- 인스턴스 생성 성공

---

## 파일 구조

```
.
├── create-instance.sh   # 메인 스크립트
├── get-ids.sh           # IMAGE_ID, SUBNET_ID, AVAILABILITY_DOMAIN 조회 헬퍼
├── setup.sh             # OCI 설정 대화형 도우미
├── .env.example         # 설정 템플릿
└── logs/                # 날짜별 로그 파일 (실행 시 자동 생성)
```
