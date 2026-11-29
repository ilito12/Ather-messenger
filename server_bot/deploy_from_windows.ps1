# Ather bots — deploy from Windows to the home server over SSH.
#
#   .\deploy_from_windows.ps1
#   .\deploy_from_windows.ps1 -Host 192.168.1.5 -User ilito12 -Key "$env:USERPROFILE\.ssh\ather_bot"
#
# Requires OpenSSH client (ssh.exe / scp.exe), which ships with Windows 10+.
param(
    [string]$TargetHost = "192.168.1.5",
    [string]$SshUser = "ilito12",
    [string]$Key = "$env:USERPROFILE\.ssh\ather_bot",
    [string]$SudoPass = "4850",
    [int]$Port = 22
)

$ErrorActionPreference = "Stop"
$src = Split-Path -Parent $MyInvocation.MyCommand.Path

$sshArgs = @(
    "-i", $Key,
    "-o", "StrictHostKeyChecking=accept-new",
    "-o", "BatchMode=yes",
    "-o", "ConnectTimeout=10",
    "-p", "$Port"
)
$target = "$SshUser@$TargetHost"

Write-Host "==> checking $target : $Port" -ForegroundColor Cyan
$reachable = Test-NetConnection -ComputerName $TargetHost -Port $Port -InformationLevel Quiet -WarningAction SilentlyContinue
if (-not $reachable) {
    throw "host $TargetHost : $Port is not reachable — server is offline or sshd is down"
}

$files = @(
    "bot.py",
    "user_bot.py",
    "requirements.txt",
    "ather_bot.service",
    "ather_user_bot.service",
    "deploy_both_bots.sh"
)

Write-Host "==> uploading $($files.Count) files" -ForegroundColor Cyan
foreach ($file in $files) {
    $path = Join-Path $src $file
    if (-not (Test-Path $path)) { throw "missing local file: $path" }
    & scp.exe @sshArgs $path "${target}:~/" 2>&1 | Out-Null
    if ($LASTEXITCODE -ne 0) { throw "scp failed for $file" }
    Write-Host "    $file"
}

Write-Host "==> running deploy_both_bots.sh" -ForegroundColor Cyan
$remote = "cd ~ && chmod +x deploy_both_bots.sh && SUDO_PASS='$SudoPass' TELEGRAM_USER_BOT_TOKEN='8935657669:AAFkbKcQAyZODTN3APFJ1SW34Nzoy91Fd8A' bash deploy_both_bots.sh"
& ssh.exe @sshArgs $target $remote
if ($LASTEXITCODE -ne 0) { throw "remote deploy failed with exit code $LASTEXITCODE" }

Write-Host "==> verifying services" -ForegroundColor Cyan
& ssh.exe @sshArgs $target "systemctl is-active ather_bot ather_user_bot; systemctl show -p NRestarts ather_bot ather_user_bot; journalctl -u ather_bot -n 20 --no-pager | tail -n 20"
