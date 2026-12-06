# Timely AI × OpenCode V2 (Windows)

2026-12-06 | Windows Desktop / CLI | Timely Direct API

Timely AI 연동 키를 이용해 OpenCode V2에서 OpenAI GPT 및 Anthropic Claude 모델을 사용하는 설정이다. 기존 ChatGPT/Codex 구독 인증을 변경하지 않으며, 추론 요청은 Timely AI의 API 및 이용 한도에 따른다.

## 1. 파일 구성

```text
.
├── opencode.json          # OpenCode V2 설정 템플릿
├── Set-TimelyApiKey.ps1   # 키 입력, 모델 목록 검증, 저장 및 교체
└── README.md
```

필요 환경: Windows, OpenCode V2 Desktop 또는 CLI, PowerShell 5.1 이상, Timely AI 연동 키(`tgpt_sk_` 접두사). 별도의 Node.js 패키지를 설치할 필요는 없다. OpenCode V2의 내장 런타임을 사용한다.

## 2. API 키 등록

Timely AI에서 API 연동 키를 발급받고, 다운로드한 파일이 있는 디렉터리에서 다음 명령을 실행한다.

```powershell
.\Set-TimelyApiKey.ps1
```

스크립트 실행 정책에 의해 차단된다면 스크립트 내용을 먼저 검토하고, 신뢰할 수 있는 파일인 경우에 한해 다음 명령으로 별도의 프로세스에서 실행한다. 시스템 전체 정책은 바꾸지 않는다.

```powershell
powershell.exe -NoProfile -ExecutionPolicy Bypass -File .\Set-TimelyApiKey.ps1
```

스크립트의 동작:

1. 기존 키 파일이 존재하면 `Replace the existing key? [Y/N]`을 표시한다. `N`을 선택하면 기존 파일을 변경하지 않고 종료한다. `Y` 또는 `N` 이외의 값은 다시 입력받는다.
2. 키를 마스킹된 입력으로 받고, 공백 제거 및 접두사 검사를 수행한다.
3. OpenAI 모델 목록을 조회한다. 요청 실패 또는 빈 모델 목록이면 저장하지 않는다.
4. Anthropic 모델 목록을 조회한다. 실패 또는 빈 목록이면 OpenAI만 사용할 목적으로 저장할지 다시 확인한다.
5. 검증된 키를 동일 디렉터리의 임시 파일에 UTF-8(BOM 없음, 줄바꿈 없음)으로 기록한 후 기존 파일을 교체하거나 새 파일로 이동한다. 검증 전에는 기존 키를 변경하지 않는다.

키 파일의 위치:

```text
%USERPROFILE%\.secrets\timely-api-key
```

두 공급자는 동일한 파일을 읽는다. 키를 stdout에 출력하지 않으며, HTTP 에러 본문을 출력하지 않는다. 검증은 GET `/models` 요청으로 진행하므로 모델 추론을 요청하지 않는다. 이 검증은 인증과 모델 목록 접근 가능 여부를 확인할 뿐, 잔여 크레딧·실제 추론·도구 호출 성공을 보장하지 않는다.

**보안:** 키 파일은 암호화되지 않은 평문이다. 사용자 홈 디렉터리의 접근 권한을 확인하고, Git·클라우드 동기화·공용 디렉터리 등에 포함하지 않는다. 임시 파일도 평문으로 생성되므로 동일한 보호가 필요하다. 디스크 암호화와 최소 권한을 권장한다. 키 재발급 시 Timely에서 기존 키가 비활성화될 수 있으므로 이전 로컬 파일이 남아 있어도 기존 키의 유효성을 보장하지 않는다.

## 3. OpenCode 설정 적용

모든 프로젝트에서 사용하려면 기본 사용자 설정 경로에 `opencode.json`을 배치한다.

```text
%USERPROFILE%\.config\opencode\opencode.json
```

