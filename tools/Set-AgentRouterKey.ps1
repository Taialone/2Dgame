$ErrorActionPreference = 'Stop'
try {
    $secureKey = Read-Host 'Enter AgentRouter API key (hidden input)' -AsSecureString
    $keyPointer = [Runtime.InteropServices.Marshal]::SecureStringToBSTR($secureKey)
    try {
        $gatewayKeyValue = [Runtime.InteropServices.Marshal]::PtrToStringBSTR($keyPointer)
        if ([string]::IsNullOrWhiteSpace($gatewayKeyValue)) {
            throw 'Key is empty; nothing was saved.'
        }
        [Environment]::SetEnvironmentVariable('CODEX_GATEWAY_API_KEY', $gatewayKeyValue, 'User')
    } finally {
        $gatewayKeyValue = $null
        [Runtime.InteropServices.Marshal]::ZeroFreeBSTR($keyPointer)
        $secureKey.Dispose()
    }
    Write-Host 'Saved CODEX_GATEWAY_API_KEY in your Windows user environment. No network request made.'
    Write-Host 'This stores the key as a user environment variable, not in a project file.'
} catch {
    Write-Host ('Could not save key: ' + $_.Exception.Message)
}
Read-Host 'Press Enter to close'
