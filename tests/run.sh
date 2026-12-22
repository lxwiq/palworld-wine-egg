#!/bin/bash
# Runs the real startup command in a sandbox, with SteamCMD, Wine and the network stubbed.
# Needs bash and python3.
set -u
cd "$(dirname "$0")/.." || exit 1
./build.py --check || exit 1
BOX=$(mktemp -d); trap 'rm -rf "$BOX"' EXIT
C=$BOX/c; W=$C/Pal/Binaries/Win64; B=$BOX/bin; PS=$W/ue4ss/Mods/PalSchema
mkdir -p "$W" "$B" "$C/steamcmd" "$C/steamapps" "$BOX/tmp"
stub() { printf '#!/bin/bash\n%s\n' "$2" > "$1"; chmod +x "$1"; }
stub "$B/pkill" 'exit 0'
stub "$B/sleep" 'exit 0'
stub "$B/wine" 'if [ "$1" = --version ]; then echo wine-test; else echo "GAME $*"; echo "OVERRIDES=$WINEDLLOVERRIDES"; fi'
stub "$C/steamcmd/steamcmd.sh" "echo STEAMCMD; echo '\"StateFlags\" \"4\"' > '$C/steamapps/appmanifest_2394010.acf'"
# Fake releases: DOWN=<pattern> makes the matching download fail.
stub "$B/curl" 'out=; url=; while [ $# -gt 0 ]; do case "$1" in -o) out=$2; shift;; http*) url=$1;; esac; shift; done
case "$url" in http://localhost*) exit 0;; esac
[ -n "${DOWN:-}" ] && case "$url" in *$DOWN*) exit 22;; esac
python3 - "$out" "$url" <<"PY"
import sys, zipfile
out, url = sys.argv[1:]
with zipfile.ZipFile(out, "w") as z:
    if "RE-UE4SS" in url:
        for n in ("dwmapi.dll", "ue4ss/UE4SS.dll", "ue4ss/Mods/mods.txt"): z.writestr(n, url)
    else:
        for n in ("PalSchema/dlls/main.dll", "PalSchema/enabled.txt"): z.writestr(n, url)
PY'
python3 -c "import json; print(json.load(open('egg-palworld-wine.json'))['startup'])" > "$BOX/startup"
sed "s|/tmp/|$BOX/tmp/|g; s|/home/container|$C|g; s|{{|\${|g; s|}}|}|g" "$BOX/startup" > "$BOX/s" && mv "$BOX/s" "$BOX/startup"
boot() { # boot VAR=value...
  OUT=$(cd "$C" && env PATH="$B:$PATH" SRCDS_APPID=2394010 WINDOWS_INSTALL=1 AUTO_UPDATE=1 ADMIN_PASSWORD=pw \
    SERVER_NAME='My server' SERVER_PORT=1000 QUERY_PORT=1001 MAX_PLAYERS=8 "$@" \
    bash -c 'STARTUP=$(cat "$0"); eval ${STARTUP}; wait' "$BOX/startup" < /dev/null 2>&1); }
FAIL=0
ok() { local label=$1; shift; if "$@"; then echo "ok   $label"; else echo "FAIL $label"; FAIL=1; fi; }
has() { grep -qF -- "$1" <<< "$OUT"; }
no() { ! "$@"; }
is() { [ "$(cat "$1" 2>/dev/null)" = "$2" ]; }
INI=$C/Pal/Saved/Config/WindowsServer/PalWorldSettings.ini

boot
ok "missing manifest: update repaired" has STEAMCMD
ok "game started, detection line printed" has "Running Palworld dedicated server on port 1000"
ok "mods off: nothing downloaded" no test -e "$W/dwmapi.dll"
ok "settings written" grep -q 'RESTAPIPort=1001' "$INI"
ok "server name with a space" grep -q 'ServerName="My server"' "$INI"
boot
ok "healthy manifest: SteamCMD not run again" no has STEAMCMD
ok "settings not duplicated" test "$(grep -o RESTAPIPort= "$INI" | wc -l)" -eq 1
boot SERVER_PASSWORD=secret SERVER_NAME='a/b & \1 "x",AdminPassword="pwned'
ok "server password written without the parser" grep -q '[(,]ServerPassword="secret"' "$INI"
ok "special characters stay inside the name" grep -qF 'ServerName="a/b & \1 x,AdminPassword=pwned"' "$INI"
ok "admin password untouched" grep -q '[(,]AdminPassword="pw"' "$INI"
printf '[/Script/Pal.PalGameWorldSettings]\r\nOptionSettings=(ExpRate=2.5,ServerName="old, name",ServerPassword="old",CrossplayPlatforms=(Steam,Xbox))\r\n' > "$INI"
boot
ok "other settings kept" grep -q 'ExpRate=2.5,ServerName="My server",ServerPassword="",CrossplayPlatforms=(Steam,Xbox))' "$INI"
boot ENABLE_UE4SS=1 ENABLE_PALSCHEMA=1
ok "pair installed" is "$W/ue4ss/.installed-version" palworld-4.0.0
ok "PalSchema marker" is "$PS/.installed-version" 0.6.73
ok "proxy override set" has "OVERRIDES=dwmapi=n,b"
echo "MyMod : 1" > "$W/ue4ss/Mods/mods.txt"; mkdir -p "$PS/mods/Mine"
boot ENABLE_UE4SS=1 ENABLE_PALSCHEMA=1
ok "same versions: no download" no has Downloading
boot ENABLE_UE4SS=1 ENABLE_PALSCHEMA=1 UE4SS_VERSION=new PALSCHEMA_VERSION=9 DOWN=PalSchema
ok "half a pair available: nothing replaced" is "$W/ue4ss/.installed-version" palworld-4.0.0
ok "failed download still starts the game" has "GAME "
boot ENABLE_UE4SS=1 ENABLE_PALSCHEMA=1 UE4SS_VERSION=new PALSCHEMA_VERSION=9
ok "upgrade: UE4SS" is "$W/ue4ss/.installed-version" new
ok "upgrade: PalSchema" is "$PS/.installed-version" 9
ok "upgrade keeps mods.txt" is "$W/ue4ss/Mods/mods.txt" "MyMod : 1"
ok "upgrade keeps PalSchema mods" test -d "$PS/mods/Mine"
boot ENABLE_UE4SS=1 UE4SS_VERSION=new
ok "PalSchema off: no longer loaded" no test -e "$PS/enabled.txt"
boot ENABLE_UE4SS=1 ENABLE_PALSCHEMA=1 UE4SS_VERSION=new PALSCHEMA_VERSION=9
ok "PalSchema on again" test -e "$PS/enabled.txt"
boot
ok "UE4SS off: proxy moved away" test -e "$W/dwmapi.dll.off"
[ "$FAIL" = 0 ] || printf '%s\n' "--- last output" "$OUT"
exit $FAIL
