# Technical Debt

Known gaps and pending decisions. Each entry must be re-evaluated on its date or event.

## Quality

[NOTE][Debt][quality/lefthook] `source: feat/update` — lefthook not installed.
No git hook runs ShellCheck before a commit, so the "run ShellCheck before each commit" rule (see README, Development) depends on manual discipline.
Proposal: add `lefthook.yml` with a `pre-commit` hook running `shellcheck pwhich.sh install.sh uninstall.sh`.
Risk: low — a missed run can only let a style or minor bug reach a PR.
Re-evaluate: 2026-12 or on the next change to a shell script.

[NOTE][Debt][quality/gitleaks] `source: feat/update` — gitleaks not installed, no `.gitleaks.toml`.
Nothing scans staged files or git history for secrets. The project holds no secrets today (no `.env`, no credentials).
Proposal: add `.gitleaks.toml` (`useDefault = true`) and wire `gitleaks protect --staged --redact --exit-code=1` as a lefthook pre-commit hook, together with the ShellCheck hook above.
Risk: low — no secret is handled by the project; this is a safety net for future changes.
Re-evaluate: 2026-12 or on the first config or credential file added to the repo.

## Features

Goal: answer "how did I install this application, and how do I update it?" reliably. `pwhich` gives a verdict on the origin (package ownership first, name search as a fallback) and an update hint for each known origin (APT, Snap, Flatpak, AppImage, npm, nvm, pipx, cargo, rustup, manual install).

[NOTE][Debt][feature/install-history] `source: feat/update` — optional extra context for APT packages.
Proposal: tell whether the package was installed manually or pulled in as a dependency (`apt-mark showmanual`), and show the install date from `/var/log/apt/history.log`.
Risk: none — nice-to-have.
Re-evaluate: 2027-01.

### Design rules for origin detection and update hints

Apply to `detect_origin`, `detect_by_path`, `update_hint` and the verdict line. A wrong verdict is worse than no verdict, and hint texts go stale.

[NOTE][Debt][feature/detection-reliability] `source: feat/update` — path-based detection is approximate (moved binary, custom symlink).
Rules:
1. Trust order — authoritative sources first, path guessing last:
   1) `dpkg -S <real path>` (APT states ownership itself) — certain.
   2) The manager confirms the install: `snap list`, `flatpak list`, `npm ls -g`, `pipx list`, `cargo install --list` — certain.
   3) The path (`/opt`, `~/.local/bin`, `*.AppImage`) — probable only.
2. Three confidence levels, never an unqualified guess: `✅` certain, `🟡` probable (path-based), `❓` unknown. Prefer "Origin unknown" to a wrong verdict.
3. Show the evidence next to the verdict (e.g. "confirmed by dpkg -S" or "based on path /opt/…") so the user can check it.
4. On conflicting sources (e.g. Firefox: APT wrapper package + snap), list all of them and explain the link instead of picking one.
5. Keep the classification in one function that takes a path and returns an origin, so it can be tested with a table of cases (`/snap/bin/x` → Snap, `/opt/x` → manual…). Adding tests is a separate decision: the project roadmap does not require them yet.
Risk: medium for a public tool (misleading verdict), low for personal use.
Re-evaluate: when adding a new origin.

[NOTE][Debt][feature/hint-maintenance] `source: feat/update` — update hint texts can become outdated if a tool changes its update command.
Rules:
1. Keep every hint text in one place (one table or function at the top of the script): a changed command means a single edit.
2. For origins with no stable command (AppImage, `/opt`), describe the principle ("download the new version and replace the old one") instead of a command.
3. The core commands (`apt install --only-upgrade`, `snap refresh`, `flatpak update`) have been stable for years — low risk.
4. Present hints as guidance and point to the official docs when a command fails.
5. Record the date hints were last verified (re-evaluation date below).
Risk: low — usability only.
Re-evaluate: 2027-01, then once a year.
