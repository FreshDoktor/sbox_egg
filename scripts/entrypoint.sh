#!/bin/bash
# Readable copy of yolks/sbox/entrypoint.sh (the file baked into the image).
# Runs in ghcr.io/freshdoktor/yolks:sbox as the container user.
cd /home/container

mkdir -p download/assets/models
mkdir -p config/convar

# Set TTY window size so Console.WindowWidth doesn't return -1 in .NET.
# s&box crashes with ArgumentOutOfRangeException if no window size is set
# on the PTY (Pelican allocates a TTY but doesn't set dimensions).
stty cols 120 rows 30 2>/dev/null || true

export TERM=xterm-256color

STEAMCMD_HOME="/home/container/.steamcmd"

# SteamCMD Update
if [ "${SBOX_AUTO_UPDATE}" = "1" ]; then
    # Wings mounts the image read-only, but SteamCMD must update itself before
    # it does anything else, so it runs from a copy in the server volume.
    if [ ! -f "${STEAMCMD_HOME}/steamcmd.sh" ]; then
        mkdir -p "${STEAMCMD_HOME}"
        cp -r /opt/steamcmd/. "${STEAMCMD_HOME}/"
    fi
    chmod +x "${STEAMCMD_HOME}/steamcmd.sh" "${STEAMCMD_HOME}/linux32/steamcmd" 2>/dev/null

    # No "validate" here: it reads all server files on every start. The install script does it.
    update_server() {
        "${STEAMCMD_HOME}/steamcmd.sh" +force_install_dir /home/container \
            +login anonymous \
            +app_info_update 1 \
            +app_update 1892930 ${SBOX_BRANCH:+-beta ${SBOX_BRANCH}} \
            +quit
    }

    # Moves SteamCMD's record of the installed build from one folder to another
    move_update_state() {
        mkdir -p "$2"
        for name in appmanifest_1892930.acf downloading temp; do
            if [ -e "$1/${name}" ]; then
                rm -rf "${2:?}/${name}"
                mv "$1/${name}" "$2/${name}"
            fi
        done
    }

    if ! update_server; then
        # Steam can refuse the file lists of the installed build once a newer one is out, and
        # SteamCMD then stops with "state is 0x6". Without its record of that build it compares
        # the files on disk instead and only downloads what changed.
        echo "The s&box update failed, retrying without the previous update state. This can take a few minutes."
        STATE_BACKUP="steamapps/update-state-backup"
        rm -rf "${STATE_BACKUP}"
        move_update_state steamapps "${STATE_BACKUP}"
        if ! update_server; then
            move_update_state "${STATE_BACKUP}" steamapps
            echo "WARNING: The s&box update failed, starting the installed version. Reinstall the server if this keeps happening."
        fi
        rm -rf "${STATE_BACKUP}"
    fi
fi

# The server no longer ships the Steam client library. Steamworks loads it
# from ~/.steam/sdk64 (see Facepunch's dedicated server docs). The install
# script puts a copy there; refresh it with the one from SteamCMD.
mkdir -p "${HOME}/.steam/sdk64"
if [ -f "${STEAMCMD_HOME}/linux64/steamclient.so" ]; then
    cp --remove-destination "${STEAMCMD_HOME}/linux64/steamclient.so" "${HOME}/.steam/sdk64/steamclient.so"
fi

# Files uploaded to core-update/ move to core/ before the server starts. Changing scripts
# in core/ while the server runs breaks the loaded scripts of most addons until a restart.
mkdir -p core-update
if [ -n "$(find core-update -type f -print -quit)" ]; then
    if cp -r core-update/. core/; then
        echo "Moved from core-update/ to core/:"
        (cd core-update && find . -type f -print)
        find core-update -mindepth 1 -delete
    else
        echo "WARNING: Could not copy core-update/ to core/, the files stay there for the next start."
    fi
fi

chmod +x sbox-server 2>/dev/null

# Default command if Pelican passes no STARTUP (e.g. plain docker run)
if [ -z "${STARTUP}" ]; then
    STARTUP="./sbox-server +game ${GAME:-facepunch.sandbox} ${MAP} +hostname \"${SERVER_NAME:-s&box Server}\" ${SBOX_EXTRA_ARGS}"
fi

# Servers created with older versions of the egg start "dotnet sbox-server.dll".
# Facepunch now ships a native "sbox-server" launcher with its own .NET runtime
# in bin/dotnet. Use whichever of the two the installed build actually has.
if [[ "${STARTUP}" == *"dotnet sbox-server.dll"* ]] && [ ! -f sbox-server.dll ] && [ -f sbox-server ]; then
    STARTUP="${STARTUP/dotnet sbox-server.dll/./sbox-server}"
elif [[ "${STARTUP}" == *"./sbox-server "* ]] && [ ! -f sbox-server ] && [ -f sbox-server.dll ]; then
    STARTUP="${STARTUP/.\/sbox-server /dotnet sbox-server.dll }"
fi

# Append optional args kept out of STARTUP so they stay conditional
if [ "${ENABLE_DIRECT_CONNECT:-0}" = "1" ]; then
    STARTUP="${STARTUP} +port ${SERVER_PORT} +net_hide_address 0"
fi
if [ -n "${TOKEN:-}" ]; then
    # Keep the variable unexpanded here: the inner bash expands it at runtime,
    # so a crash report ("Segmentation fault ... ./sbox-server ...") prints
    # ${TOKEN} instead of the secret token itself.
    STARTUP="${STARTUP} +net_game_server_token \${TOKEN}"
fi
if [ -n "${QUERY_PORT:-}" ]; then
    STARTUP="${STARTUP} +net_query_port ${QUERY_PORT}"
fi
if [ -n "${WORKSHOP_COLLECTION:-}" ]; then
    # The server installs and updates the collection's items on every start
    STARTUP="${STARTUP} +host_workshop_collection ${WORKSHOP_COLLECTION}"
fi

# Pelican STARTUP override
# Pipe through grep to suppress the periodic stats ticker lines that s&box
# outputs (Network/Physics/NavMesh/Animation/Update timings). pipefail ensures
# the server's exit code is propagated, not grep's.
exec bash -o pipefail -c "${STARTUP} 2>&1 | grep --line-buffered -Ev '(Network|Physics|NavMesh|Animation|Update)[[:space:]]+[0-9]+\.[0-9]+ms'"
