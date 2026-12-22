# Readable source of the egg's startup command. build.py strips comments and joins the
# lines, because the wine image entrypoint evals an UNQUOTED single line. Therefore:
#   - full-line comments only, and every line must be valid once joined with a space;
#   - never write two closing braces in a row (the entrypoint rewrites them).

# --- Game update. The image entrypoint has already run app_update at this point. Only step in
# when it failed: Steam sometimes retires the installed manifest ('Access Denied'), which leaves
# StateFlags at something other than 4. A clean cache then forces a fresh resolution.
ACF="/home/container/steamapps/appmanifest_${SRCDS_APPID}.acf";
if [ "${AUTO_UPDATE:-1}" = "1" ] && ! grep -qE '"StateFlags"[[:space:]]+"4"' "$ACF" 2>/dev/null; then
  echo "[update] The Steam update is incomplete, repairing it with a clean cache...";
  UPD_OK=0;
  for i in 1 2 3; do
    echo "[update] SteamCMD (attempt $i/3)...";
    rm -rf /home/container/Steam/appcache /home/container/Steam/depotcache "$ACF" /home/container/steamapps/downloading;
    if /home/container/steamcmd/steamcmd.sh +force_install_dir /home/container +login "${STEAM_USER:-anonymous}" ${STEAM_PASS} $( [ "${WINDOWS_INSTALL}" = "1" ] && printf %s '+@sSteamCmdForcePlatformType windows' ) +app_update ${SRCDS_APPID} validate +quit; then UPD_OK=1; break; fi;
    sleep 10;
  done;
  [ "$UPD_OK" = "1" ] || echo "[update] WARNING: update failed 3 times, starting the installed version.";
fi;

# --- Mod loader: UE4SS and PalSchema are a matched pair, so they are replaced together or not at all.
W=/home/container/Pal/Binaries/Win64;
PS="$W/ue4ss/Mods/PalSchema";
UV="${UE4SS_VERSION:-palworld-4.0.0}";
PV="${PALSCHEMA_VERSION:-0.6.73}";
fetch_zip() { for i in 1 2 3; do if curl -sSL --fail -m 120 -o "$2" "$1" && python3 -I -c "import sys,zipfile; sys.exit(zipfile.ZipFile('$2').testzip() is not None)"; then return 0; fi; sleep 3; done; return 1; };
unpack_zip() { python3 -I -c "import os,zipfile; z=zipfile.ZipFile('$1'); keep=('Mods/mods.txt','load_order.txt'); [z.extract(n,'$2') for n in z.namelist() if not (n.endswith(keep) and os.path.exists(os.path.join('$2',n)))]"; };
if [ "${ENABLE_UE4SS:-0}" = "1" ]; then
  if [ -f "$W/dwmapi.dll.off" ]; then mv -f "$W/dwmapi.dll.off" "$W/dwmapi.dll"; fi;
  GET_U=0; GET_P=0; DL_OK=1;
  if [ ! -f "$W/dwmapi.dll" ] || [ "$(cat "$W/ue4ss/.installed-version" 2>/dev/null)" != "$UV" ]; then
    GET_U=1;
    echo "[mods] Downloading UE4SS $UV...";
    fetch_zip "https://github.com/Okaetsu/RE-UE4SS/releases/download/$UV/UE4SS-Palworld.zip" /tmp/ue4ss.zip || DL_OK=0;
  fi;
  if [ "${ENABLE_PALSCHEMA:-0}" = "1" ]; then
    if [ ! -f "$PS/dlls/main.dll" ] || [ "$(cat "$PS/.installed-version" 2>/dev/null)" != "$PV" ]; then
      GET_P=1;
      echo "[mods] Downloading PalSchema $PV...";
      fetch_zip "https://github.com/Okaetsu/PalSchema/releases/download/$PV/PalSchema_$PV.zip" /tmp/palschema.zip || DL_OK=0;
    fi;
  fi;
  if [ "$DL_OK" = "1" ]; then
    if [ "$GET_U" = "1" ]; then
      if unpack_zip /tmp/ue4ss.zip "$W"; then echo "$UV" > "$W/ue4ss/.installed-version"; echo "[mods] UE4SS $UV installed"; else echo "[mods] WARNING: could not unpack UE4SS"; fi;
    fi;
    if [ "$GET_P" = "1" ]; then
      if unpack_zip /tmp/palschema.zip "$W/ue4ss/Mods"; then echo "$PV" > "$PS/.installed-version"; echo "[mods] PalSchema $PV installed"; else echo "[mods] WARNING: could not unpack PalSchema"; fi;
    fi;
  else
    echo "[mods] WARNING: download failed, keeping what is already installed. Restart to try again.";
  fi;
  rm -f /tmp/ue4ss.zip /tmp/palschema.zip;
  export WINEDLLOVERRIDES="dwmapi=n,b;mscoree,mshtml=";
else
  if [ -f "$W/dwmapi.dll" ]; then mv -f "$W/dwmapi.dll" "$W/dwmapi.dll.off"; fi;
  export WINEDLLOVERRIDES="mscoree,mshtml=";
fi;
# UE4SS loads any mod folder holding an enabled.txt, so the toggle has to move that file.
if [ "${ENABLE_PALSCHEMA:-0}" = "1" ]; then
  if [ -f "$PS/enabled.txt.off" ]; then mv -f "$PS/enabled.txt.off" "$PS/enabled.txt"; fi;
  if [ -f "$PS/dlls/main.dll" ]; then mkdir -p "$PS/mods"; fi;
