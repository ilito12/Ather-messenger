# =============================================================================
#  Ather Messenger — Block 1 deployment (Premium / DonateX / Telegram)
#  PowerShell equivalent of deploy_premium.sh.
#
#  Usage:
#    $env:DONATEX_WEBHOOK_SECRET = '...'
#    $env:TELEGRAM_BOT_TOKEN     = '123456:AA...'
#    $env:TELEGRAM_OWNER_CHAT_ID = '123456789'
#    .\scripts\premium\deploy_premium.ps1
# =============================================================================
$ErrorActionPreference = 'Stop'

$RootDir = Resolve-Path (Join-Path $PSScriptRoot '..\..')
Set-Location $RootDir

$ProjectRef = if ($env:SUPABASE_PROJECT_REF) { $env:SUPABASE_PROJECT_REF } else { 'xafgeschfbsowypcchjv' }
$DonationUrl = if ($env:DONATEX_DONATION_URL) { $env:DONATEX_DONATION_URL } else { 'https://donatex.gg/donate/1l1t0' }
$AllowToken = if ($env:DONATEX_ALLOW_TOKEN_AUTH) { $env:DONATEX_ALLOW_TOKEN_AUTH } else { 'false' }
$RequireAmount = if ($env:DONATEX_REQUIRE_AMOUNT) { $env:DONATEX_REQUIRE_AMOUNT } else { 'true' }

if (-not $env:DONATEX_WEBHOOK_SECRET) { throw 'Set DONATEX_WEBHOOK_SECRET first.' }
if (-not $env:TELEGRAM_BOT_TOKEN) { throw 'Set TELEGRAM_BOT_TOKEN first.' }
if (-not $env:TELEGRAM_OWNER_CHAT_ID) { throw 'Set TELEGRAM_OWNER_CHAT_ID first.' }

if (-not (Get-Command supabase -ErrorAction SilentlyContinue)) {
    throw 'Supabase CLI is not installed.'
}

Write-Host '==> Linking project' -ForegroundColor Cyan
supabase link --project-ref $ProjectRef

Write-Host '==> Applying database migrations' -ForegroundColor Cyan
supabase db push --project-ref $ProjectRef

Write-Host '==> Setting Edge Function secrets' -ForegroundColor Cyan
supabase secrets set --project-ref $ProjectRef `
    "DONATEX_WEBHOOK_SECRET=$env:DONATEX_WEBHOOK_SECRET" `
    "DONATEX_DONATION_URL=$DonationUrl" `
    "DONATEX_ALLOW_TOKEN_AUTH=$AllowToken" `
    "DONATEX_REQUIRE_AMOUNT=$RequireAmount" `
    "TELEGRAM_BOT_TOKEN=$env:TELEGRAM_BOT_TOKEN" `
    "TELEGRAM_OWNER_CHAT_ID=$env:TELEGRAM_OWNER_CHAT_ID"

Write-Host '==> Deploying create-payment' -ForegroundColor Cyan
supabase functions deploy create-payment --project-ref $ProjectRef

Write-Host '==> Deploying donatex-webhook' -ForegroundColor Cyan
supabase functions deploy donatex-webhook --no-verify-jwt --project-ref $ProjectRef

Write-Host ''
Write-Host 'Done.' -ForegroundColor Green
Write-Host "Webhook URL: https://$ProjectRef.supabase.co/functions/v1/donatex-webhook"
Write-Host 'Configure this URL and DONATEX_WEBHOOK_SECRET in the DonateX dashboard.'
