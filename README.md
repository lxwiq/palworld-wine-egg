# Palworld (Wine) — Pelican / Pterodactyl egg

A Palworld dedicated server egg that runs the **Windows** server binary under **Wine**, so that
**server-side mods actually work**.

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

Set **`ENABLE_UE4SS = 1`**. The installer places UE4SS (the
[`experimental-palworld`](https://github.com/Okaetsu/RE-UE4SS/releases/tag/experimental-palworld)
build, which Palworld requires because of its engine changes) into `Pal/Binaries/Win64/ue4ss/`,
and the startup command flips the `dwmapi.dll` proxy plus the DLL override accordingly. Turning the
toggle back off renames the proxy away, so you can disable modding without reinstalling.

Lua mods go in `Pal/Binaries/Win64/ue4ss/Mods/<ModName>/scripts/main.lua`, enabled via `mods.txt`,
`mods.json` and an empty `enabled.txt` in the mod folder.

Optionally set **`ENABLE_PALSCHEMA = 1`** to also install
[PalSchema](https://github.com/Okaetsu/PalSchema), which edits the game's data tables from plain
`.json` files without conflicting with other mods — it is the `PackageName` reserved by Pocketpair's
official mod SDK. Mods go in `ue4ss/Mods/PalSchema/mods/<ModName>/raw/*.json`, for example:

```json
{ "DT_PalMonsterParameter": { "Kitsunebi": { "WorkSuitability_EmitFlame": 3 } } }
```

PalSchema is compiled against the exact UE4SS build above, so keep the two in step.

### Mods and crossplay

Server-side-only mods (Lua logic, data tables, announcements) keep **full crossplay**: Xbox,
Game Pass and PS5 players join normally and install nothing. Mods that need files on the *client*
(new assets, LogicMods with cooked `.pak`s) exclude consoles entirely, since they cannot install
mods. Plan accordingly if you host for others.

## Other notes

- **RCON is deprecated** since Palworld 1.0. This egg forces it off and drives the server through
  the REST API instead: the stop command (`shutdown 5`) and a `save` command are both translated
  into REST calls by the startup wrapper.
- The Windows build reads its config from `Pal/Saved/Config/**Windows**Server/PalWorldSettings.ini`,
  not `LinuxServer`. A frequent cause of "my settings are ignored".
- `WINETRICKS_RUN=vcrun2022` installs the MSVC runtimes UE4SS needs. It runs once, on first boot.
- Known upstream issue: UE4SS
  [#1091](https://github.com/UE4SS-RE/RE-UE4SS/issues/1091) can reset player characters on join.
  Pak mods do not need UE4SS, so leave the toggle off if you only use those.

## Credits

- Derived from the Palworld eggs maintained by [pelican-eggs](https://github.com/pelican-eggs/eggs).
- [RE-UE4SS](https://github.com/UE4SS-RE/RE-UE4SS) and the Palworld build by
  [Okaetsu](https://github.com/Okaetsu/RE-UE4SS).
- [PalSchema](https://github.com/Okaetsu/PalSchema) by Okaetsu.
- Config parser: [Palworld-Config-Parser-Tool](https://github.com/pelican-eggs/Palworld-Config-Parser-Tool).

## License

MIT — see [LICENSE](LICENSE).
