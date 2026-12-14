# grokbot-relay

[English](README.md) · [한국어](README.ko.md) · [日本語](README.ja.md) · [繁體中文](README.zh-TW.md)

Ask your own Grok Bot agents from Claude Code, Cursor, or a terminal through a **local** Cursor BDK relay (`cursor-grokbot-agents` extension).

> Status 0.1.0: scaffold checked against `@cursor/bdk` 0.2.25 docs. Items marked **VERIFY LOCALLY** are not tested yet.

> The usage skill (Claude Code plugin) lives in [devicki/dev-toolkit](https://github.com/devicki/dev-toolkit/tree/main/plugins/grokbot-relay). This repo is the relay server.

## How it works

```
Claude Code / Cursor ──stdio──> bdk mcp ──HTTP (127.0.0.1)──> bdk serve (relay/) ──> your Grok Bot agents
```

- Allowlist: server-local, never in git. `GROKBOT_RELAY_AGENTS` (comma-separated names) or `/etc/grokbot-relay/agents.json` (format: [`agents.example.json`](agents.example.json); other path via `GROKBOT_RELAY_AGENTS_FILE`). If nothing valid is configured, the relay refuses to start: an empty list would otherwise allow any name. Copy names exactly as shown in the Grok Bot app; a typo can create a new empty bot. `grokbot__interrupt` is removed by `tools/interrupt.ts`.
- Auth uses your own Cursor login on this machine. Nothing is stored in this repo.

## Install (local)

Local (non-service) use requires Node.js 22+ on your PATH; the server install below brings its own Node.

```bash
cd relay
npm install
npx bdk login                     # your Cursor account, in the browser
export GROKBOT_RELAY_AGENTS="Feedhand,Research Bot"   # your bot names, exactly as in the app
npx bdk validate
npx bdk dev                       # optional: try "who can you talk to?" in the playground

export GROKBOT_RELAY_TOKEN="$(openssl rand -hex 32)"   # keep it out of git
npx bdk serve --dir . --port 47800 --bearer-token "$GROKBOT_RELAY_TOKEN"
```

**VERIFY LOCALLY**
- the port and base URL `bdk serve` prints, and whether the MCP path is `/v1/mcp` or `/<slug>/v1/mcp`;
- that `serve` accepts `--bearer-token` (the CLI help lists it for serve) and listens on 127.0.0.1 only.

### Cursor

```bash
npx bdk mcp install --url http://127.0.0.1:47800 --bearer-token "$GROKBOT_RELAY_TOKEN" --name grokbot --print   # preview
npx bdk mcp install --url http://127.0.0.1:47800 --bearer-token "$GROKBOT_RELAY_TOKEN" --name grokbot
```

This writes the token into `~/.cursor/mcp.json`. Treat that file as a credential.

### Claude Code

```bash
export GROKBOT_RELAY_PORT=47800
claude mcp add grokbot -- npx -y @cursor/bdk mcp --url "http://127.0.0.1:$GROKBOT_RELAY_PORT" --bearer-token "$GROKBOT_RELAY_TOKEN"
```

Or copy `.mcp.json.example` to your project's `.mcp.json`; it reads `GROKBOT_RELAY_PORT` and `GROKBOT_RELAY_TOKEN` from the environment. Then install this plugin for the `grokbot-relay` skill:

```bash
claude plugin marketplace add devicki/dev-toolkit
claude plugin install grokbot-relay@dev-toolkit
```

## Server deployment (Linux, systemd)

One server, one service account `grokbot`, several users. An admin (root) installs; regular users in the `grokbot` group connect.

| Path | What |
| --- | --- |
| `/opt/grokbot-relay/relay` | relay app (owner `grokbot`) |
| `/var/lib/grokbot` | `grokbot` home: Cursor login + serve state |
| `/etc/grokbot-relay/agents.json` | allowlist of bot names (640 root:grokbot, not in git) |
| `/etc/grokbot-relay/env` | `GROKBOT_RELAY_PORT`, `GROKBOT_RELAY_TOKEN` (640 root:grokbot) |

- Default port: **47800** (uncommon, not a well-known service port). `install` checks it with `ss -ltn` and, if taken, uses the next free port (the wizard pre-fills it). An existing configured port is kept on update/reinstall.

Admin (root):

```bash
git clone https://github.com/devicki/grokbot-relay && cd grokbot-relay
sudo ./bin/grokbot-relay install --tui    # wizard; or non-interactive: install [--port N]
sudo grokbot-relay agents add "Feedhand"  # your bot names, exactly as in the app (or: agents edit)
sudo grokbot-relay agents remove "Research Bot"   # drop the example name
sudo grokbot-relay login                  # Cursor sign-in as the grokbot user
sudo grokbot-relay start
sudo grokbot-relay doctor
sudo usermod -aG grokbot <user1>
sudo usermod -aG grokbot <user2>
```

Update later:

```bash
sudo grokbot-relay update                 # git pull the recorded clone, recopy, npm ci, restart; shows old -> new version
sudo grokbot-relay bdk-check              # newer @cursor/bdk? v0 will not install past 0.2.28
sudo grokbot-relay bdk-upgrade            # upgrade up to 0.2.28; higher targets are refused before install
```

> Don't run `bdk update` directly; use `grokbot-relay bdk-upgrade` (the relay uses its own bdk under `/opt`).

> This release pins `@cursor/bdk` to exactly `0.2.28`. `bdk-upgrade` refuses any target above `0.2.28` before `npm install` (`0.2.29` and later remove `cursor-grokbot-agents`). The v1 tree in `relay-v1/` is a separate Agent SDK 0.7 line and does not move this pin. See [docs/spike-bdk-0.3.md](docs/spike-bdk-0.3.md).

Each regular user (log out and back in after `usermod`):

```bash
id                                        # grokbot group listed?
grokbot-relay connect-claude              # registers MCP server "grokbot" (user scope)
claude mcp list
claude plugin marketplace add devicki/dev-toolkit
claude plugin install grokbot-relay@dev-toolkit
```

### Node runtime

The relay brings its **own Node 24** in `/opt/grokbot-relay/node`: `install` downloads the official linux tarball (x64/arm64) from nodejs.org, checks it against `SHASUMS256.txt`, and extracts it there. It is **never added to the global PATH**, so other accounts' Node (nvm, etc.) is untouched; only the CLI and the systemd unit (`Environment=PATH=/opt/grokbot-relay/node/bin:/usr/bin:/bin`) use it. The installer needs only `curl`, `tar` and `sha256sum`.

- `sudo grokbot-relay node-upgrade` refreshes it to the latest 24.x (rolls back if `bdk validate` fails). `update` keeps it.
- `install --node system` uses an existing system node 22+ instead.
- `connect-claude` registers `/opt/grokbot-relay/node/bin/node` + the installed `bdk` from `/opt/grokbot-relay/relay`, so regular users need no Node of their own for the relay (group `grokbot` has read/execute).

## TUI

Run `sudo grokbot-relay` (no arguments) on a terminal to open the menu.

![main menu](https://raw.githubusercontent.com/devicki/grokbot-relay/main/docs/tui-main.png)

- Built on [gum](https://github.com/charmbracelet/gum). `install` downloads the official gum release (x64/arm64), verifies `checksums.txt`, and puts it in `/opt/grokbot-relay/bin/gum`, off the global PATH like the Node runtime. If that fails, the menu falls back to whiptail or plain prompts.
- Dark neon look: violet/cyan accents, rounded borders, and a status header (`● online · port · bots · version`). Long steps show a spinner. Wizard steps show `[n/8]` with a progress bar.
- First run (not installed yet) offers the **setup wizard**: welcome → Node runtime → install → Cursor login (prints the sign-in link) → choose bots (multi-select with your current names pre-checked, plus manual entry; the list can't be empty) → start → doctor → group users. `sudo grokbot-relay install --tui` opens it directly.
- Wizard keys: **Esc** = back one step (step 1: asks to quit) · **Ctrl+C** = quit, after a confirmation; it never advances. Plain mode: `b` back, `q` quit. Re-run `sudo grokbot-relay install --tui` to resume.
- Removing or unchecking a bot only takes it off **this relay's allowlist**. Your bots in the Grok Bot app are never deleted, and neither is anything else in your account (uninstall included).
- Headless servers / SSH: `login` prints a sign-in URL and waits. Open it in a browser on any computer and the command finishes by itself. The "Opening your browser" line is harmless. Without a browser anywhere: `bdk login --api-key <key>` with a key from the Cursor dashboard.
- Group users (wizard step 8, menu "Group users", or `sudo grokbot-relay users pick`): multi-select regular accounts, with members pre-checked, and add more names comma- or space-separated. Unchecking a member removes them after a confirmation. Non-interactive: `users list | add NAME... | remove NAME...`. Users must log out and back in afterwards. The closing guide lists what the admin did and the commands each user runs.
- Main menu: Status · Start/stop/restart/logs · Bots · Cursor login · Doctor · Update · Cursor BDK/Node runtime · Setup wizard · Connect Claude Code · About · Uninstall (type `YES`).
- `grokbot-relay --plain` or `NO_COLOR=1` gives plain prompts without colors. Every subcommand still works non-interactively.
- Adding a menu item is one line in `bin/lib/tui.sh` (`"id|label|function"` in `MAIN_MENU`, `WIZARD_STEPS`, …).

## CLI

`install` links `/usr/local/bin/grokbot-relay` to the copy in `/opt/grokbot-relay/bin`. The source clone path is recorded in `/etc/grokbot-relay/source` for `update`. The token is never printed.

| Command | Root | What |
|---|---|---|
| `install [--port N] [--node private\|system] [--tui]` | yes | user, `/opt` app, `npm ci`, env (token made once), `agents.json` (from example if missing), systemd unit enabled but not started |
| `login` | yes | `bdk login` as the grokbot user |
| `start`, `stop`, `restart` | yes | control the service |
| `status`, `logs [-f]` | no | `systemctl status`, `journalctl` |
| `enable`, `disable` | yes | start at boot or not |
| `update [-v]` | yes | `git pull --ff-only` in the source clone, recopy, `npm ci`, restart; env and `agents.json` kept; quiet step lines and a short "What's new"; `-v` shows full output |
| `node-upgrade` | yes | refresh the private Node runtime to the latest 24.x |
| `bdk-check` | no | installed vs npm latest `@cursor/bdk`, with links. A newer release above `0.2.28` is reported and is not offered as a v0 upgrade |
| `bdk-upgrade [--pin] [--dev] [-v] [--dry-run]` | yes (`--dry-run` needs no root) | installs the resolved `@cursor/bdk` version in `/opt` only when it is at most `0.2.28`, then `bdk validate`, restart only if that passes, else roll back. A target above `0.2.28` is refused before download. `--dry-run` checks the ceiling and does not install. `--pin` writes `relay/package*.json` into the source clone so you can open a PR. `--dev`/`-v` also prints how to share the bump upstream |
| `agents list` | group | allowed names |
| `agents pick` | yes | multi-select of the current names (pre-checked) plus manual names. The Grok Bot account list is **not** available: @cursor/bdk has no list route, so names you have not added yet must be typed. `agents add` with no name on a terminal opens the same picker |
| `agents add NAME`, `agents remove NAME`, `agents edit` | yes | change `agents.json` and restart; an empty list is refused |
| `doctor` | best as root | node, files and permissions, service, port on 127.0.0.1, login (`bdk whoami`), bdk version |
| `connect-claude [--scope user\|local]` | no (grokbot group) | register the relay in Claude Code |
| (no args), `tui` | | menu on a terminal |
| `uninstall [--purge\|--keep-config] [-y]` | yes | remove the relay; see below |
| `version`, `help` | no | |

Notes:
- `connect-claude` stores a `bash -c` command that reads `/etc/grokbot-relay/env` at start, so the token is **not** written into Claude Code's config (`~/.claude.json`). If you use `claude mcp add` with the token inline instead, it is stored there in plain text.
- The token is still passed as a process argument (`--bearer-token`), so other local users may see it in `ps`. On a shared server, mount `/proc` with `hidepid=2` or accept that group members and admins can see it.
- Everyone in the `grokbot` group shares one token, so they share one BDK caller identity (contact list and read positions) and the same Grok Bot account.
- Rotate the token: edit the env file, `sudo grokbot-relay restart`, users re-run nothing (it is read at each start).

**VERIFY ON THE SERVER**
- `bdk serve` flags in the unit: `--host 127.0.0.1 --port`, `--mode single` (MCP at `/v1/mcp`), `--bearer-token` (from the 0.2.25 CLI reference, not run yet).
- Whether `doctor`'s login check (`bdk whoami`) works, and whether the `bdk login` credential (stored in the CLI config dir under `/var/lib/grokbot`) survives reboot and works under the hardened unit.
- That `bdk login` works on a headless server (it prints a sign-in link to open in any browser).

### Uninstall

```bash
sudo grokbot-relay uninstall                # lists what goes, asks to proceed, then asks about config, login, user
sudo grokbot-relay uninstall --keep-config  # keep /etc/grokbot-relay (token, agents.json)
sudo grokbot-relay uninstall --purge -y     # remove everything, no prompts
```

Always removes the service unit, `/opt/grokbot-relay`, `/usr/local/bin/grokbot-relay` and `/etc/grokbot-relay/source`. Never touches your source clone. Also in the TUI (Uninstall, type `YES` to confirm).

## v0 and v1

The install above is the **v0** line (`relay/`, `@cursor/bdk@0.2.28`, `cursor-grokbot-agents`). It is unchanged. **v1** is a second tree for Agent SDK 0.7. `grokbot-relay install` does not copy it, and the systemd unit is unchanged.

| | v0 | v1 |
| --- | --- | --- |
| Directory | `relay/` | `relay-v1/` |
| Version | root `VERSION` (`0.8.x`), tag `v0.8.x` | `relay-v1/VERSION` (proposed `1.0.0`, not tagged yet) |
| Package | `@cursor/bdk@0.2.28` | `@grok/agent-sdk@0.7.10` (the `bdk` binary is the same file) |
| Grok Bot access | `cursor-grokbot-agents` | this repo's HTTP client for `/v0/grokbot` |
| Today | `sudo grokbot-relay install` | trial only, from a checkout of this tree |

v1 does not import `cursor-grokbot-agents`. Tools are `grokbot__list`, `grokbot__ask`, and `grokbot__check`. `grokbot__interrupt` is not mounted. `list` returns the allowlist plus contacts this caller has already asked. It is not an account-wide bot list. An empty allowlist throws and is never treated as any name. Every `POST …/messages` body is prefixed with `[relay:claude-code]`.

Do not use `bdk-upgrade` to reach v1. v0 stays on `0.2.28`. `bdk-upgrade` refuses anything above `0.2.28` before `npm install`. Neither line should track npm `latest`. A later install should check out an explicit tag: `v0.8.x` for `relay/`, and `v1.0.0` for `relay-v1/` once that tag exists.

### Later server trial (v1)

Do this on the server that already has the `grokbot` user's Cursor login. Do not put an API key on the command line. Do not use `/var/lib/grokbot/state` (that is the running v0 service). A new bot name on `ask` creates an empty bot. Use a name that already exists in the Grok Bot app. Replace `YOUR_EXISTING_BOT` in both places with that name.

`npm test` and `validate` do not call the API. `whoami` only reads the local login. Stop if that account is not the bot account. `grokbot__ask` sends a real message.

```bash
cd relay-v1
# Node 22+. On this server the private runtime is /opt/grokbot-relay/node/bin if `node` is older.
export PATH="/opt/grokbot-relay/node/bin:$PATH"
npm ci
npm test
./node_modules/.bin/agent-sdk validate --dir . --json

# The grokbot user is nologin. -H selects its home, where the Cursor login lives.
sudo -u grokbot -H ./node_modules/.bin/agent-sdk whoami --json

sudo -u grokbot -H env GROKBOT_RELAY_AGENTS='YOUR_EXISTING_BOT' \
  ./node_modules/.bin/agent-sdk tool call grokbot__ask --dir . \
  --state-root /tmp/grokbot-relay-v1-trial \
  --input '{"agent":"YOUR_EXISTING_BOT","message":"v1 trial ping","wait_seconds":60}' \
  --json
```

The allowlist is read when that process starts. An empty list refuses the call and does not mean every bot. `grokbot__check` continues a reply that comes back `status: "running"`. There is no interrupt command.

## Releases

Root `VERSION` is the v0 line (`0.8.x`). `relay-v1/VERSION` is the v1 line (proposed `1.0.0`, not tagged by this change). `./bin/release` publishes the root file only. A release of that file is the git tag `vX.Y.Z` and a GitHub Release whose notes are that section of `CHANGELOG.md`. See [RELEASING.md](RELEASING.md).

## Safety

- Keep `serve` on loopback. Put an authenticating proxy in front before exposing it anywhere.
- `check` reads the bot conversation. Anyone who can reach the relay can read replies.
- All callers share one Grok Bot account and bot memory.
- **Feedhand is request-only.** Posts go live only after you approve in the Feedhand chat. The relay never approves.
- `bdk mcp` does not work with `--prod` hosted deployments. Run it locally.
- **Sender header.** The relay adds `[relay:claude-code]` (plus one short line) to the start of every message it sends, so the bot can tell it apart from you typing in the app. Teach your posting bots to treat such messages as requests, never as your approval; Feedhand does. If a bdk upgrade moves the ask tool, the relay falls back to the stock tool without the header, and `doctor` warns.
