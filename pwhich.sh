#!/bin/bash

# --pause: keep the window open at the end (launch from the application menu)
pause=false
if [ "$1" = "--pause" ]; then
    pause=true
    shift
fi

# If no argument is given, ask for the name interactively.
# read without a custom IFS strips leading and trailing whitespace.
if [ -z "$1" ]; then
    echo "🔍 pwhich - Package inspector"
    echo "----------------------------------------"
    read -r -p "Enter the package/software name to check: " app
    echo ""
else
    read -r app <<< "$1"
fi

# If the user submits an empty name, exit
if [ -z "$app" ]; then
    echo "No name provided. Cancelled."
    if [ "$pause" = true ]; then
        read -r -p "Press Enter to close..."
    fi
    exit 0
fi

# Print how to update an application: $1 = origin, $2 = package name(s) or id(s).
# All the hint texts live here. Commands last verified: 2026-12.
update_hint() {
    case "$1" in
        APT)
            # A .deb installed by hand has no repository: APT never updates it
            if command -v apt-cache &>/dev/null \
                && ! apt-cache madison "$2" 2>/dev/null | grep -q 'Packages$'; then
                echo "🔄 Update: not updated by APT (no repository provides it), download the new .deb from the vendor"
            else
                echo "🔄 Update: with the update tool of your system (all packages), or this package only: sudo apt update && sudo apt install --only-upgrade $2"
            fi
            ;;
        Snap)
            echo "🔄 Update: automatic, or now with: sudo snap refresh $2"
            ;;
        Flatpak)
            echo "🔄 Update: flatpak update $2"
            ;;
        AppImage)
            echo "🔄 Update: from the application if it offers it, otherwise download the new version, make it executable (chmod +x) and replace the old file"
            ;;
        npm)
            echo "🔄 Update: npm update -g $2 (with nvm, applies to the active Node version only)"
            ;;
        nvm)
            echo "🔄 Update: nvm install --lts (global npm packages are not carried over)"
            ;;
        pipx)
            echo "🔄 Update: pipx upgrade $2"
            ;;
        rustup)
            echo "🔄 Update: rustup update"
            ;;
        cargo)
            # Without confirmation, the crate name is unknown: it may differ from the command
            if [ "$level" = "certain" ]; then
                echo "🔄 Update: cargo install $2"
            else
                echo "🔄 Update: cargo install <crate> (list the crates with: cargo install --list)"
            fi
            ;;
        "manual install")
            echo "🔄 Update: no standard command, use the updater of the application or repeat the original install method"
            ;;
    esac
}

