#!/bin/bash
# SPDX-FileCopyrightText: Estonian Information System Authority
# SPDX-License-Identifier: LGPL-2.1-or-later

# UNINSTALLS Open-EID SOFTWARE

shopt -s nullglob
failures=()

fail() {
    echo "ERROR: $*" >&2
    failures+=("$*")
}

# Items that are already absent count as removed
remove_paths() {
    local path
    for path in "$@"; do
        sudo test -e "$path" -o -L "$path" || continue
        sudo rm -rf -- "$path"
        if sudo test -e "$path" -o -L "$path"; then
            fail "could not remove $path"
        fi
    done
}

block_firefox_extension() {
    if ! sudo defaults write /Library/Preferences/org.mozilla.firefox.plist ExtensionSettings \
        -dict-add "'$1'" "{ 'installation_mode' = 'blocked'; }"; then
        fail "could not block Firefox extension $1"
    fi
}

forget_receipt() {
    local id
    for id in "$@"; do
        pkgutil --pkg-info "$id" >/dev/null 2>&1 || continue
        if ! sudo pkgutil --forget "$id" >/dev/null; then
            fail "could not forget package receipt $id"
        fi
    done
}

# Prints one local user account name per line: UniqueID 500 and up are people,
# lower IDs are system and service accounts. Names may contain spaces.
local_users() {
    dscl . -list /Users UniqueID |
        sed -nE 's/^(.*[^[:space:]])[[:space:]]+(-?[0-9]+)$/\2 \1/p' |
        while read -r uid user; do
            [[ $uid -ge 500 ]] && printf '%s\n' "$user"
        done
}

function remove_all {
    # Without sudo every existence check below would fail, and report items as already absent
    if ! sudo -v; then
        echo 'Uninstall needs administrator rights, nothing was removed.' >&2
        exit 1
    fi

    echo 'Removing Updater'
    local helper=/Library/PreferencePanes/id-updater.prefPane/Contents/Resources/id-updater-helper
    local user home agent
    # Read the names on fd 3, so nothing in the loop can consume them from stdin
    while IFS= read -r user <&3; do
        home=$(dscl . -read "/Users/${user}" NFSHomeDirectory 2>/dev/null | sed -n 's/^NFSHomeDirectory: //p')
        agent="${home}/Library/LaunchAgents/ee.ria.id-updater.plist"
        if [[ -z $home ]] || ! sudo test -e "$agent"; then
            continue
        fi
        if [[ -x $helper ]]; then
            if ! sudo -u "${user}" "$helper" -remove </dev/null; then
                fail "could not unload updater for $user"
            fi
        else
            fail "could not unload updater for $user: helper is missing or not executable"
        fi
        remove_paths "$agent"
    done 3< <(local_users)
    remove_paths /Library/PreferencePanes/id-updater.prefPane

    echo 'Removing browser plug-ins and extensions'
    remove_paths \
        /Library/Google/Chrome/NativeMessagingHosts/eu.webeid.json \
        /Library/Application\ Support/Google/Chrome/External\ Extensions/ncibgoaomkmdpilpocfeponihegamlic.json \
        /Library/Application\ Support/Mozilla/NativeMessagingHosts/eu.webeid.json \
        /Applications/Utilities/web-eid.app
    block_firefox_extension '{e68418bc-f2b0-4459-a9ea-3e72b6751b07}'

    echo 'Removing Drivers'
    remove_paths /Applications/Utilities/EstEIDTokenApp.app

    echo 'Cleaning up'
    forget_receipt ee.ria.open-eid \
        ee.ria.ID-updater \
        ee.ria.esteid-ctk-tokend \
        eu.web-eid.web-eid \
        eu.web-eid.web-eid-chrome \
        eu.web-eid.web-eid-firefox
    remove_paths /Library/Preferences/ee.ria.*

    if (( ${#failures[@]} )); then
        echo "Uninstall incomplete, could not remove:"
        printf '  %s\n' "${failures[@]}"
        exit 1
    fi
    echo 'Uninstall done!'
}

read -r -n1 -p 'Uninstall Open-EID Software? [y/N] '
echo

case $REPLY in
    y ) remove_all ;;
    * ) exit 0 ;;
esac
