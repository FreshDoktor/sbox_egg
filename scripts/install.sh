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
/opt/steamcmd/steamcmd.sh +force_install_dir /mnt/server \
    +login anonymous \
    +app_info_update 1 \
    +app_update 1892930 ${BRANCH_ARG} validate \
    +quit

# The server no longer ships the Steam client library; Steamworks loads it from ~/.steam/sdk64
mkdir -p /mnt/server/.steam/sdk64
cp -v /opt/steamcmd/linux64/steamclient.so /mnt/server/.steam/sdk64/steamclient.so

chmod +x /mnt/server/sbox-server 2>/dev/null || true

chown -R 999:999 /mnt/server
