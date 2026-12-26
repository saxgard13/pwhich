# 🔍 pwhich (Package Which)

**pwhich** is a lightweight command-line utility and graphical application for **Ubuntu, Debian and their derivatives**. It quickly audits and identifies where a package or executable comes from across the different package formats (**APT/DEB**, **Snap**, **Flatpak** and **AppImage**).

---

## ✨ Features

- **Unified search**: Queries APT (`dpkg`), Snap and Flatpak at the same time.
- **AppImage detection**: Searches the usual folders (`~/Applications`, `~/AppImages`, `~/.local/bin`, `/opt`, Downloads, Desktop) and the application menu shortcuts. An AppImage stored elsewhere without a shortcut is not found.
- **Other origins**: Recognizes commands installed with npm, nvm, pipx, cargo or rustup, and manual installs (`/opt`, `/usr/local`, `~/.local`, `~/bin`, `~/.<tool>/bin`).
- **Binary location**: Shows the path of the executable and, if it is a symbolic link, its real target.
- **Verdict line**: States how the application was installed, with the evidence and a confidence level.
- **Update hint**: Tells how to update the application, depending on how it was installed.
- **Ownership check**: Asks `dpkg` which package owns the executable, instead of listing every package with a similar name.
- **Partial name matching**: Lists the packages with a similar name when the command is not in the `PATH`.
- **GNOME application shortcut**: Integrates into the applications menu and opens an interactive terminal.
- **System-wide install**: Available globally through `/usr/local/bin/pwhich`.

---

## 🛠️ Project structure

* pwhich.sh: Main shell script
* pwhich.desktop: Desktop Entry file (GNOME shortcut)
* install.sh: Automatic installation script
* uninstall.sh: Uninstallation script
* tests/run.sh: Automated tests (not installed)
* DEBT.md: Known technical debt and pending decisions
* README.md: Project documentation

---

## 📋 Requirements

- Ubuntu / Debian (or derivative): the APT lookup relies on `dpkg`.
- `bash` and `sudo` (to copy the executable into `/usr/local/bin`).
- Optional: `snap`, `flatpak`, `npm`, `pipx` and `cargo`. They are skipped when not installed.

---

## 🚀 Installation

1. Clone the repository and move into the project folder:
   git clone https://github.com/saxgard13/pwhich.git
   cd pwhich

2. Run the installation:
   ./install.sh

The installation script will:
- Copy the executable to `/usr/local/bin/pwhich`.
- Install the `.desktop` file in `~/.local/share/applications/`.
- Refresh the system application database.

---

## 💡 Usage

### Command line (Terminal)

You can run the tool from any folder:

pwhich keepassxc
pwhich firefox
pwhich docker

Without an argument, `pwhich` asks for the name to inspect.

The `--pause` option keeps the terminal open at the end (used by the application menu shortcut):

pwhich --pause

### Graphical interface (Applications menu)

1. Open the Ubuntu application launcher (Super / Windows key).
2. Search for "pwhich".
3. Click the icon: a terminal opens and asks for the name of the software to inspect.

---

## 🖥️ Example output

🔍 Looking up origin of: python3
----------------------------------------
✅ Installed via: APT — python3.14-minimal (confirmed by dpkg -S)
🔄 Update: with the update tool of your system (all packages), or this package only: sudo apt update && sudo apt install --only-upgrade python3.14-minimal

📍 Executable: /usr/bin/python3
🔗 Links to  : /usr/bin/python3.14

📦 APT package (DEB):
   - python3.14-minimal        3.14.4-1ubuntu0.2   

----------------------------------------

The first line is the verdict:

- ✅ **Installed via**: stated by the package manager itself.
- 🟡 **Probably via**: deduced from a path, a file name, or the only similar name found.
- ❓ **Origin unknown**: no package manager knows this executable, and its path gives no clue.
- ℹ️ **Also installed via**: another package manager has an application with the same name.

The 🔄 line is guidance only: `pwhich` never runs the command and does not check whether an update is available. If a command fails, refer to the documentation of the package manager. A `.deb` installed by hand, without a repository, is reported as not updated by APT.

For APT, the update tool of your system (Software Updater on Ubuntu) is the simplest way: it also updates the related packages (for example, `docker-ce-cli` is only the `docker` command, the engine is in `docker-ce`).

---

## 🧪 Development

Before each commit, check the scripts with [ShellCheck](https://www.shellcheck.net/) (`sudo apt install shellcheck`):

shellcheck pwhich.sh install.sh uninstall.sh tests/run.sh

Then run the tests. They use fake package managers in a temporary folder, so they install nothing and do not depend on the packages of your machine:

./tests/run.sh

When you add an origin or change a verdict, add the matching case in `tests/run.sh`.

---

## 🗑️ Uninstallation

To completely remove the application from the system:

./uninstall.sh
