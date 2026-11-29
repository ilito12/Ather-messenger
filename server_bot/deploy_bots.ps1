Import-Module Posh-SSH -Force

$HostIP  = "192.168.1.6"
$SshUser = "ilito12"
$Pass    = "4850"
$Local   = "D:\Project\ather_messenger\server_bot\aiogram"

$cred = New-Object System.Management.Automation.PSCredential($SshUser, (ConvertTo-SecureString $Pass -AsPlainText -Force))

Write-Host "==> connecting $SshUser@$HostIP" -ForegroundColor Cyan
$s = New-SSHSession -ComputerName $HostIP -Port 22 -Credential $cred -AcceptKey -ConnectionTimeout 20
$sid = $s.SessionId
Write-Host "    session=$sid"

$files = @("botlib.py", "ui.py", "release_widget.py", "version_widget.py",
           "server_bot.py", "user_bot.py", "requirements.txt",
           "ather_bot.service", "ather_user_bot.service", "deploy.sh")

$targets = @{
    "botlib.py"            = @("ather_bot", "ather_user_bot")
    "ui.py"                = @("ather_bot", "ather_user_bot")
    "release_widget.py"    = @("ather_bot")
    "version_widget.py"    = @("ather_user_bot")
    "server_bot.py"        = @("ather_bot")
    "user_bot.py"          = @("ather_user_bot")
    "requirements.txt"     = @("ather_bot", "ather_user_bot")
    "ather_bot.service"    = @("ather_bot")
    "ather_user_bot.service" = @("ather_user_bot")
    "deploy.sh"            = @("ather_bot")
}

Write-Host "==> uploading" -ForegroundColor Cyan
foreach ($dir in @("ather_bot", "ather_user_bot")) {
    Invoke-SSHCommand -SessionId $sid -Command "mkdir -p ~/$dir/aiogram" | Out-Null
}

foreach ($f in $files) {
    $src = Join-Path $Local $f
    if (-not (Test-Path $src)) { throw "missing $src" }
    foreach ($dir in $targets[$f]) {
        $dest = "/home/$SshUser/$dir/aiogram"
        Set-SCPItem -ComputerName $HostIP -Credential $cred -Path $src -Destination $dest -AcceptKey | Out-Null
        Write-Host "    $dir/aiogram/$f"
    }
}

Write-Host "==> running deploy.sh" -ForegroundColor Cyan
$r = Invoke-SSHCommand -SessionId $sid -Command "chmod +x ~/ather_bot/aiogram/deploy.sh && SUDO_PASS='$Pass' bash ~/ather_bot/aiogram/deploy.sh" -TimeOut 600
$r.Output
if ($r.Error) { Write-Host $r.Error -ForegroundColor Yellow }
