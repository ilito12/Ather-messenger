# ============================================================================
#  Ather Messenger — SMOKE TEST v3 (штатные пути, без Admin REST)
#  1) SIGNUP через GoTrue (как приложение; авто-подтверждение почты включено)
#  2) RPC create_public_chat -> send_message_guarded
#  3) Чтение сообщения обратно через REST (проверка RLS + доставки)
#  4) Очистка: тестовый чат + тестовый юзер удаляются через SQL
#
#  Запуск:  .\scripts\smoke-test.ps1
# ============================================================================

$ErrorActionPreference = 'Stop'
$ProjectRef = 'xafgeschfbsowypcchjv'
$BaseUrl    = "https://$ProjectRef.supabase.co"
$Root       = "$PSScriptRoot\.."

function Get-HexName {
  $b = New-Object byte[] 6
  [System.Security.Cryptography.RandomNumberGenerator]::Create().GetBytes($b)
  return (($b | ForEach-Object { $_.ToString('x2') }) -join '')
}

function Invoke-Cli ([string]$CliLine) {
  $prev = $ErrorActionPreference
  $ErrorActionPreference = 'Continue'
  try { cmd /c $CliLine | Out-String } finally { $ErrorActionPreference = $prev }
}

# ── Publishable-ключ приложения (без вывода значения) ──────────────────────
$envSource = Get-Content "$Root\lib\constants\env.dart" -Raw
$Publishable = [regex]::Match($envSource, "defaultValue:\s*'(sb_publishable[^']+)'").Groups[1].Value
if (-not $Publishable) { Write-Host 'FAIL: no publishable key in env.dart' -ForegroundColor Red; exit 1 }

$Tag   = Get-HexName
$Email = "ather-smoke-$Tag@ather.local"
$Pass  = "Smk!$Tag"
$UserId = $null
$ChatId = $null
$Results = @()

try {
  # ── 1. Signup (создаём юзера штатным эндпоинтом) ──────────────────────────
  $body = @{ email = $Email; password = $Pass } | ConvertTo-Json
  $res = Invoke-RestMethod -Method Post -Uri "$BaseUrl/auth/v1/signup" `
    -Headers @{ apikey = $Publishable; 'Content-Type' = 'application/json' } -Body $body
  if (-not $res.access_token) { throw 'signup did not return a session' }
  $Jwt = $res.access_token
  $UserId = $res.user.id
  $Results += "signup + session OK ($UserId)"

  $Headers = @{
    apikey        = $Publishable
    Authorization = "Bearer $Jwt"
    'Content-Type' = 'application/json'
  }

  # ── 2. Создаём чат ────────────────────────────────────────────────────────
  $ChatId = Invoke-RestMethod -Method Post -Uri "$BaseUrl/rest/v1/rpc/create_public_chat" -Headers $Headers `
    -Body (@{ p_type = 'group'; p_title = "SMOKE $Tag"; p_username = "smoke_$Tag"; p_is_public = $false } | ConvertTo-Json)
  $Results += "chat created: $ChatId"

  # ── 3. Отправляем сообщение ───────────────────────────────────────────────
  Invoke-RestMethod -Method Post -Uri "$BaseUrl/rest/v1/rpc/send_message_guarded" -Headers $Headers `
    -Body (@{ p_chat_id = $ChatId; p_content = "SMOKE_TEST_PAYLOAD $Tag"; p_type = 'text' } | ConvertTo-Json) | Out-Null
  $Results += 'message sent: OK'

  # ── 4. Читаем обратно (RLS + доставка) ───────────────────────────────────
  Start-Sleep -Milliseconds 600
  $msgs = Invoke-RestMethod -Method Get -Uri "$BaseUrl/rest/v1/messages?chat_id=eq.$ChatId&select=content&limit=5" -Headers $Headers
  $delivered = ($msgs | ForEach-Object { $_.content }) -contains "SMOKE_TEST_PAYLOAD $Tag"
  if (-not $delivered) { throw 'message NOT found after send (RLS/delivery problem)' }
  $Results += 'message delivered: OK'

  Write-Host ''
  Write-Host '=== SMOKE TEST PASSED ===' -ForegroundColor Green
  $Results | ForEach-Object { Write-Host "  [OK] $_" -ForegroundColor Green }
  $global:SmokeExit = 0

} catch {
  Write-Host '=== SMOKE TEST FAILED ===' -ForegroundColor Red
  Write-Host "  $_" -ForegroundColor Red
  if ($_.Exception.Response) {
    try {
      $sr = New-Object System.IO.StreamReader($_.Exception.Response.GetResponseStream())
      Write-Host "  response body: $($sr.ReadToEnd())" -ForegroundColor Yellow
    } catch {}
  }
  $global:SmokeExit = 99

} finally {
  # ── Очистка: тестовый чат + тестовый юзер через SQL ──────────────────────
  try {
    $sql = "delete from public.chats where id = '$ChatId'; delete from public.profiles where id = '$UserId' and id in (select id from auth.users where email like 'ather-smoke-%'); delete from public.user_roles where user_id = '$UserId' and user_id in (select id from auth.users where email like 'ather-smoke-%'); delete from auth.users where id = '$UserId' and email like 'ather-smoke-%';"
    $f = "$env:TEMP\smoke_cleanup.sql"
    $sql | Set-Content $f -Encoding utf8
    Invoke-Cli "supabase db query -f `"$f`" --linked" | Out-Null
    Remove-Item $f -ErrorAction SilentlyContinue
    Write-Host '  [OK] cleanup done (test chat + test user removed)' -ForegroundColor DarkGray
  } catch {
    Write-Host "  [WARN] cleanup failed: $_" -ForegroundColor Yellow
  }
}
exit $global:SmokeExit
