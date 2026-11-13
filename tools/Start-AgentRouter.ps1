param(
    [ValidateSet('gpt-6.1-sol', 'gpt-6-astra', 'gpt-5.6-sol')]
    [string]$Model = 'gpt-5.6-sol',
    [switch]$CheckOnly
)

$ErrorActionPreference = 'Stop'
$projectRoot = Split-Path -Parent $PSScriptRoot
$codexCommand = Get-Command codex -CommandType Application -ErrorAction SilentlyContinue
$codexPath = $null
if ($codexCommand) {
    $codexPath = $codexCommand.Source
} else {
    $codexBinRoot = Join-Path $env:LOCALAPPDATA 'OpenAI\Codex\bin'
    $codexCandidate = Get-ChildItem -LiteralPath $codexBinRoot -Filter codex.exe -File -Recurse -Force -ErrorAction SilentlyContinue |
        Sort-Object LastWriteTime -Descending | Select-Object -First 1
    if ($codexCandidate) {
        $codexPath = $codexCandidate.FullName
    }
}
if (-not $codexPath) {
    throw 'Codex CLI was not found in PATH or the Codex desktop installation.'
}
# A terminal opened outside the desktop app may not inherit CODEX_HOME.
if ([string]::IsNullOrWhiteSpace($env:CODEX_HOME)) {
    $userCodexHome = [Environment]::GetEnvironmentVariable('CODEX_HOME', 'User')
    if (-not [string]::IsNullOrWhiteSpace($userCodexHome)) {
        $env:CODEX_HOME = $userCodexHome
    } elseif (Test-Path -LiteralPath 'D:\OpenAI\CodexHome\agentrouter.config.toml') {
        $env:CODEX_HOME = 'D:\OpenAI\CodexHome'
    }
}
if ($CheckOnly) {
    Write-Host ('Codex executable: ' + $codexPath)
    Write-Host ('CODEX_HOME: ' + $env:CODEX_HOME)
    & $codexPath --version
    exit $LASTEXITCODE
}
$previousKey = $env:CODEX_GATEWAY_API_KEY
try {
    if ([string]::IsNullOrWhiteSpace($env:CODEX_GATEWAY_API_KEY)) {
        $env:CODEX_GATEWAY_API_KEY = [Environment]::GetEnvironmentVariable('CODEX_GATEWAY_API_KEY', 'User')
    }
    if ([string]::IsNullOrWhiteSpace($env:CODEX_GATEWAY_API_KEY)) {
        $secureKey = Read-Host 'AgentRouter API key (hidden; used only for this session)' -AsSecureString
        $keyPointer = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($secureKey)
        try {
            $env:CODEX_GATEWAY_API_KEY = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($keyPointer)
        } finally {
            [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($keyPointer)
            $secureKey.Dispose()
        }
    }
    if ([string]::IsNullOrWhiteSpace($env:CODEX_GATEWAY_API_KEY)) {
        throw 'An AgentRouter API key is required.'
    }
    & $codexPath --profile agentrouter --model $Model --cd $projectRoot
} finally {
    $env:CODEX_GATEWAY_API_KEY = $previousKey
}
