$ErrorActionPreference = "Stop"

$repoRoot = Split-Path -Parent $PSScriptRoot
Push-Location $repoRoot
try {
	Write-Host "=== Changed files ==="
	git status --short
} finally {
	Pop-Location
}

$ghDesktop = Join-Path $env:LOCALAPPDATA "GitHubDesktop\GitHubDesktop.exe"
if (-not (Test-Path $ghDesktop)) {
	throw "GitHub Desktop not found at: $ghDesktop"
}

Write-Host "Opening repository in GitHub Desktop..."
Start-Process -FilePath $ghDesktop -ArgumentList "`"$repoRoot`""
