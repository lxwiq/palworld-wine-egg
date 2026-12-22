# Palworld (Wine) — Pelican / Pterodactyl egg

A Palworld dedicated server egg that runs the **Windows** server binary under **Wine**, so that
**server-side mods actually work**.

Built and maintained by [BagueToast](https://baguetoast.com), a French game server host.

Tested with Palworld 1.1, UE4SS 4.0.0 and PalSchema 0.6.73.

There are already Palworld eggs for the native Linux build and for Proton. This one exists because
neither of them can load UE4SS mods.

## Why Wine and not Proton

Two separate reasons stack up:

1. **Windows, not Linux.** Pocketpair's own documentation states that server-side mods only work on
   the *Windows* edition of the dedicated server. So the Linux build is out, whatever you do.
2. **Wine, not Proton.** UE4SS is injected through a **`dwmapi.dll` proxy**. For that proxy to be
   picked up instead of the built-in DLL, the loader needs `WINEDLLOVERRIDES="dwmapi=n,b"`. Plain
   Wine honours that; Proton's more isolated loader does not, which is why "it works under Proton"
   is a claim that keeps failing for people trying to run mods.

This egg therefore installs the Windows depot (`+@sSteamCmdForcePlatformType windows`) and runs it
with `wine64` from a `yolks:wine_*` image.

## Requirements

- **Two allocations.** The game port, plus a second port for the Palworld REST API (`QUERY_PORT`).
  This is not optional — see the startup detection section below.
- A `ghcr.io/parkervcp/yolks:wine_*` image. `wine_staging` is the default and recommended.
- ~20 GB disk, and 16 GB RAM is a sane starting point.

## Installation

Download `egg-palworld-wine.json` and import it through your panel
(*Admin → Eggs → Import Egg*), then create a server from it and remember to add the second
allocation.

## Startup detection — the part that trips everyone up

**Under headless Wine, the Palworld engine writes nothing to stdout.** `Pal/Saved/Logs` stays empty
too. The usual `"done"` string that panels look for (`Running Palworld dedicated server on`) will
therefore *never* appear, and your server sits in `starting` forever even though it is running
perfectly.

Things that do **not** fix this, and that you should not waste time on:

- Adding `-log`, or switching to `PalServer-Win64-Shipping-Cmd.exe` (the console-subsystem twin).
  Under headless Wine this **hangs the boot**: UE4SS injects, then startup stalls halfway.
- Tailing an engine log file. There isn't one.

What this egg does instead: a background poller probes the game's own REST API and prints the
expected line once the server genuinely answers.

```sh
(until curl -sf -m 3 -u "admin:${ADMIN_PASSWORD}" \
   "http://localhost:${QUERY_PORT}/v1/api/info" >/dev/null 2>&1; do sleep 5; done;
 echo "Running Palworld dedicated server on port ${SERVER_PORT}") &
```

This is strictly better than the original detection: the server is reported as started when it
actually responds, rather than when it happens to print a sentence.

## Modding

Set **`ENABLE_UE4SS = 1`**. On boot, the startup command downloads the
[Palworld build of UE4SS](https://github.com/Okaetsu/RE-UE4SS/releases) (Palworld needs its own
because of engine changes) into `Pal/Binaries/Win64/ue4ss/`, then sets up the `dwmapi.dll` proxy and
the DLL override. Turning the toggle back off renames the proxy away, so you can disable modding
without reinstalling.

Lua mods go in `Pal/Binaries/Win64/ue4ss/Mods/<ModName>/scripts/main.lua`, enabled via `mods.txt`,
`mods.json` and an empty `enabled.txt` in the mod folder.

Optionally set **`ENABLE_PALSCHEMA = 1`** to also install
[PalSchema](https://github.com/Okaetsu/PalSchema), which edits the game's data tables from plain
`.json` files without conflicting with other mods — it is the `PackageName` reserved by Pocketpair's
official mod SDK. Mods go in `ue4ss/Mods/PalSchema/mods/<ModName>/raw/*.json`, for example:

```json
{ "DT_PalMonsterParameter": { "Kitsunebi": { "WorkSuitability_EmitFlame": 3 } } }
```

### Versions

PalSchema is compiled against one exact UE4SS build, named in its release notes. **Change both
variables together:**

| Palworld | `UE4SS_VERSION` | `PALSCHEMA_VERSION` |
|---|---|---|
| 1.1 | `palworld-4.0.0` | `0.6.73` |

Older PalSchema releases start on Palworld 1.1, but miss game signatures and warn that worlds with
invalid items will crash on load.

Change the variables and restart: no reinstall needed. If either download fails, neither is
replaced and the server starts with what it already has. Your mods, `mods.txt` and `load_order.txt`
are kept; `UE4SS-settings.ini` is replaced by the one from the new version.

### Mods and crossplay

Server-side-only mods (Lua logic, data tables, announcements) keep **full crossplay**: Xbox,
Game Pass and PS5 players join normally and install nothing. Mods that need files on the *client*
(new assets, LogicMods with cooked `.pak`s) exclude consoles entirely, since they cannot install
mods. Plan accordingly if you host for others.

## Updates

The Wine image updates the game on every boot when `AUTO_UPDATE = 1`. The startup command only steps
in when that update failed (Steam sometimes retires the installed manifest and answers
`Access Denied`): it clears the Steam cache and tries again, up to 3 times. A healthy server does
not re-read its 6 GB of game files on every restart.

Reinstalling keeps your worlds and your `PalWorldSettings.ini`.

## Upgrading from the July 2026 version of this egg

1. Import the new egg over the old one, and update the startup command of your existing servers.
2. If a server still has `PALSCHEMA_VERSION` set to `0.6.1`, set it to `0.6.73`.
3. Restart. `ALLOW_CONNECT_PLATFORM` is gone, as it had no effect: use `CrossplayPlatforms` in
   `PalWorldSettings.ini`.

## Other notes

- `-useperfthreads -NoAsyncLoadingThread -UseMultithreadForDS` are left out on purpose: Pocketpair's
  [documentation](https://docs.palworldgame.com/settings-and-operation/arguments) says leaving them
  unset may improve performance since 1.0.

- **RCON is deprecated** since Palworld 1.0. This egg forces it off and drives the server through
  the REST API instead: the stop command (`shutdown 5`) and a `save` command are both translated
  into REST calls by the startup wrapper.
- The Windows build reads its config from `Pal/Saved/Config/**Windows**Server/PalWorldSettings.ini`,
  not `LinuxServer`. A frequent cause of "my settings are ignored".
- `WINETRICKS_RUN=vcrun2022` installs the MSVC runtimes UE4SS needs. It runs once, on first boot.
- Known upstream issue: UE4SS
  [#1091](https://github.com/UE4SS-RE/RE-UE4SS/issues/1091) can reset player characters on join.
  Test with a copy of your world first.
  Pak mods do not need UE4SS, so leave the toggle off if you only use those.

## Development

`egg-palworld-wine.json` is generated. Edit `src/startup.sh` or `src/install.sh`, then:

```sh
./build.py       # rebuild the egg
./tests/run.sh   # run the startup command with SteamCMD, Wine and downloads stubbed
```

## Credits

- [BagueToast](https://baguetoast.com): this egg.

- Derived from the Palworld eggs maintained by [pelican-eggs](https://github.com/pelican-eggs/eggs).
- [RE-UE4SS](https://github.com/UE4SS-RE/RE-UE4SS) and the Palworld build by
  [Okaetsu](https://github.com/Okaetsu/RE-UE4SS).
- [PalSchema](https://github.com/Okaetsu/PalSchema) by Okaetsu.
- Config parser: [Palworld-Config-Parser-Tool](https://github.com/pelican-eggs/Palworld-Config-Parser-Tool).

## License

MIT — see [LICENSE](LICENSE).
