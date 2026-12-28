# s&box Dedicated Server - Pelican Egg

Pelican Egg and Docker image for the s&box Dedicated Server, running natively on Linux.

Follows Facepunch's [Dedicated Servers documentation](https://sbox.game/dev/doc/networking/dedicated-servers/).

## Status / Disclaimer

This egg is experimental. s&box is still in development and the server may break with any game update.
The initial startup may appear stuck — this is normal while assets are being downloaded. Monitor progress via the network graph in the panel.

**Known issues:**
- Sometimes the initial installation fails and the server needs to be recreated. I am already on it. 
- Console commands sent from the panel (e.g. `status`) reach the terminal but s&box does not answer them.
- With `SBOX_AUTO_UPDATE=1` the server updates itself on every start. The first start takes longer, because SteamCMD updates itself first. If an update fails, it is tried once more without SteamCMD's record of the installed build (see below). If that fails too, the console shows a warning and the installed version starts; use **Reinstall** in the panel if it keeps failing (settings and data are kept).

### Update fails with "state is 0x6"

If the install ends with `Error! App '1892930' state is 0x6 after update job` (or `Missing configuration`), SteamCMD's cached app state is stale. The install script runs `+app_info_update 1` before `+app_update` to avoid this. If SteamCMD still fails, the install script moves `steamapps/appmanifest_1892930.acf`, `steamapps/downloading` and `steamapps/temp` aside (renamed to `*.bak-<timestamp>`) and tries once more. Those backups can be deleted once the server runs. If the retry fails too, check the free disk space and reinstall. The game files stay and `validate` only downloads what changed.

The same error can stop the update on a normal start: Steam may refuse the file lists of the installed build once a newer one is out (`Failed to get manifest request code, 'Access Denied'` in `Steam/logs/content_log.txt`). The entrypoint then moves the same three items to `steamapps/update-state-backup` and tries once more, which compares the files on disk and takes a few minutes. The backup is removed when the update works and put back when it does not.

## Overview

- **Docker Image**: `ghcr.io/freshdoktor/yolks:sbox`
- **Base**: `ghcr.io/parkervcp/yolks:ubuntu` with SteamCMD (and a .NET 10 runtime as fallback for older server builds)
- **Steam App ID**: `1892930`
- **Start command**: `./sbox-server +game <game> [map] +hostname "<name>"`. The server ships its own .NET runtime in `bin/dotnet`.
- **Stop command**: `quit`. Shuts the server down cleanly, so players are told that the server is gone instead of timing out (as with `^C`).

### Steam client library

The server no longer ships `steamclient.so`, but needs it in `~/.steam/sdk64/` to start Steamworks. The install script copies it there from SteamCMD, and the entrypoint refreshes it from `.steamcmd/linux64/` on every start.

### Older servers

Servers created with an earlier version of this egg keep their old startup command (`dotnet sbox-server.dll ...`). The entrypoint rewrites it to `./sbox-server` when the installed build no longer has `sbox-server.dll`, so they keep working without editing the startup. You can also replace the startup command on the server's Startup page with the new one from the egg.

## Connecting

By default s&box routes connections through Steam's relay, so the server's IP is not exposed. Once the game has created a lobby, run `status` in the server console to see the lobby ID, then join from the client console with `connect <lobbyId>` (without the `steamid:` prefix). Set `ENABLE_DIRECT_CONNECT=1` to advertise the allocated port instead.

For testing several instances on one machine, Facepunch documents `+net_allow_local 1` (add it to Extra Arguments). Clients on that machine then join with `connect local`.

## Steam Workshop content

Since the "Making Waves" update (November 2026) the server loads games, maps and addons from the Steam Workshop, as described in Facepunch's [Workshop for Dedicated Servers](https://sbox.game/dev/doc/networking/dedicated-servers/server-workshop). There are two ways to choose the items:

- **Collection**: put the collection's ID (the `id=` part of its `steamcommunity.com/sharedfiles/filedetails/?id=<ID>` URL) in `WORKSHOP_COLLECTION`. The entrypoint passes it as `+host_workshop_collection <ID>`. Items added to or removed from the collection on Steam apply on the next start, without changes to the server. The collection must be published and publicly visible (check the link in a private browser window), otherwise the server cannot find it and logs `Workshop item <ID> doesn't exist, or the Workshop couldn't be asked about it`.
- **Item list**: list the item IDs as a JSON array in `config/workshop.json` in the file manager, e.g. `[3840940270, 3828570091]`.

The server installs new items and updates existing ones every time it starts. SteamCMD keeps logging in anonymously; Facepunch's docs do not mention a login or the game server token for Workshop downloads.

## Server-only scripts

`*.server.csx` files in the server's `core/` folder run on the server without a Workshop addon. Do not change them there while the server runs: s&box reloads them at once, and the scripts of most addons then fail with `Cannot access a disposed object` until a restart.

