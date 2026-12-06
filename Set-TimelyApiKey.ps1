#Requires -Version 5.1
# Validate a Timely API key before creating or replacing the local key file.
[CmdletBinding()]
param()

$ErrorActionPreference = 'Stop'
$keyDir = Join-Path $HOME '.secrets'
$keyPath = Join-Path $keyDir 'timely-api-key'
$apiRoot = 'https://hello.timelyai.io/api/v2/chat/direct'
$hadKey = Test-Path -LiteralPath $keyPath -PathType Leaf
$tempPath = $null
$key = $null
$secureKey = $null
$ptr = [IntPtr]::Zero

function Get-TimelyModels {
    param(
        [string]$Uri,
        [hashtable]$Headers,
        [string]$Provider
    )
    try {
        $response = Invoke-RestMethod -Uri $Uri -Method Get `
            -Headers $Headers -TimeoutSec 30 -MaximumRedirection 0 `
            -ErrorAction Stop
        if ($null -eq $response -or $null -eq $response.PSObject.Properties['data']) {
            throw 'Unexpected model list response.'
        }
        $ids = @($response.data | ForEach-Object { $_.id } |
            Where-Object { $_ } | Sort-Object -Unique)
        Write-Host "${Provider}: model-list request succeeded ($($ids.Count) models)." -ForegroundColor Green
        foreach ($id in $ids) { Write-Host "  $id" }
        return [pscustomobject]@{ Success = $true; Models = $ids }
    } catch {
        # Do not print raw exception text or response bodies: they may contain secrets.
        $status = 'network error or unexpected response'
        if ($_.Exception.Response -and $_.Exception.Response.StatusCode) {
            $status = 'HTTP ' + [int]$_.Exception.Response.StatusCode
        }
        Write-Warning "${Provider}: verification failed ($status)."
        return [pscustomobject]@{ Success = $false; Models = @() }
    }
}

try {
    if (Test-Path -LiteralPath $keyPath -PathType Container) {
        Write-Warning 'The key path is a directory, not a file.'
        throw 'Invalid key path.'
    }
    if ($hadKey) {
        Write-Host "Existing key file: $keyPath"
        do {
            $answer = (Read-Host 'Replace the existing key? [Y/N]').Trim()
        } until ($answer -match '^[YN]$')
        if ($answer -ieq 'N') {
            Write-Host 'Cancelled. Existing key unchanged.'
            return
        }
    }

    $secureKey = Read-Host 'Enter Timely API key (input hidden)' -AsSecureString
    $ptr = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($secureKey)
    try {
        $key = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($ptr).Trim()
    } finally {
        [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($ptr)
        $ptr = [IntPtr]::Zero
    }
    if ($key -notmatch '^tgpt_sk_\S+$') {
        Write-Warning 'Invalid key format. Expected tgpt_sk_ followed by non-whitespace characters.'
        throw 'Invalid key format.'
    }

    # GET /models does not request model inference.
    $gpt = Get-TimelyModels -Uri "$apiRoot/openai/v1/models" `
        -Headers @{ Authorization = "Bearer $key" } -Provider 'OpenAI'
    if (-not $gpt.Success -or $gpt.Models.Count -eq 0) {
        Write-Warning 'OpenAI verification failed or returned no available models. Key not saved.'
        throw 'OpenAI verification failed.'
    }
    if ($gpt.Models -notcontains 'gpt-5.6-sol') {
        Write-Warning 'Default model gpt-5.6-sol is unavailable. Select an available model in OpenCode.'
    }

    $claude = Get-TimelyModels -Uri "$apiRoot/anthropic/v1/models" `
        -Headers @{ 'x-api-key' = $key; 'anthropic-version' = '2023-06-01' } `
        -Provider 'Anthropic'
    if (-not $claude.Success -or $claude.Models.Count -eq 0) {
        Write-Warning 'Claude access could not be verified. OpenAI access is valid.'
        do {
            $answer = (Read-Host 'Save the key for OpenAI anyway? [Y/N]').Trim()
        } until ($answer -match '^[YN]$')
        if ($answer -ieq 'N') {
            Write-Host 'Cancelled. No key file changes.'
            return
        }
    }

    [void][IO.Directory]::CreateDirectory($keyDir)
    # Stage on the same volume, then replace/move. Never truncate the old key first.
    $tempPath = Join-Path $keyDir ('.timely-key-' + [Guid]::NewGuid().ToString('N') + '.tmp')
    [IO.File]::WriteAllText($tempPath, $key, [Text.UTF8Encoding]::new($false))
    if ($hadKey) {
        [IO.File]::Replace($tempPath, $keyPath, [NullString]::Value)
    } else {
        # Move fails if another process created the destination after our initial check.
        [IO.File]::Move($tempPath, $keyPath)
    }
    Write-Host "Validated key saved to $keyPath" -ForegroundColor Green
    Write-Host 'Fully restart OpenCode to reload the key.'
} catch {
    # All explicit error strings above are safe, but underlying exceptions are not.
    Write-Warning 'Setup failed. The existing key was not intentionally modified before validation.'
    Write-Warning 'Check the messages above, key format, network connectivity and file permissions.'
    exit 1
} finally {
    if ($tempPath -and (Test-Path -LiteralPath $tempPath)) {
        Remove-Item -LiteralPath $tempPath -Force -ErrorAction SilentlyContinue
    }
    if ($ptr -ne [IntPtr]::Zero) {
        [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($ptr)
    }
    if ($secureKey) { $secureKey.Dispose() }
    $key = $null
}
