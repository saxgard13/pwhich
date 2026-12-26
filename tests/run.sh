#!/bin/bash
# Test pwhich.sh against fake package managers: nothing is installed, and the
# result does not depend on the packages of the machine.
# Usage: ./tests/run.sh

script="$(cd "$(dirname "$0")/.." && pwd)/pwhich.sh"
world=$(mktemp -d)
trap 'rm -rf "$world"' EXIT

home=$world/home
bin=$world/bin           # commands managed by dpkg, or by nobody
managers=$world/managers # fake dpkg, snap, flatpak...
tools=$world/tools       # the only real commands available to pwhich
flatpak_bin=$world/flatpak/exports/bin
npm_root=$world/node/lib/node_modules
passed=0
failed=0

# --- Helpers ---------------------------------------------------------------

# Create an executable file, with its folders. The content is read from stdin.
executable() {
    mkdir -p "${1%/*}"
    cat > "$1"
    chmod +x "$1"
}

# Create a link, with its folders: $1 = link, $2 = target
link() {
    mkdir -p "${1%/*}"
    ln -s "$2" "$1"
}

# Run pwhich in the fake world: $1 = PATH, $2 = searched name
run_pwhich() {
    env -i HOME="$home" PATH="$1" "$BASH" "$script" "$2" 2>&1
}

report() {
    local line
    if [ "$1" = true ]; then
        echo "✔ $2"
        passed=$((passed + 1))
    else
        echo "✘ $2"
        echo "    expected: $3"
        echo "    got:"
        while IFS= read -r line; do echo "      $line"; done <<< "$4"
        failed=$((failed + 1))
    fi
}

# Check the whole pwhich output: $1 = description, $2 = searched name, then the
# expected full lines. A line starting with "!" is a text that must not appear.
check() {
    local title=$1 output line
    output=$(run_pwhich "${test_path:-$full_path}" "$2")
    shift 2
    for line in "$@"; do
        if [[ "$line" == "!"* ]]; then
            if grep -qF -- "${line#!}" <<< "$output"; then
                report false "$title" "no \"${line#!}\"" "$output"
                return
            fi
        elif ! grep -qxF -- "$line" <<< "$output"; then
            report false "$title" "$line" "$output"
            return
        fi
    done
    report true "$title"
}

# Check detect_origin alone, for system paths that a test cannot create:
# $1 = description, $2 = path, $3 = expected result
check_origin() {
    local output
    # shellcheck disable=SC2016 # expanded by the inner shell
    # Load only the functions of pwhich.sh: they end with "}" in the first column
    output=$(env -i HOME="$home" PATH="$full_path" "$BASH" -c '
        source <(sed -n "/^[a-z_]*() {/,/^}/p" "$1")
        detect_origin "$2"' _ "$script" "$2" 2>&1)
    if [ "$output" = "$3" ]; then
        report true "$1"
    else
        report false "$1" "$3" "$output"
    fi
}

# --- Fake world ------------------------------------------------------------

mkdir -p "$home" "$tools"
for tool in awk cat cut find grep head paste readlink sed sort tr wc; do
    ln -s "$(type -P "$tool")" "$tools/$tool"
done

# dpkg -S matches a glob pattern, as the real one does
executable "$managers/dpkg" << END
#!/bin/bash
[ "\$1" = "-S" ] || exit 1
while IFS=' ' read -r package path; do
    if [[ "\$path" == \$2 ]]; then
        echo "\$package: \$path"
        exit 0
    fi
done << LIST
apt-tool $bin/apt-tool
libmulti:amd64 $bin/multiarch
odd-pkg $bin/odd[1]
vendor-app $bin/vendor-app
snapwrap $bin/snapwrap
snapd /usr/lib/snapd/snapd
snapd /usr/bin/snap
LIST
exit 1
END

executable "$managers/dpkg-query" << 'END'
#!/bin/bash
printf 'ii \t%s\t%s\n' apt-tool 1.0 apt-tool-extra 1.0 libmulti 2.0 odd-pkg 9.0 \
    vendor-app 3.0 snapwrap 1:1snap1 libalpha-one 1.0 libalpha-two 1.0 desktop-deb 5.0
printf 'rc \tremoved-deb\t1.0\n'
END

# vendor-app is missing: no repository provides it
executable "$managers/apt-cache" << 'END'
#!/bin/bash
[ "$2" = "vendor-app" ] || echo " $2 | 1.0 | http://archive.example/ubuntu main amd64 Packages"
END

executable "$managers/snap" << 'END'
#!/bin/bash
if [ -n "$2" ]; then
    [[ "$2" == firefox || "$2" == snapwrap ]]
    exit
fi
echo "Name Version Rev Tracking Publisher Notes"
echo "firefox 150.0 1 stable mozilla -"
echo "snapwrap 2.0 1 stable acme -"
END

executable "$managers/flatpak" << 'END'
#!/bin/bash
case "$1" in
    info) [ "$2" = "org.example.Paint" ] ;;
    list) printf 'My Paint\torg.example.Paint\t1.2\nVaultXC\torg.example.VaultXC\t2.7\n' ;;
