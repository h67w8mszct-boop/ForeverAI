# Asks for the Gemini API key and sets the helper up to start with Windows, or
# removes both with -Remove. Called by Install.bat and Uninstall.bat.
param([switch]$Remove)

$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$addon = Split-Path -Parent $here
$startup = Join-Path ([Environment]::GetFolderPath('Startup')) 'ForeverAIHelper.vbs'
$keyDir = Join-Path $env:APPDATA 'ForeverAI'
$keyFile = Join-Path $keyDir 'key.txt'

function Get-AIHelper {
	Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" |
		Where-Object { $_.CommandLine -like '*\ForeverAI\Helper\helper.ps1*' }
}
function Stop-AIHelper {
	Get-AIHelper | ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
}

if ($Remove) {
	Stop-AIHelper
	Remove-Item $startup, $keyFile -Force -ErrorAction SilentlyContinue
	Write-Host 'The helper is stopped, no longer starts with Windows, and the saved key is gone.'
	Write-Host 'You can now delete the ForeverAI folder and all ForeverAI_Answer folders.'
	exit 0
}

if ($addon -notlike '*\Interface\AddOns\ForeverAI') {
	Write-Host 'Move the "ForeverAI" folder into World of Warcraft\_forever_\Interface\AddOns first.' -ForegroundColor Yellow
	exit 1
}

Write-Host 'ForeverAI needs a free Google Gemini API key.'
Write-Host 'Get one at https://aistudio.google.com/apikey (sign in, "Create API key", copy it).'
Write-Host 'On the free tier Google may use what you send to improve its products.'
Write-Host ''
$secure = Read-Host 'Paste the key (right-click pastes) and press Enter; empty keeps the saved key' -AsSecureString
if ($secure.Length -gt 0) {
	$plain = (New-Object System.Net.NetworkCredential('', $secure)).Password.Trim()
	New-Item -ItemType Directory -Force $keyDir | Out-Null
	ConvertTo-SecureString $plain -AsPlainText -Force | ConvertFrom-SecureString | Set-Content $keyFile -Encoding ASCII
} elseif (-not (Test-Path $keyFile)) {
	Write-Host 'No key given, nothing installed.' -ForegroundColor Yellow
	exit 1
}

Stop-AIHelper
$script = Join-Path $here 'helper.ps1'
$command = 'powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "' + $script + '"'
$vbs = 'CreateObject("WScript.Shell").Run "' + $command.Replace('"', '""') + '", 0, False'
Set-Content -Path $startup -Value $vbs -Encoding Unicode
Start-Process wscript.exe -ArgumentList ('"' + $startup + '"')
Start-Sleep -Seconds 5
if (Get-AIHelper) {
	Write-Host 'Done. The helper is running and starts with Windows.' -ForegroundColor Green
	Write-Host 'Restart the game completely once, then click the ForeverAI (book) minimap button or type /fai.'
} else {
	Write-Host 'The helper did not start.' -ForegroundColor Yellow
	$log = Join-Path $here 'helper-errors.txt'
	if (Test-Path $log) { Get-Content $log -Tail 15 }
	exit 1
}
