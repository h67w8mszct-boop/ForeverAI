# Sets the ForeverCrit helper up to start with Windows, or removes it again
# with -Remove. Called by Install.bat and Uninstall.bat in the addon folder.
param([switch]$Remove)

$here = Split-Path -Parent $MyInvocation.MyCommand.Path
$addon = Split-Path -Parent $here
$startup = Join-Path ([Environment]::GetFolderPath('Startup')) 'ForeverCritHelper.vbs'
$shortcut = Join-Path ([Environment]::GetFolderPath('Desktop')) 'ForeverCrit Records.lnk'

function Stop-Helper {
	Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" |
		Where-Object { $_.CommandLine -like '*ForeverCrit*helper.ps1*' } |
		ForEach-Object { Stop-Process -Id $_.ProcessId -Force -ErrorAction SilentlyContinue }
}

if ($Remove) {
	Stop-Helper
	Remove-Item $startup, $shortcut -Force -ErrorAction SilentlyContinue
	Write-Host 'The ForeverCrit helper is stopped and no longer starts with Windows.'
	Write-Host 'You can now delete the ForeverCrit folder.'
	exit 0
}

# The folder has to sit where the game looks for addons.
$addons = Split-Path -Parent $addon
$ok = (Test-Path (Join-Path $addon 'ForeverCrit.toc')) -and
	((Split-Path -Leaf $addon) -eq 'ForeverCrit') -and
	((Split-Path -Leaf $addons) -eq 'AddOns') -and
	((Split-Path -Leaf (Split-Path -Parent $addons)) -eq 'Interface')
if (-not $ok) {
	Write-Host 'This folder is not in the right place yet.' -ForegroundColor Yellow
	Write-Host 'Move the whole "ForeverCrit" folder into'
	Write-Host '    World of Warcraft\_forever_\Interface\AddOns'
	Write-Host 'so that this file is at ...\Interface\AddOns\ForeverCrit\Install.bat, then run Install.bat again.'
	Write-Host "It is now at: $addon"
	exit 1
}

# The helper writes into the addon folder; make sure it may.
try {
	$probe = Join-Path $here 'write-test.tmp'
	Set-Content -Path $probe -Value 'x' -ErrorAction Stop
	Remove-Item $probe -Force
} catch {
	Write-Host 'Windows does not let this account write into the addon folder:' -ForegroundColor Yellow
	Write-Host "    $addon"
	Write-Host 'Right-click the World of Warcraft folder, Properties, Security, and give "Users" full control, then run Install.bat again.'
	exit 1
}

Stop-Helper

$script = Join-Path $here 'helper.ps1'
$command = 'powershell.exe -NoProfile -ExecutionPolicy Bypass -WindowStyle Hidden -File "' + $script + '"'
$vbs = 'CreateObject("WScript.Shell").Run "' + $command.Replace('"', '""') + '", 0, False'
Set-Content -Path $startup -Value $vbs -Encoding Unicode

# The page has to exist before a shortcut can point to it.
& powershell.exe -NoProfile -ExecutionPolicy Bypass -File $script -Once
$page = Join-Path $here 'ForeverCrit Records.html'
if (Test-Path $page) {
	$link = (New-Object -ComObject WScript.Shell).CreateShortcut($shortcut)
	$link.TargetPath = $page
	$link.Save()
}

Start-Process wscript.exe -ArgumentList ('"' + $startup + '"')
Start-Sleep -Seconds 3
$running = Get-CimInstance Win32_Process -Filter "Name='powershell.exe'" |
	Where-Object { $_.CommandLine -like '*ForeverCrit*helper.ps1*' }
if ($running) {
	Write-Host 'ForeverCrit is installed.' -ForegroundColor Green
	Write-Host 'The helper is running now and starts with Windows from here on.'
	Write-Host 'In the game: /fcrit opens the list, its "Update" button brings in every hit.'
	Write-Host 'If the game was open while you copied the folder, restart the game once.'
} else {
	Write-Host 'The helper did not start.' -ForegroundColor Yellow
	$log = Join-Path $here 'helper-errors.txt'
	if (Test-Path $log) { Get-Content $log -Tail 15 }
	exit 1
}