esac
END

executable "$managers/npm" << END
#!/bin/bash
[ "\${*: -1}" = "@scope/cli" ] && echo "$npm_root/@scope/cli"
END

executable "$managers/pipx" << 'END'
#!/bin/bash
echo "black 24.1.0"
END

executable "$managers/cargo" << 'END'
#!/bin/bash
printf 'localtool v0.1.0 (/home/me/localtool):\n    localtool\nripgrep v14.1.0:\n    rg\n'
END

for command in apt-tool multiarch 'odd[1]' vendor-app mystery; do
    executable "$bin/$command" < /dev/null
done
executable "$bin/snapwrap" <<< 'exec /snap/bin/snapwrap "$@"'
link "$bin/apt-link" apt-tool

executable "$world/flatpak/app/run" < /dev/null
link "$flatpak_bin/org.example.Paint" ../../app/run
link "$flatpak_bin/org.example.Gone" ../../app/run

executable "$npm_root/@scope/cli/bin/cli.js" < /dev/null
executable "$npm_root/plain/index.js" < /dev/null
link "$bin/scoped" "$npm_root/@scope/cli/bin/cli.js"
link "$bin/plain" "$npm_root/plain/index.js"
executable "$home/.nvm/versions/node/v24.0.0/bin/node" < /dev/null

executable "$home/.local/share/pipx/venvs/black/bin/black" < /dev/null
link "$home/.local/bin/black" "$home/.local/share/pipx/venvs/black/bin/black"
executable "$home/.local/bin/handmade" < /dev/null
executable "$home/.sometool/bin/sometool" < /dev/null
executable "$home/.sometool/cache/x/bin/deep" < /dev/null

for command in rg localtool rustup; do
    executable "$home/.cargo/bin/$command" < /dev/null
done
ln "$home/.cargo/bin/rustup" "$home/.cargo/bin/rustc"

executable "$home/Applications/Sketcher-1.0.AppImage" < /dev/null
executable "$home/else where/tool-2.AppImage" < /dev/null
link "$bin/linked-image" "$home/else where/tool-2.AppImage"
mkdir -p "$home/.local/share/applications"
printf '[Desktop Entry]\nName=Fancy\nExec="%s" %%U\n' "$home/else where/tool-2.AppImage" \
    > "$home/.local/share/applications/fancy.desktop"
printf '[Desktop Entry]\nName=Ghost\nExec=/nowhere/ghost.AppImage\n' \
    > "$home/.local/share/applications/ghost.desktop"

commands=$bin:$flatpak_bin:$home/.local/bin:$home/.cargo/bin:$home/.nvm/versions/node/v24.0.0/bin
full_path=$managers:$commands:$tools

# --- APT -------------------------------------------------------------------

check "APT: owner of the command, not the similar names" apt-tool \
    "✅ Installed via: APT — apt-tool (confirmed by dpkg -S)" \
    "🔄 Update: with the update tool of your system (all packages), or this package only: sudo apt update && sudo apt install --only-upgrade apt-tool" \
    "!apt-tool-extra"
check "APT: command that is a link" apt-link \
    "✅ Installed via: APT — apt-tool (confirmed by dpkg -S)" \
    "🔗 Links to  : $bin/apt-tool"
check "APT: architecture removed from the package name" multiarch \
    "✅ Installed via: APT — libmulti (confirmed by dpkg -S)"
check "APT: special characters in the command name" "odd[1]" \
    "✅ Installed via: APT — odd-pkg (confirmed by dpkg -S)"
check "APT: .deb without a repository" vendor-app \
    "🔄 Update: not updated by APT (no repository provides it), download the new .deb from the vendor" \
    "!update tool of your system"
check "APT: package that only launches the snap" snapwrap \
    "↪ This APT package only launches the Snap version" \
    "ℹ️ Also installed via: Snap — snapwrap" \
    "🔄 Update: automatic, or now with: sudo snap refresh snapwrap" \
    "!--only-upgrade"
check "APT: exact name, not in PATH" desktop-deb \
    "✅ Installed via: APT — desktop-deb (confirmed by dpkg-query)" \
    "📍 Executable: Not found in PATH"
