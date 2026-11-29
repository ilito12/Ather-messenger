#!/usr/bin/env python3
"""Send a signed test webhook to donatex-webhook.

Usage (PowerShell):
  $env:DONATEX_WEBHOOK_SECRET = '...'
  python scripts/premium/test_webhook.py --message 'ATHER:...' --amount 149

Usage (bash):
  DONATEX_WEBHOOK_SECRET='...' \
    python scripts/premium/test_webhook.py --message 'ATHER:...' --amount 149

The message value is the `reference` returned by create-payment (also stored
in payments.provider_payment_id). Test only against a pending payment.
"""

from __future__ import annotations

import argparse
import hashlib
import hmac
import json
import os
import secrets
import sys
import time
import urllib.error
import urllib.request

DEFAULT_URL = (
    "https://xafgeschfbsowypcchjv.supabase.co/functions/v1/donatex-webhook"
)


def parse_args() -> argparse.Namespace:
    parser = argparse.ArgumentParser(description="Signed DonateX webhook test")
    parser.add_argument("--message", required=True, help="Payment reference: ATHER:...")
    parser.add_argument("--amount", required=True, type=float, help="Amount in RUB")
    parser.add_argument("--url", default=DEFAULT_URL, help="Webhook endpoint")
    parser.add_argument(
        "--secret",
        default=os.environ.get("DONATEX_WEBHOOK_SECRET", ""),
        help="HMAC secret (or set DONATEX_WEBHOOK_SECRET)",
    )
    parser.add_argument(
        "--transaction-id",
        default=f"test-{int(time.time())}-{secrets.token_hex(4)}",
        help="Unique provider transaction id",
    )
    parser.add_argument("--currency", default="RUB")
    parser.add_argument("--status", default="success")
    parser.add_argument(
        "--no-timestamp",
        action="store_true",
        help="Sign only the raw body (default also signs timestamp.body)",
    )
    return parser.parse_args()


def main() -> int:
    args = parse_args()

    if not args.secret:
        print("ERROR: set DONATEX_WEBHOOK_SECRET or pass --secret", file=sys.stderr)
        return 2

    payload = {
        "amount": args.amount,
        "currency": args.currency,
        "message": args.message,
        "status": args.status,
        "transaction_id": args.transaction_id,
        "type": "donation",
    }

    raw = json.dumps(payload, ensure_ascii=False, separators=(",", ":")).encode("utf-8")

    headers = {
        "Content-Type": "application/json",
        "User-Agent": "Ather-Webhook-Test/1.0",
    }

    signed_bytes = raw
    if not args.no_timestamp:
        timestamp = str(int(time.time()))
        headers["X-DonateX-Timestamp"] = timestamp
        signed_bytes = timestamp.encode("utf-8") + b"." + raw

    signature = hmac.new(
        args.secret.encode("utf-8"),
        signed_bytes,
        hashlib.sha256,
    ).hexdigest()
    headers["X-DonateX-Signature"] = f"sha256={signature}"

    request = urllib.request.Request(
        args.url,
        data=raw,
        headers=headers,
        method="POST",
    )

    print(f"POST {args.url}")
    print(f"message={args.message} amount={args.amount} tx={args.transaction_id}")

    try:
        with urllib.request.urlopen(request, timeout=30) as response:
            body = response.read().decode("utf-8", errors="replace")
            print(f"HTTP {response.status}")
            print(body)
            return 0 if 200 <= response.status < 300 else 1
    except urllib.error.HTTPError as error:
        body = error.read().decode("utf-8", errors="replace")
        print(f"HTTP {error.code}", file=sys.stderr)
        print(body, file=sys.stderr)
        return 1
    except urllib.error.URLError as error:
        print(f"Network error: {error.reason}", file=sys.stderr)
        return 1


if __name__ == "__main__":
    raise SystemExit(main())
