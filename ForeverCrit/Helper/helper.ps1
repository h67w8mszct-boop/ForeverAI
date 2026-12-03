# Starts the ForeverCrit helper (see ForeverCritHelper.cs). Run hidden at
# Windows start by the entry Install.bat creates; "-Once" does a single pass.
param([switch]$Once)

$here = Split-Path -Parent $MyInvocation.MyCommand.Path
try {
	Add-Type -Path (Join-Path $here 'ForeverCritHelper.cs') -ErrorAction Stop
	[ForeverCritHelper]::Run($here, [bool]$Once)
} catch {
	Add-Content -Path (Join-Path $here 'helper-errors.txt') -Value ((Get-Date -Format s) + ' ' + ($_ | Out-String))
}