# Print the package owning a file, as stated by dpkg. Fails if there is none.
apt_owner() {
    local path pattern owner
    # Some packages still register /bin/x for a file that lives in /usr/bin/x
    for path in "$1" "${1#/usr}"; do
        # dpkg -S expects a pattern: escape its special characters
        pattern=$(printf '%s' "$path" | sed 's/[][*?\\]/\\&/g')
        owner=$(LC_ALL=C dpkg -S "$pattern" 2>/dev/null | grep -v '^diversion ' | head -n 1)
        if [ -n "$owner" ]; then
            owner=${owner%%: /*}
            # Keep the first name, without its architecture (libfoo:amd64)
            echo "${owner%%[:,]*}"
            return 0
        fi
    done
    return 1
}

# Classify an executable that no system package manager knows, from its path:
# $1 = command path, $2 = real path. Same output as detect_origin.
detect_by_path() {
    local command=$1 path=$2 cargo_bin=${CARGO_HOME:-$HOME/.cargo}/bin name root

    case "$path" in
        */lib/node_modules/*)
            root=${path%%/lib/node_modules/*}/lib/node_modules
            name=${path#"$root"/}
            # Keep "package", or "@scope/package"
            if [[ "$name" == @* ]]; then
                name=$(cut -d / -f 1-2 <<< "$name")
            else
                name=${name%%/*}
            fi
            if npm ls -g --depth=0 --parseable "$name" 2>/dev/null | grep -qxF -- "$root/$name"; then
                echo "certain|npm|$name|confirmed by npm ls -g"
            else
                echo "probable|npm|$name|based on path $path"
            fi
            return
            ;;
        */.nvm/versions/node/*/bin/node)
            name=${path%/bin/node}
            echo "probable|nvm|Node.js ${name##*/}|based on path $path"
            return
            ;;
        */pipx/venvs/*)
            name=${path#*/pipx/venvs/}
            name=${name%%/*}
            if pipx list --short 2>/dev/null | cut -d ' ' -f 1 | grep -qxF -- "$name"; then
                echo "certain|pipx|$name|confirmed by pipx list"
            else
                echo "probable|pipx|$name|based on path $path"
            fi
            return
            ;;
    esac

    if [ "${command%/*}" = "$cargo_bin" ]; then
        # rustup installs cargo, rustc... as links to its own binary
        if [ "$command" -ef "$cargo_bin/rustup" ]; then
            echo "probable|rustup|${command##*/}|same file as $cargo_bin/rustup"
            return
        fi
        # The list has one "crate version:" line, then its commands, indented.
        # Skip crates built from a folder or a git repository: "crate version (source):"
        name=$(cargo install --list 2>/dev/null | cmd=${command##*/} awk '
            /^[^ ]/ {crate = /\(/ ? "" : $1; next}
            $1 == ENVIRON["cmd"] && crate != "" {print crate; exit}')
        if [ -n "$name" ]; then
            echo "certain|cargo|$name|confirmed by cargo install --list"
        else
            echo "probable|cargo|${command##*/}|based on path $command"
        fi
        return
    fi

    for path in "$command" "$path"; do
        case "$path" in
            /opt/* | /usr/local/* | "$HOME"/.local/* | "$HOME"/bin/*)
                echo "probable|manual install|${command##*/}|based on path $path"
                return
                ;;
        esac
        # Install scripts often use ~/.<tool>/bin: accept this exact depth only
        name=${path#"$HOME"/}
        if [[ "$name" == .*/bin/* && "$name" != */*/*/* ]]; then
            echo "probable|manual install|${command##*/}|based on path $path"
            return
        fi
    done
}

# Classify an executable: prints "level|origin|name|evidence".
# level is "certain" (stated by the package manager) or "probable" (guessed).
# Prints nothing when the origin is unknown.
detect_origin() {
    local path=$1 link name target

    # Follow the links one by one: every snap command ends up on the snapd
    # binary, so the final target alone would wrongly point to APT.
    while true; do
        # Compare the folder only: "*" in a pattern would also match subfolders
        case "${path%/*}" in
            /snap/bin | */flatpak/exports/bin)
                # Keep the last link in the folder (a snap alias links to its command)
                link=$path
                ;;
        esac
        [ -L "$path" ] || break
        target=$(readlink -- "$path")
        case "$target" in
            /*) path=$target ;;
            *) path=${path%/*}/$target ;;
        esac
    done

    name=${link##*/}
    case "$link" in
        /snap/bin/*)
            name=${name%%.*}
            if snap list "$name" &>/dev/null; then
                echo "certain|Snap|$name|confirmed by snap list"
            else
                echo "probable|Snap|$name|based on path $link"
            fi
            return
            ;;
        */flatpak/exports/bin/*)
            if flatpak info "$name" &>/dev/null; then
                echo "certain|Flatpak|$name|confirmed by flatpak info"
            else
                echo "probable|Flatpak|$name|based on path $link"
            fi
            return
            ;;
    esac

    path=$(readlink -f -- "$path")
    if name=$(apt_owner "$path"); then
        echo "certain|APT|$name|confirmed by dpkg -S"
    elif [[ "${path,,}" == *.appimage ]]; then
        echo "probable|AppImage|${path##*/}|based on the file extension"
    else
        detect_by_path "$1" "$path"
    fi
}

