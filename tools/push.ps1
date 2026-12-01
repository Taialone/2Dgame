param(
	[string]$Message = "Update solid-exterior buildings, portal interiors, and occluded silhouette"
)

$ErrorActionPreference = "Stop"

$repoRoot = Split-Path -Parent $PSScriptRoot
Push-Location $repoRoot
try {
	$branch = (git rev-parse --abbrev-ref HEAD).Trim()
	if ([string]::IsNullOrWhiteSpace($branch)) {
		throw "Cannot determine current git branch."
	}

	Write-Host "=== Git status ($branch) ==="
	git status --short

	git add -A
	$staged = git diff --cached --name-only
	if (-not [string]::IsNullOrWhiteSpace(($staged -join ""))) {
		git commit -m $Message
	} else {
		Write-Host "No new changes to commit."
	}

	Write-Host "=== Pushing to origin/$branch ==="
	git push origin $branch
	Write-Host "DONE."
} finally {
	Pop-Location
}
