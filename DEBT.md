# Technical Debt

Known gaps and pending decisions. Each entry must be re-evaluated on its date or event.

## Quality

[NOTE][Debt][quality/lefthook] `source: feat/update` — lefthook not installed.
No git hook runs ShellCheck before a commit, so the "run ShellCheck before each commit" rule (see README, Development) depends on manual discipline.
Proposal: add `lefthook.yml` with a `pre-commit` hook running `shellcheck pwhich.sh install.sh uninstall.sh tests/run.sh`, then `./tests/run.sh`.
Risk: low — a missed run can only let a style or minor bug reach a PR.
Re-evaluate: 2026-12 or on the next change to a shell script.

[NOTE][Debt][quality/gitleaks] `source: feat/update` — gitleaks not installed, no `.gitleaks.toml`.
Nothing scans staged files or git history for secrets. The project holds no secrets today (no `.env`, no credentials).
Proposal: add `.gitleaks.toml` (`useDefault = true`) and wire `gitleaks protect --staged --redact --exit-code=1` as a lefthook pre-commit hook, together with the ShellCheck hook above.
Risk: low — no secret is handled by the project; this is a safety net for future changes.
Re-evaluate: 2026-12 or on the first config or credential file added to the repo.

## Features

Goal: answer "how did I install this application, and how do I update it?" reliably. `pwhich` gives a verdict on the origin (package ownership first, name search as a fallback) and an update hint for each known origin (APT, Snap, Flatpak, AppImage, npm, nvm, pipx, cargo, rustup, manual install).

[NOTE][Debt][feature/available-update] `source: feat/update` — the update hint does not say whether an update is available.
`pwhich` tells how to update, not whether there is anything to do. Proposal: for APT, compare the installed and candidate versions (`apt-cache policy <package>`) and show them in the hint, e.g. `29.10.1 → 29.10.2 available`, or `up to date`.
Scope: APT only — its lists are local, so the check is fast and works offline. Snap updates itself; Flatpak, npm, pipx and cargo would need a slow network request.
Limits: the answer is only as fresh as the last `apt update`: say so in the output. Handle empty APT lists too (today a normal package is then wrongly reported as provided by no repository).
Risk: low — usability only.
Re-evaluate: 2027-01.

[NOTE][Debt][feature/manual-list] `source: feat/update` — no way to list the applications that nothing updates.
Proposal: an option such as `pwhich --manual`, listing what the user must maintain: manual installs, AppImages and `.deb` packages without a repository.
Constraint: do not run `detect_origin` on every command of the PATH (about 3.5 minutes for 2300 commands, measured 2026-12). Skip the folders managed by APT and Snap, and query the package managers once.
Open question: `pwhich` answers about one application at a time; decide whether a list fits the tool before starting.
Risk: low — new feature, no impact on the current output.
Re-evaluate: 2027-01 or after feature/available-update.

[NOTE][Debt][feature/uv-homebrew] `source: feat/update` — uv and Homebrew (Linux) are not recognized.
A uv tool in `~/.local/bin` is reported as a manual install, without its update command; a Homebrew command is probably reported as "Origin unknown".
Proposal: add both to `detect_by_path` (uv: `uv/tools/<name>/`, Homebrew: `Cellar/<name>/`), confirm with `uv tool list` and `brew list`, and add the hints `uv tool upgrade <name>` and `brew upgrade <name>`. Check paths and commands against the official docs first: neither tool was available for testing.
Risk: low — vague hint, not a wrong one.
Re-evaluate: 2027-03 or on the first request from a user of these tools.

Suggested order: available-update (main gain, small), then manual-list, then uv-homebrew.
Out of scope: package managers of other systems (pacman, dnf, winget...) and a full inventory with export, already covered by [pkgview](https://pypi.org/project/pkgview/).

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
5. Keep the classification in one function that takes a path and returns an origin, so it can be tested with a table of cases (`/snap/bin/x` → Snap, `/opt/x` → manual…). These cases live in `tests/run.sh`: add one for each new origin.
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