else
  if [ -f "$PS/enabled.txt" ]; then mv -f "$PS/enabled.txt" "$PS/enabled.txt.off"; fi;
fi;

# --- Leftovers of a previous run.
pkill -9 -f PalServer-Win64-Shipping >/dev/null 2>&1;
pkill -9 wineserver >/dev/null 2>&1;

# --- Console commands, translated to the REST API (RCON is deprecated since 1.0).
(while read -r cmd; do set -- $cmd; case "$1" in
  [Ss]hutdown) curl -sf -m 10 -u "admin:${ADMIN_PASSWORD}" -H "Content-Type: application/json" -d "{\"waittime\":${2:-5},\"message\":\"Server shutting down in ${2:-5}s\"}" "http://localhost:${QUERY_PORT}/v1/api/shutdown" >/dev/null && echo "[REST] shutdown ${2:-5}s sent" || echo "[REST] shutdown failed";;
  [Ss]ave) curl -sf -m 10 -X POST -u "admin:${ADMIN_PASSWORD}" -H "Content-Type: application/json" -d "{}" "http://localhost:${QUERY_PORT}/v1/api/save" >/dev/null && echo "[REST] save sent" || echo "[REST] save failed";;
  *) echo "[REST] unhandled command: ${cmd}";;
esac; done) < /dev/stdin &

# --- Settings. The parser is optional: the keys the egg depends on are always written below.
if [ -x ./PalworldServerConfigParser ]; then
  REST_API_ENABLED=True REST_API_PORT="${QUERY_PORT}" RCON_ENABLE=False ./PalworldServerConfigParser;
else
  echo "[config] PalworldServerConfigParser not found, writing the settings directly.";
fi;
INI=Pal/Saved/Config/WindowsServer/PalWorldSettings.ini;
mkdir -p "${INI%/*}";
[ -f "$INI" ] || cp DefaultPalWorldSettings.ini "$INI" 2>/dev/null;
# Values are read from the environment and never become code; quotes and control characters are dropped.
python3 -I -c 'import functools,os,re,sys;
p=sys.argv[1]; H="[/Script/Pal.PalGameWorldSettings]"; O="OptionSettings=(";
s=open(p,encoding="utf-8",errors="surrogateescape",newline="").read() if os.path.exists(p) else "";
s=s.replace("[/Script/Pal.PalGameSetting]",H);
s=s if O in s else H+chr(10)+O+"RESTAPIEnabled=True)"+chr(10);
raw=lambda n: re.sub(r"[\x00-\x1f\x22]","",os.environ.get(n,"")); quo=lambda n: chr(34)+raw(n)+chr(34);
put=lambda s,k,v: re.sub("([(,])"+k+r"=(\x22[^\x22]*\x22|[^,)]*)",lambda m: m[1]+k+"="+v,s,count=1) if re.search("[(,]"+k+"=",s) else s.replace(O,O+k+"="+v+",",1);
s=functools.reduce(lambda s,kv: put(s,kv[0],kv[1]),[("RCONEnabled","False"),("RCONPort",raw("QUERY_PORT")),("RESTAPIEnabled","True"),("RESTAPIPort",raw("QUERY_PORT")),("AdminPassword",quo("ADMIN_PASSWORD")),("ServerPassword",quo("SERVER_PASSWORD")),("ServerName",quo("SERVER_NAME")),("ServerPlayerMaxNum",raw("MAX_PLAYERS")),("PublicPort",raw("SERVER_PORT"))],s);
open(p,"w",encoding="utf-8",errors="surrogateescape",newline="").write(s)' "$INI" || echo "[config] WARNING: could not write the settings.";

# --- Startup detection: the engine is silent under headless Wine, so poll the REST API.
(echo "[boot] Waiting for the REST API on port ${QUERY_PORT} (the engine prints nothing under headless Wine).";
until curl -sf -m 3 -u "admin:${ADMIN_PASSWORD}" "http://localhost:${QUERY_PORT}/v1/api/info" >/dev/null 2>&1; do sleep 2; done;
echo "Running Palworld dedicated server on port ${SERVER_PORT}") &

# --- Game.
WINE_BIN=wine;
command -v wine64 >/dev/null 2>&1 && WINE_BIN=wine64;
echo "[wine] bin=$WINE_BIN version=$($WINE_BIN --version 2>/dev/null) UE4SS=${ENABLE_UE4SS:-0} PalSchema=${ENABLE_PALSCHEMA:-0} overrides=$WINEDLLOVERRIDES";
WINEESYNC=0 WINEFSYNC=0 $WINE_BIN /home/container/Pal/Binaries/Win64/PalServer-Win64-Shipping.exe -nullrhi
$(if [ "${PUBLIC_LOBBY:-True}" != "False" ]; then echo "-publiclobby"; fi)
-port={{SERVER_PORT}} -publicport={{SERVER_PORT}} -queryport={{QUERY_PORT}} -servername="{{SERVER_NAME}}" -players={{MAX_PLAYERS}}
$(if [ -n "$SERVER_PASSWORD" ]; then echo "-serverpassword=\"${SERVER_PASSWORD}\""; fi)
-adminpassword="{{ADMIN_PASSWORD}}"
$(WT=${WORKER_THREADS:-4}; if [ "$WT" != "0" ]; then echo "-NumberOfWorkerThreadsServer=$WT"; fi)