check "APT: removed package ignored" removed-deb "❓ Nothing found"

# --- Snap ------------------------------------------------------------------

check_origin "Snap: command not attributed to the snapd package" /snap/bin/firefox \
    "certain|Snap|firefox|confirmed by snap list"
link "$bin/snap-alias" /snap/bin/firefox.geckodriver
check_origin "Snap: alias of a secondary command" "$bin/snap-alias" \
    "certain|Snap|firefox|confirmed by snap list"
check_origin "Snap: not confirmed" /snap/bin/unknown-snap \
    "probable|Snap|unknown-snap|based on path /snap/bin/unknown-snap"
check "Snap: publisher name is not a match" mozilla "❓ Nothing found"

# --- Flatpak ---------------------------------------------------------------

check "Flatpak: application id, not the link target" org.example.Paint \
    "✅ Installed via: Flatpak — org.example.Paint (confirmed by flatpak info)" \
    "🔄 Update: flatpak update org.example.Paint"
check "Flatpak: not confirmed" org.example.Gone \
    "🟡 Probably via: Flatpak — org.example.Gone (based on path $flatpak_bin/org.example.Gone)"
check "Flatpak: name with a space, any case" "my paint" \
    "✅ Installed via: Flatpak — My Paint (confirmed by flatpak list)" \
    "🔄 Update: flatpak update org.example.Paint"

# --- AppImage --------------------------------------------------------------

check "AppImage: usual folder" sketcher \
    "🟡 Probably via: AppImage (based on file or shortcut name)" \
    "   - $home/Applications/Sketcher-1.0.AppImage"
check "AppImage: menu shortcut, path with a space" fancy \
    "   - $home/else where/tool-2.AppImage"
check "AppImage: shortcut to a deleted file ignored" ghost "❓ Nothing found"
check "AppImage: command linked to an AppImage" linked-image \
    "🟡 Probably via: AppImage — tool-2.AppImage (based on the file extension)"

# --- Other origins ---------------------------------------------------------

check "npm: scoped package, confirmed" scoped \
    "✅ Installed via: npm — @scope/cli (confirmed by npm ls -g)"
check "npm: not confirmed" plain \
    "🟡 Probably via: npm — plain (based on path $npm_root/plain/index.js)"
check "nvm: node" node \
    "🟡 Probably via: nvm — Node.js v24.0.0 (based on path $home/.nvm/versions/node/v24.0.0/bin/node)"
check "pipx: confirmed" black \
    "✅ Installed via: pipx — black (confirmed by pipx list)" \
    "🔄 Update: pipx upgrade black"
check "cargo: crate name different from the command" rg \
    "✅ Installed via: cargo — ripgrep (confirmed by cargo install --list)" \
    "🔄 Update: cargo install ripgrep"
check "cargo: no crate name guessed for a local build" localtool \
    "🔄 Update: cargo install <crate> (list the crates with: cargo install --list)"
check "rustup: rustc not attributed to cargo" rustc \
    "🟡 Probably via: rustup — rustc (same file as $home/.cargo/bin/rustup)"
check "Manual install: ~/.local/bin" handmade \
    "🟡 Probably via: manual install — handmade (based on path $home/.local/bin/handmade)"
check_origin "Manual install: ~/.<tool>/bin" "$home/.sometool/bin/sometool" \
    "probable|manual install|sometool|based on path $home/.sometool/bin/sometool"
check_origin "Manual install: deeper hidden folder stays unknown" "$home/.sometool/cache/x/bin/deep" ""
check_origin "Manual install: /opt" /opt/pwhich-test \
    "probable|manual install|pwhich-test|based on path /opt/pwhich-test"
check_origin "Manual install: /usr/local" /usr/local/bin/pwhich-test \
    "probable|manual install|pwhich-test|based on path /usr/local/bin/pwhich-test"

# --- No certain answer -----------------------------------------------------

check "Unknown command" mystery \
    "❓ Origin unknown (manual install?)" "!🔄"
check "Only one similar name" vault \
    "🟡 Probably via: Flatpak — VaultXC (only similar name found)" \
    "🔄 Update: flatpak update org.example.VaultXC"
check "Several similar names" libalpha \
    "❓ No exact match, similar names are listed below" "!🔄"
check "Nothing found" zzz-nothing "❓ Nothing found" "!🔄"

test_path=$commands:$tools
check "No package manager available" apt-tool \
    "❓ Origin unknown (manual install?)" "!not found"

echo ""
echo "$passed passed, $failed failed"
[ "$failed" -eq 0 ]
