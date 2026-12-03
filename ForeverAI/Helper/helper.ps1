# Starts the ForeverAI helper (see ForeverAIHelper.cs). Run hidden at Windows
# start by the entry Install.bat creates.
$here = Split-Path -Parent $MyInvocation.MyCommand.Path
try {
	# The key is encrypted for this Windows user and kept outside the addon folder.
	$secure = Get-Content (Join-Path $env:APPDATA 'ForeverAI\key.txt') -ErrorAction Stop | ConvertTo-SecureString -ErrorAction Stop
	$key = (New-Object System.Net.NetworkCredential('', $secure)).Password
	Add-Type -Path (Join-Path $here 'ForeverAIHelper.cs') -ReferencedAssemblies System.Web.Extensions -ErrorAction Stop
	[ForeverAIHelper]::Run($here, $key, $false)
} catch {
	Add-Content -Path (Join-Path $here 'helper-errors.txt') -Value ((Get-Date -Format s) + ' ' + ($_ | Out-String))
}
