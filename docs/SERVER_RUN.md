# Running the ChessMind server for personal use

The server (FastAPI + SQLite, `server/`) powers sync, online play with a
friend, Friends Rivalry, clubs, daily-puzzle stats and cloud Stockfish
analysis. For two people it runs comfortably on any Windows PC.

## One command (Windows)

```powershell
powershell -ExecutionPolicy Bypass -File server\run_local.ps1
```

On first run it:

1. creates `server\.venv` and installs `server\requirements-local.txt`
   (needs Python 3.11–3.14 from python.org);
2. loads optional secrets from `server\.env` (never printed);
3. finds Stockfish in `server\data\stockfish\` (any `stockfish*.exe`, searched
   recursively) or on `PATH`;
4. seeds ~180k puzzles into `server\data\chessmind.db` from the app's bundled
   `chessmind\assets\data\chessmind_local.db.gz`;
5. starts uvicorn on `0.0.0.0:8090` and prints the addresses your phone can use.

Options: `-Port 8095`, `-LocalOnly` (bind 127.0.0.1), `-StockfishPath C:\path\stockfish.exe`,
`-DataDir D:\chessmind-data`, `-SkipInstall`, `-NoPuzzleImport`.

Everything the server writes lives in `server\data\` (git-ignored). Back up
`chessmind.db` to keep accounts, games and rivalries.

### Stockfish

Download `stockfish-windows-x86-64-*.zip` from the official releases page
(<https://github.com/official-stockfish/Stockfish/releases>), check its SHA-256
against the digest shown on the release (`Get-FileHash file.zip`), and unzip it
into `server\data\stockfish\`. Without Stockfish `/v1/health` reports
`"status": "degraded"`; everything except cloud analysis/bot keeps working.

## Connecting the phone

In the app: **Settings → Server URL**, enter one of the printed addresses,
e.g. `http://192.168.1.20:8090`. Both of you must use the *same* server.

* **Same Wi-Fi (LAN):** use the PC's LAN address. If the phone cannot reach it,
  allow the port once from an *administrator* PowerShell:
  `New-NetFirewallRule -DisplayName 'ChessMind 8090' -Direction Inbound -Protocol TCP -LocalPort 8090 -Action Allow -Profile Private`
  (make sure the Wi-Fi network is set to *Private* in Windows).
* **Anywhere, via Tailscale (recommended for playing your friend from home):**
  install Tailscale on the PC and both phones, sign in to the same tailnet (or
  share the PC with your friend's account), then use the PC's Tailscale address
  `http://100.x.y.z:8090` (`tailscale ip -4`; the script prints it). Traffic is
  end-to-end encrypted by Tailscale, nothing is exposed to the internet, and the
  firewall rule above also covers it. Optional: `tailscale serve --bg 8090`
  gives you an `https://<pc-name>.<tailnet>.ts.net` URL.
* Do **not** port-forward the server to the public internet; it is meant for
  you and your friend.

The app keeps working offline; when the server is unreachable online features
simply show a connection message and sync resumes later.

## Environment variables

`run_local.ps1` sets the first group automatically.

| Variable | Default (run_local) | Purpose |
|---|---|---|
| `CHESSMIND_DB_PATH` | `server\data\chessmind.db` | SQLite file (created + migrated on start) |
| `STOCKFISH_PATH` | auto-detected | Stockfish executable |
| `CHESSMIND_PUBLIC_ORIGIN` | `http://<tailscale-or-LAN-ip>:<port>` | base of "share game" links |
| `CHESSMIND_TRUSTED_PROXIES` | `127.0.0.1,::1` | only these may set `X-Forwarded-For` |
| `MAX_CONCURRENT_ANALYSES` | `2` | parallel Stockfish searches (others queue) |
| `STOCKFISH_HASH_MB` | `64` | hash per engine |
| `MAX_ENGINE_QUEUE` | `12` | queued analyses before `503 ENGINE_BUSY` |
| `RATE_LIMIT_RPM` | `240` | per-user requests/minute |
| `CHESSMIND_SESSION_TTL_DAYS` | `30` | login session lifetime |
| `SOVEREIGN_AI_API_KEY` / `SOVEREIGN_AI_BASE_URL` / `SOVEREIGN_AI_MODEL` | unset | AI coach (OpenAI-compatible); put them in `server\.env` |
| `SMTP_HOST`, `SMTP_PORT`, `SMTP_USER`, `SMTP_PASSWORD`, `SMTP_FROM_EMAIL` | unset | e-mailed password-reset codes |
| `CHESSMIND_EXPOSE_DEV_RESET_CODE` | off | **dev only**: returns reset codes in the API response |
| `GOOGLE_OAUTH_CLIENT_ID`, `APPLE_CLIENT_ID` | unset | social sign-in |
| `CHESSMIND_CORS_ORIGINS` | production origin | extra browser origins (localhost is always allowed) |

Without SMTP, a forgotten password is recovered with the **recovery code**
shown once when the account was created, so keep it somewhere safe.

## Health check & logs

* `http://127.0.0.1:8090/v1/health` → `status`, `stockfish_ready`,
  `puzzles_count`, `mp_active_games`.
* Logs go to the console window; redirect if you want a file:
  `... run_local.ps1 *> server\data\server.log`.

## Running without the script

```bash
cd server
python -m venv .venv && .venv/Scripts/pip install -r requirements-local.txt
python scripts/import_local_content.py --dst data/chessmind.db     # optional, puzzles
CHESSMIND_DB_PATH=data/chessmind.db STOCKFISH_PATH=/path/to/stockfish PYTHONPATH=. \
  .venv/Scripts/python -m uvicorn app.main:app --host 0.0.0.0 --port 8090 --ws-ping-interval 25
```

Docker (`server/Dockerfile`, `docker-compose.yml`) is the production setup
and uses the pinned `requirements.txt`.

## Tests

```bash
cd server
CHESSMIND_DB_PATH=/tmp/import.db python -m pytest -q
```

`CHESSMIND_DB_PATH` must point to a writable file because `app.main` builds a
default app at import time.