Upload them to `core-update/` instead, with the same subfolders as in `core/` (for example `core-update/myscript/my.server.csx`). The running server ignores that folder. On the next start the entrypoint moves the files to `core/`, replacing older ones, and lists them in the console. To remove a script, delete it from `core/` while the server is stopped.

## Project Structure

```
.
├── egg-sbox.json                        # Pelican Egg definition
├── yolks/sbox/
│   ├── Dockerfile                       # Docker image (runtime)
│   ├── entrypoint.sh                    # Server startup script
│   └── build.sh                         # Local build script
├── scripts/
│   ├── install.sh                       # Readable copy of egg install script
│   └── entrypoint.sh                    # Readable copy of entrypoint script
└── .github/workflows/
    └── docker-publish.yml               # CI/CD: build + push to GHCR
```

The `scripts/` directory contains readable copies of the scripts embedded in `egg-sbox.json` and `yolks/sbox/entrypoint.sh` for easier review. The actual scripts used are the ones in the egg JSON and the Docker image.

### Install vs Runtime

- **Install** (`egg-sbox.json` script): Runs once in `ghcr.io/parkervcp/installers:ubuntu` as root. Downloads SteamCMD and s&box server files to `/mnt/server`.
- **Runtime** (`yolks/sbox/`): Custom image based on `ghcr.io/parkervcp/yolks:ubuntu` with SteamCMD pre-installed. Wings mounts the image read-only and SteamCMD has to update itself, so the entrypoint runs it from a copy in the server's `.steamcmd/` folder (about 260 MB, can be left out of backups). Updates the Steam client library and runs the server via `./sbox-server` as non-root `container` user.

## Variables

| Variable | Default | Description |
|---|---|---|
| `GAME` | `facepunch.sandbox` | Game mode (e.g. `facepunch.sandbox`, `thieves.terrortown`) |
| `SERVER_NAME` | `s&box Server` | Server name in browser |
| `MAP` | (empty) | Map to load (empty = default) |
| `MAX_PLAYERS` | `8` | Maximum player count (reserved, currently controlled by the game mode) |
| `WORKSHOP_COLLECTION` | (empty) | Steam Workshop collection ID, optional. Passed as `+host_workshop_collection`, see [Steam Workshop content](#steam-workshop-content) |
| `SBOX_EXTRA_ARGS` | (empty) | Additional startup arguments |
| `SBOX_AUTO_UPDATE` | `1` | Auto-update via SteamCMD on startup (without `validate`, which only the install script runs) |
| `ENABLE_DIRECT_CONNECT` | `0` | Set to `1` to advertise direct connections and bypass Steam relay |
| `SERVER_PORT` | (allocation) | Set by Wings to the server's primary allocation port, not an egg variable. Only used when `ENABLE_DIRECT_CONNECT=1` |
| `QUERY_PORT` | (empty) | Steam server browser query port, optional |
| `TOKEN` | (empty) | Steam game server token (`+net_game_server_token`), optional (hidden). Keeps the Steam ID stable across restarts. Passed as `${TOKEN}` so crash output in the console does not show the token |
| `SBOX_BRANCH` | (empty) | SteamCMD beta branch, e.g. `staging` (hidden). Staging servers may not be joinable by everyone |

## Building the Docker Image Locally

```bash
cd yolks/sbox
./build.sh
# or manually:
docker build -t ghcr.io/freshdoktor/yolks:sbox .
```

To build and push a beta image for testing on Wings without touching the production tag:

```bash
cd yolks/sbox
bash build.sh ghcr.io/freshdoktor/yolks:sbox-beta
docker push ghcr.io/freshdoktor/yolks:sbox-beta
```

In the Pelican panel, switch the server's Docker Image to `sbox-beta` under Startup to test it. Switch back to `sbox` once verified.

## Testing

```bash
docker run -it \
  -e GAME=facepunch.sandbox \
  -e SERVER_NAME=Test \
  -e MAX_PLAYERS=8 \
  -e SERVER_PORT=27015 \
  -e SBOX_AUTO_UPDATE=1 \
  ghcr.io/freshdoktor/yolks:sbox
```

The server should start and output `Server started! (SteamID: ...)`. The egg uses that line to mark the server as running. Wings matches it as plain text (a regex would need the `regex:` prefix).

## Pelican Installation

1. Import `egg-sbox.json` in the Pelican Panel under Eggs.
2. Create a new server and select the egg.
3. The image `ghcr.io/freshdoktor/yolks:sbox` is used automatically.

## CI/CD

The GitHub Actions workflow automatically builds and pushes the Docker image to `ghcr.io/freshdoktor/yolks:sbox` on:

- Push to `main` with changes to `yolks/sbox/Dockerfile`, `yolks/sbox/entrypoint.sh`, or the workflow itself
- Manual trigger via `workflow_dispatch`
