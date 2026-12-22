#!/bin/bash
# Palworld dedicated server (Windows build, run under Wine) - install script
#
# Server files: /mnt/server
# Install image: ghcr.io/parkervcp/installers:debian
#
# This installs the WINDOWS depot (WINDOWS_INSTALL=1), which is then executed by
# wine from a ghcr.io/parkervcp/yolks:wine_* image. That image's entrypoint handles
# AUTO_UPDATE by calling ./steamcmd/steamcmd.sh relative to /home/container, which
# is why steamcmd is installed into /mnt/server/steamcmd here.
#
# Why Windows + Wine rather than the native Linux build: Pocketpair's own docs state
# that server-side mods only work on the Windows edition of the dedicated server.
# Why Wine rather than Proton: UE4SS is injected through a dwmapi.dll proxy, which
# needs WINEDLLOVERRIDES="dwmapi=n,b" - handled in the startup command.

if [[ "${STEAM_USER}" == "" ]] || [[ "${STEAM_PASS}" == "" ]]; then
    echo -e "Steam user is not set.\n"
    echo -e "Using anonymous user.\n"
    STEAM_USER=anonymous
    STEAM_PASS=""
    STEAM_AUTH=""
else
    echo -e "User set to ${STEAM_USER}"
fi

## download and install steamcmd
cd /tmp
mkdir -p /mnt/server/steamcmd
curl -sSL -o steamcmd.tar.gz https://steamcdn-a.akamaihd.net/client/installer/steamcmd_linux.tar.gz
tar -xzvf steamcmd.tar.gz -C /mnt/server/steamcmd
mkdir -p /mnt/server/steamapps # fixes a steamcmd disk write error when this folder is missing
cd /mnt/server/steamcmd

# steamcmd needs this even when running as root; ownership is fixed again at the end.
chown -R root:root /mnt/server
export HOME=/mnt/server

## Drop stale SteamCMD metadata before updating. On a large version jump the cached
## appinfo can still reference an OLD manifest that Steam no longer serves, which
## surfaces as 'Access Denied'. A clean cache forces fresh resolution and always
## pulls the current build. Pal/Saved (your worlds) is never touched.
rm -rf /mnt/server/Steam/appcache /mnt/server/Steam/depotcache /mnt/server/steamapps/appmanifest_${SRCDS_APPID}.acf /mnt/server/steamapps/downloading

## install the game (Windows depot forced)
./steamcmd.sh +force_install_dir /mnt/server +login ${STEAM_USER} ${STEAM_PASS} ${STEAM_AUTH} $( [[ "${WINDOWS_INSTALL}" == "1" ]] && printf %s '+@sSteamCmdForcePlatformType windows' ) +app_update ${SRCDS_APPID} $( [[ -z ${SRCDS_BETAID} ]] || printf %s "-beta ${SRCDS_BETAID}" ) $( [[ -z ${SRCDS_BETAPASS} ]] || printf %s "-betapassword ${SRCDS_BETAPASS}" ) ${INSTALL_FLAGS} validate +quit

## 32 bit steamclient
mkdir -p /mnt/server/.steam/sdk32
cp -v linux32/steamclient.so ../.steam/sdk32/steamclient.so

## 64 bit steamclient
mkdir -p /mnt/server/.steam/sdk64
cp -v linux64/steamclient.so ../.steam/sdk64/steamclient.so

## Seed the config file. Note this is WindowsServer, not LinuxServer: the Windows
## build reads Pal/Saved/Config/WindowsServer/PalWorldSettings.ini. Getting this
## wrong is a common cause of "my settings are ignored".
# An existing file is kept, so a reinstall does not wipe your world settings.
CONFIG_DIR=/mnt/server/Pal/Saved/Config/WindowsServer
mkdir -p "$CONFIG_DIR"
if [ -f "$CONFIG_DIR/PalWorldSettings.ini" ]; then
    echo "Config file already exists, keeping it"
else
    cp /mnt/server/DefaultPalWorldSettings.ini "$CONFIG_DIR/PalWorldSettings.ini"
fi

cd /mnt/server
echo "Downloading the config parser helper"
# Optional: without it, the startup command writes the settings it needs by itself.
if curl -sSL --fail --retry 3 -o PalworldServerConfigParser https://github.com/pelican-eggs/Palworld-Config-Parser-Tool/releases/latest/download/PalworldServerConfigParser-linux-amd64; then
    chmod +x PalworldServerConfigParser
else
    echo "[WARN] Config parser download failed, continuing without it"
    rm -f PalworldServerConfigParser
fi

# Remove any legacy winmm injector: loading UE4SS twice crashes the server.
rm -f /mnt/server/Pal/Binaries/Win64/winmm.dll /mnt/server/Pal/Binaries/Win64/winmm.dll.off /mnt/server/Pal/Binaries/Win64/dwmapi.dll.off /mnt/server/Pal/Binaries/Win64/UE4SS.dll /mnt/server/Pal/Binaries/Win64/UE4SS-settings.ini

## UE4SS and PalSchema are NOT installed here: the startup command downloads them, as a
## matched pair, whenever the installed version differs from UE4SS_VERSION /
## PALSCHEMA_VERSION. Dropping the markers makes a reinstall fetch clean copies.
## Your mods and your mods.txt are left alone.
rm -f /mnt/server/Pal/Binaries/Win64/UE4SS_INSTALL_FAILED.txt /mnt/server/Pal/Binaries/Win64/ue4ss/.installed-version /mnt/server/Pal/Binaries/Win64/ue4ss/Mods/PalSchema/.installed-version

echo "-----------------------------------------"
echo "Installation completed."
echo "Runtime: a yolks:wine_* image (wine64) - NOT Proton."
echo "Remember to allocate a SECOND port: the REST API listens on QUERY_PORT."
echo "-----------------------------------------"