특정 프로젝트에서만 사용할 경우 해당 프로젝트 루트에 배치한다. OpenCode가 이미 다른 설정 파일을 읽는 경우에는 실제 사용 중인 위치에 적용한다. `XDG_CONFIG_HOME`, 사용자 지정 설정 위치, 프로젝트 설정 등에 따라 경로나 우선순위가 달라질 수 있다.

기존 설정이 없을 때만 다음 명령으로 복사한다.

```powershell
$dir = Join-Path $HOME '.config\opencode'
$dest = Join-Path $dir 'opencode.json'
New-Item -ItemType Directory -Path $dir -Force | Out-Null
if ((Test-Path $dest) -or (Test-Path (Join-Path $dir 'opencode.jsonc'))) {
    Write-Warning 'Existing configuration found. Merge the providers manually.'
} else {
    Copy-Item -LiteralPath .\opencode.json -Destination $dest
}
```

이미 설정이 있다면 덮어쓰지 말고 `providers`의 `timely`, `timely-claude` 항목을 기존 설정에 병합한다. 기본 모델을 변경하려는 경우에만 루트의 `model`도 수정한다. OpenCode를 완전히 종료했다가 다시 실행한 후 모델 선택 메뉴에서 공급자를 선택한다.

## 4. 공급자 구성

| | OpenAI | Anthropic |
|---|---|---|
| Provider ID | `timely` | `timely-claude` |
| Runtime | `@opencode/ai/providers/openai-compatible/responses` | `@opencode/ai/providers/anthropic-compatible` |
| Base URL suffix | `/openai/v1` | `/anthropic/v1` |
| Request endpoint suffix | `/openai/v1/responses` | `/anthropic/v1/messages` |
| Authentication | Bearer token | `x-api-key` |
| Key reference | `{file:~/.secrets/timely-api-key}` | 동일 |

Base URL 공통 접두사: `https://hello.timelyai.io/api/v2/chat/direct`.

OpenCode의 호환 런타임은 버전 경로를 포함한 baseURL을 사용한다. Timely의 공식 Anthropic SDK 가이드에서 `/v1`을 생략하라고 한 것은 공식 SDK가 `/v1/messages` 전체를 덧붙이는 경우의 설명이다. 여기서는 OpenCode의 Messages 호환 런타임을 사용하므로 `/v1`까지 포함한다. `/messages` 또는 `/responses`를 baseURL 끝에 직접 추가하지 않는다.

### 등록 모델

| OpenAI (`timely/`) | Anthropic (`timely-claude/`) |
|---|---|
| `gpt-6.1-sol` | `claude-opus-5-5` |
| `gpt-5.6-sol` (default) | `claude-opus-5` |
| `gpt-5.5` | `claude-sonnet-5-5` |
| `gpt-5.5-pro` | `claude-sonnet-4-6` |
| `gpt-5.3-codex` | `claude-haiku-4-5` |
| `gpt-5.4-mini` | |

Timely 공식 2026-11-27 모델 목록을 기반으로 선별했다. 실제 접근 가능한 모델은 스페이스, 사용자 그룹 및 키 권한에 따라 다르다. 스크립트가 출력한 모델 목록에 없는 모델은 제거하거나 사용하지 않는다. 모델 선택 형식은 `provider/model`이며, 모델 ID 자체에는 `openai/` 또는 `anthropic/` 접두사를 넣지 않는다.

## 5. 작동 확인

먼저 GPT-5.6 Sol로 `Hello`를 보내고, Claude Sonnet 또는 Opus에서도 같은 테스트를 한다. 이후 빈 테스트 디렉터리에서 다음 프롬프트를 실행해 파일 수정과 도구 호출을 검증한다.

```text
Create hello.py containing a main function that prints "Hello, OpenCode!".
Run the file in the terminal and report the output.
Do not modify any unrelated files.
```