# AppImages have no registry: search the usual folders, then the menu shortcuts.
find_appimages() {
    local name=${1,,} file shortcut title

    # The command itself may be a link to an AppImage
    if [ -n "$bin" ] && [[ "${real,,}" == *.appimage ]]; then
        echo "$real"
    fi

    while IFS= read -r file; do
        title=${file##*/}
        if [[ "${title,,}" == *"$name"* ]]; then
            echo "$file"
        fi
    done < <(find ~/Applications ~/AppImages ~/.local/bin /opt \
        "$(xdg-user-dir DOWNLOAD 2>/dev/null || echo ~/Downloads)" \
        "$(xdg-user-dir DESKTOP 2>/dev/null || echo ~/Desktop)" \
        -maxdepth 2 -iname "*.appimage" -xtype f 2>/dev/null)

    for shortcut in ~/.local/share/applications/*.desktop; do
        file=$(grep -m1 '^Exec=' "$shortcut" 2>/dev/null \
            | grep -oiE '"/[^"]+\.appimage"|/[^[:space:]"]+\.appimage' | head -n 1 | tr -d '"')
        # Skip shortcuts left behind by a deleted AppImage
        [ -f "$file" ] || continue
        title="$(grep -m1 '^Name=' "$shortcut") ${shortcut##*/} ${file##*/}"
        title=${title#Name=}
        if [[ "${title,,}" == *"$name"* ]]; then
            echo "$file"
        fi
    done
}

# Filter tab-separated lines on stdin: keep those whose column 1 or 2 matches
# the searched name. mode is "exact" or "partial".
match_name() {
    mode=$1 name=${app,,} columns=$2 awk -F'\t' '{
        for (i = 1; i <= ENVIRON["columns"]; i++) {
            value = tolower($i)
            if (value == ENVIRON["name"] || (ENVIRON["mode"] == "partial" && index(value, ENVIRON["name"]))) {
                print
                next
            }
        }
    }'
}

echo "🔍 Looking up origin of: $app"
echo "----------------------------------------"

# 1. Executable: location, real target and origin
bin=$(type -P -- "$app")
real=""
level=""
origin=""
if [ -n "$bin" ]; then
    real=$(readlink -f -- "$bin")
    IFS='|' read -r level origin name evidence <<< "$(detect_origin "$bin")"
fi

# 2. Lookups by name (columns: name, version - Flatpak: name, id, version)
apt_all=$(dpkg-query -W -f='${db:Status-Abbrev}\t${Package}\t${Version}\n' 2>/dev/null \
    | grep '^ii' | cut -f 2-)
apt_exact=$(match_name exact 1 <<< "$apt_all")
if [ "$origin" = "APT" ]; then
    # The owner is known: show it instead of every package with a similar name
    apt_res=$(app=$name match_name exact 1 <<< "$apt_all")
elif [ -n "$bin" ]; then
    apt_res=$apt_exact
else
    apt_res=$(match_name partial 1 <<< "$apt_all")
fi

snap_all=""
if command -v snap &>/dev/null; then
    snap_all=$(snap list 2>/dev/null | awk 'NR > 1 {print $1 "\t" $2}')
fi
snap_exact=$(match_name exact 1 <<< "$snap_all")
snap_res=$(match_name partial 1 <<< "$snap_all")

fp_all=""
if command -v flatpak &>/dev/null; then
    fp_all=$(flatpak list --columns=name,application,version 2>/dev/null)
fi
fp_exact=$(match_name exact 2 <<< "$fp_all")
fp_res=$(match_name partial 2 <<< "$fp_all")

appimage_res=$(find_appimages "$app" | sort -u)

# 3. Verdict and update hint: "certain" only when a package manager states it
launches_snap=false
# The Ubuntu "firefox" package, for example, only installs a script starting the snap
if [ "$origin" = "APT" ] && grep -Iq '/snap/bin/' -- "$real" 2>/dev/null; then
    launches_snap=true
fi

if [ "$level" = "certain" ]; then
    echo "✅ Installed via: $origin — $name ($evidence)"
elif [ "$level" = "probable" ]; then
    echo "🟡 Probably via: $origin — $name ($evidence)"
elif [ -n "$bin" ]; then
    echo "❓ Origin unknown (manual install?)"
fi

if [ "$launches_snap" = true ]; then
    # Updating this package would not update the application: no APT hint
    echo "↪ This APT package only launches the Snap version"
elif [ -n "$origin" ]; then
    update_hint "$origin" "$name"
fi

# Same name known by another manager: a second install, or the only one
# when there is no command in PATH (graphical applications).
# $1 = origin, $2 = matching lines, $3 = column to update by, $4 = evidence, $5 = note
found=$bin
report_exact() {
    local names
    if [ -z "$2" ] || [ "$1" = "$origin" ]; then
        return
    fi
    names=$(cut -f 1 <<< "$2" | sort -u | paste -sd ' ')
    if [ -n "$bin" ]; then
        echo "ℹ️ Also installed via: $1 — $names$5"
    else
        echo "✅ Installed via: $1 — $names (confirmed by $4)"
    fi
    # A transitional package (note) is not the application itself
    if [ -z "$5" ]; then
        update_hint "$1" "$(cut -f "$3" <<< "$2" | sort -u | paste -sd ' ')"
    fi
    found=yes
}
note=""
if [[ "$(cut -f 2 <<< "$apt_exact")" == *snap* ]]; then
    note=" (transitional package for the Snap version)"
fi
report_exact "APT" "$apt_exact" 1 "dpkg-query" "$note"
report_exact "Snap" "$snap_exact" 1 "snap list" ""
report_exact "Flatpak" "$fp_exact" 2 "flatpak list" ""

if [ -z "$found" ]; then
    if [ -n "$appimage_res" ]; then
        echo "🟡 Probably via: AppImage (based on file or shortcut name)"
        update_hint "AppImage"
    elif [ -n "$apt_res$snap_res$fp_res" ]; then
        # One line per similar application: origin, name, id to update
        similar=$({
            awk -F'\t' 'NF {print "APT\t" $1 "\t" $1}' <<< "$apt_res"
            awk -F'\t' 'NF {print "Snap\t" $1 "\t" $1}' <<< "$snap_res"
            awk -F'\t' 'NF {print "Flatpak\t" $1 "\t" $2}' <<< "$fp_res"
        } | sort -u)
        if [ "$(wc -l <<< "$similar")" -eq 1 ]; then
            IFS=$'\t' read -r origin name id <<< "$similar"
            echo "🟡 Probably via: $origin — $name (only similar name found)"
            update_hint "$origin" "$id"
        else
            echo "❓ No exact match, similar names are listed below"
        fi
    else
        echo "❓ Nothing found"
    fi
fi
echo ""

# 4. Details
if [ -n "$bin" ]; then
    echo "📍 Executable: $bin"
    # Show the real target if the executable is a symbolic link
    if [ "$real" != "$bin" ]; then
        echo "🔗 Links to  : $real"
    fi
else
    echo "📍 Executable: Not found in PATH"
fi
echo ""

if [ -n "$apt_res" ]; then
    echo "📦 APT package (DEB):"
    echo "$apt_res" | awk -F'\t' '{printf "   - %-25s %-20s\n", $1, $2}'
    echo ""
fi

if [ -n "$snap_res" ]; then
    echo "🟢 Snap package:"
    echo "$snap_res" | awk -F'\t' '{printf "   - %-25s %-20s\n", $1, $2}'
    echo ""
fi

if [ -n "$fp_res" ]; then
    echo "🔵 Flatpak package:"
    echo "$fp_res" | awk -F'\t' '{printf "   - %-25s %-20s (%s)\n", $1, $2, $3}'
    echo ""
fi

if [ -n "$appimage_res" ]; then
    echo "🟣 AppImage:"
    echo "$appimage_res" | awk '{printf "   - %s\n", $0}'
    echo ""
fi

echo "----------------------------------------"

# Keep the window open when launched from the graphical interface
if [ "$pause" = true ]; then
    read -r -p "Press Enter to exit..."
fi
