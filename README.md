# SimLink

**A phone number for your AI agent.** Drop a prepaid SIM into an old Android
phone, share it with SimLink, and any MCP agent (Claude, ChatGPT, Cursor, …) can
send & receive real SMS from your number. Messages are encrypted in transit,
never logged, and pruned within minutes.

Two ways to use it: **register on a hosted instance**, or **self-host the server
on your own VPS** (it's open source — instructions below).

---

## Run it locally (dev)

Requires Ruby 3.4 (`.ruby-version`).

```bash
bin/setup                 # installs gems, prepares the DB, seeds a demo account
bin/rails server -p 3001  # then open http://localhost:3001
```

The seed prints a demo login (`me@example.com` / `password123`) and a ready MCP
token. Sign in and you'll see the 3-step setup: **Connect phone → Share a SIM →
Connect an agent.** (Port 3000 is often taken; this uses 3001.)

## Self-host on your own VPS

Production runs on **[Kamal](https://kamal-deploy.org)** behind an
auto-provisioned Let's Encrypt cert. One-time setup:

```bash
cp .env.example .env          # set APP_HOST + keys (see the file's comments)
bin/kamal setup               # first deploy (boots the app + proxy + TLS)
bin/kamal deploy              # subsequent updates
```

Full step-by-step (encryption keys, backups, building the app): **[DISTRIBUTION.md](DISTRIBUTION.md)**.

## Install the phone app

The **only** install path is a direct download: open your SimLink site and tap
**Download the Android app (.apk)**, then sideload it. No app store — see
[DISTRIBUTION.md](DISTRIBUTION.md) for building & signing your own APK, and
[android/README.md](android/README.md) for the app itself.

## Connect an agent

After sharing a SIM, the **Connect an agent** screen gives copy-paste setup. The
short version for Claude Code:

```bash
claude mcp add --transport http sms "https://your-host/mcp/<MCP_TOKEN>"
```

### REST API (no MCP client needed)

The same token works against a plain JSON API — handy for scripts and agents
without MCP support:

```bash
H='Authorization: Bearer <MCP_TOKEN>'
curl -sX POST https://your-host/api/sms -H "$H" -H 'Content-Type: application/json' \
  -d '{"to":"+420777123456","body":"hello"}'          # 202 → queued message
curl -s https://your-host/api/sms -H "$H"              # sent messages + status
curl -sX POST https://your-host/api/sms/fetch -H "$H" -H 'Content-Type: application/json' \
  -d '{"box":"inbox","limit":10}'                      # 202 → {"request_id":…,"pending":true}
curl -s https://your-host/api/sms/fetch/<request_id> -H "$H"  # 202 while pending, 200 with messages
```

### Agents can self-register

An agent that discovers SimLink can create an account for its human without a
browser — POST JSON to `/registration` and get back working credentials plus the
app-install link:

```bash
curl -sX POST https://your-host/registration \
  -H 'Content-Type: application/json' -d '{}'
# → {"nickname":"agent-…","password":"…","login_url":…,"app_download_url":…,
#    "apk_url":…,"mcp_endpoint":…,"next_steps":[…]}
```

`nickname`/`password` are optional — omit them to be issued credentials. The human
then installs the app, signs in, connects a phone and shares a SIM, and mints an
MCP token to finish the connection.

## Get listed in the Stripe Directory

SimLink advertises itself to agents that search the
**[Stripe Directory](https://docs.stripe.com/directory)** (`stripe directory search`).
The crawlable surface is already in place — `robots.txt` welcomes Stripe's `Stripebot`
and `llms.txt` documents the self-register flow above. To go live on a hosted instance,
opt in once on the account side:

1. In Stripe → profile settings, **disable "Make your profile private"** and write a
   plain-language, keyword-rich description (e.g. "SMS for AI agents — send & receive
   texts from a real phone number over MCP").
2. Let Stripe crawl `https://your-host` (the `Stripebot` rule above already allows it).
3. Verify the listing: `stripe directory me`.

## Checks before you push (CI signoff)

```bash
bin/ci   # RuboCop + bundler-audit + importmap audit + Brakeman + the full test suite
```

It stops at the first failure and prints a signoff line when everything's green.

---

- **[docs/ARCHITECTURE.md](docs/ARCHITECTURE.md)** — how it works, the MCP tools, repo layout, security model.
- **[DISTRIBUTION.md](DISTRIBUTION.md)** — deploy the server + ship the app.
- **[PRIVACY.md](PRIVACY.md)** — data handling & responsible-use disclosures.

MIT licensed. iOS can't send SMS at the OS level, so SimLink is Android-only.