추론, 스트리밍, 로컬 파일 생성, 터미널 실행, 도구 결과를 받은 후 후속 응답까지 확인한다. 테스트 추론은 크레딧을 소비할 수 있다.

검증 상태 (2026-12-06): 사용자의 실제 Windows OpenCode V2 환경에서 GPT-5.6 Sol의 일반 텍스트 응답이 성공했다. 이 문서에서 추가한 Claude 공급자, 다른 GPT 모델, PowerShell 스크립트 및 다단계 코딩 에이전트 동작은 실제 키와 Windows 환경으로 재검증해야 한다. 설정 파일의 JSON 구문만 별도로 검사했다.

## 6. 문제 해결

| 증상 | 확인할 항목 |
|---|---|
| Model not found | `provider/model`과 `models`의 키 일치 여부, Timely에서 실제 접근 가능한 모델 |
| 401 / UNAUTHORIZED | 키 파일 경로·내용, 키 만료·재발급, baseURL, 앱 완전 재시작 |
| 400: function tools with reasoning_effort | GPT 공급자가 Chat Completions가 아닌 Responses 런타임을 사용하는지 확인 |
| 400: unsupported tools / parameters | Timely API의 지원 범위 확인. 서버 내장 도구 또는 특정 옵션은 지원되지 않음 |
| 402 | 스페이스/사용자 크레딧 또는 한도 |
| 403 | 그룹별 모델 접근 권한 또는 IP 제한 |
| 404 | 모델 ID 및 API 경로 확인. Claude `/v1/messages`, GPT `/v1/responses` |
| 429 | 호출 빈도 제한 |

2026-12-06 실제 연동 과정에서는 환경 변수 방식으로 인증에 실패했고, 파일 참조로 변경하자 인증이 통과했다. 이후 Chat Completions의 reasoning/function tools 제약이 나타났으며 Responses 런타임으로 전환하자 GPT-5.6 Sol 텍스트 응답이 성공했다. 모든 환경에서 환경 변수 방식이 실패한다는 뜻은 아니다.

Timely의 OpenCode 안내는 V1 문법 및 Chat Completions 중심이다. 이 설정은 V2 문법과 Direct API의 프로토콜 차이를 반영한다.

## 7. 제한 및 유의사항

- OpenCode는 로컬 파일과 명령 실행을 처리하지만, 모델 추론은 원격 Timely Gateway를 경유한다. 소스 코드, 프롬프트, 도구 출력이 외부로 전달될 수 있으므로 기밀 코드의 사용 여부를 판단해야 한다.
- Timely에서 OpenAI/Claude의 서버 내장 검색, 코드 실행 등 일부 API 기능을 제한한다. OpenCode 자체의 로컬 도구와는 구별된다.
- 모델별 비용 및 Rate Limit은 Timely 정책을 따르며, ChatGPT 구독 사용량과 별개다.
- 모델별 토큰 한도, 추론 수준 및 비용은 임의로 지정하지 않았다. 필요시 실제 지원 값에 맞춰 추가한다.

## 8. 공식 참고 자료

- [Timely Direct API Guide](https://github.com/timely-hub/timely-gpt-sdk/blob/master/DIRECT_API_GUIDE.md)
- [Timely 모델 목록](https://timely-hub.github.io/timely-manual/api/getting-started/models/)
- [Timely OpenCode 가이드](https://timely-hub.github.io/timely-manual/api/integrations/opencode/)
- [Timely Anthropic SDK 가이드](https://timely-hub.github.io/timely-manual/api/integrations/anthropic-sdk/)
- [Timely 지원 범위](https://timely-hub.github.io/timely-manual/api/reference/support/)
- [OpenCode V2 Providers](https://opencode.ai/docs/providers/)
- [OpenCode V2 Config](https://opencode.ai/docs/config/)
- [OpenCode AI 런타임 README](https://github.com/anomalyco/opencode/blob/dev/packages/ai/README.md)
