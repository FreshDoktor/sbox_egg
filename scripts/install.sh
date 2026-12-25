#!/bin/bash
# Readable copy of the install script embedded in egg-sbox.json.
# Runs once in ghcr.io/parkervcp/installers:ubuntu as root, target /mnt/server.
dpkg --add-architecture i386
apt-get update
apt-get install -y --no-install-recommends curl lib32gcc-s1 lib32stdc++6

mkdir -p /mnt/server
mkdir -p /opt/steamcmd

curl -sqL https://steamcdn-a.akamaihd.net/client/installer/steamcmd_linux.tar.gz | tar -xzvf - -C /opt/steamcmd

# Run SteamCMD once to let it update itself
/opt/steamcmd/steamcmd.sh +quit

BRANCH_ARG=""
if [ -n "${SBOX_BRANCH}" ]; then
    BRANCH_ARG="-beta ${SBOX_BRANCH}"
fi

# Refresh the app info first: with a stale cache SteamCMD fails with
# "Missing configuration" or "state is 0x6 after update job"
run_steamcmd() {
    /opt/steamcmd/steamcmd.sh +force_install_dir /mnt/server \
        +login anonymous \
        +app_info_update 1 \
        +app_update 1892930 ${BRANCH_ARG} validate \
        +quit
}

run_steamcmd
STEAM_EXIT=$?

# A stale app manifest or a half-finished download also makes SteamCMD stop
# with "state is 0x6 after update job". Move that state aside and try once more.
if [ "$STEAM_EXIT" -ne 0 ]; then
    echo "SteamCMD failed with exit code $STEAM_EXIT, retrying without the previous download state"
    STAMP=$(date +%Y%m%d-%H%M%S)
    for p in steamapps/appmanifest_1892930.acf steamapps/downloading steamapps/temp; do
        if [ -e "/mnt/server/$p" ]; then
            mv -v "/mnt/server/$p" "/mnt/server/$p.bak-$STAMP"
        fi
    done
    run_steamcmd
    STEAM_EXIT=$?
fi

if [ "$STEAM_EXIT" -ne 0 ]; then
    echo "SteamCMD failed with exit code $STEAM_EXIT"
    exit "$STEAM_EXIT"
fi

# The server no longer ships the Steam client library; Steamworks loads it from ~/.steam/sdk64
mkdir -p /mnt/server/.steam/sdk64
cp -v /opt/steamcmd/linux64/steamclient.so /mnt/server/.steam/sdk64/steamclient.so

chmod +x /mnt/server/sbox-server 2>/dev/null || true

chown -R 999:999 /mnt/server
