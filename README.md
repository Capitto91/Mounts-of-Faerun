# Mounts of Faerûn

Baldur's Gate 3 mod: ride mounts as yourself. Mounting is a transformation, not a summon: the character becomes the
mount with themselves sitting on it, and keeps their own appearance, health, class, spells, inventory and equipment.

This repository holds the **source code** of the mod. The playable mod, with its models, textures and animations, is
the `.pak` release on Nexus Mods. Those assets are not here.

## Requirements

- Baldur's Gate 3.
- [BG3 Script Extender](https://github.com/Norbyte/bg3se) v33 or later.

## What is here

| Folder | Mod |
|---|---|
| `MountsOfFaerun/` | Mounts of Faerûn (`MNT_MonturasDeFaerun`), the main mod |
| `MountsOfFaerunCheats/` | Mounts of Faerûn - Cheats (`MNTT_MonturasTrucos`), optional: one button that gives every mount's horn |

Each folder follows the layout of the game's `.pak`:

| Path | Contents |
|---|---|
| `Mods/<mod>/meta.lsx` | Mod name, UUID, version and dependencies |
| `Mods/<mod>/ScriptExtender/` | Script Extender config and Lua scripts (server and client) |
| `Mods/<mod>/GUI/` | XAML pages of the mount menu |
| `Mods/<mod>/Scripts/thoth/helpers/` | Condition functions (`.khn`) |
| `Public/<mod>/Stats/Generated/` | Spells, statuses, passives, items and treasure tables |
| `Localization/<language>/` | Texts (Spanish and English), in the source `.xml` format |

Most stats and some Lua data files are written by the mod's generation tools; they are included as generated.

## Lua API for other mods

The main mod exposes its API to other Script Extender mods (server context):

```lua
local MNT = Mods.MNT_MonturasDeFaerun
MNT.Mount(character, "Rothe")         -- request mounting (async; returns false if the mount is unknown or already ridden)
MNT.Mount(character, "Rothe", { "_Marfega", "_Armadura_" })  -- same, hiding the mount pieces whose visual name
                                      -- contains those fragments (kept in the save until the next Mount)
MNT.Dismount(character)               -- dismount; returns true if the character was mounted
MNT.SeatOf(character)                 -- nil, or { mount = "Rothe", body = "ELF_F", seat = 1, status = "MNT_ROTHE_ELF_F_1" }
MNT.Mounts()                          -- { { key = "Rothe", name = "Rothe", requestStatus = "MNT_PEDIR_ROTHE" }, ... }
MNT.BodiesOf("Rothe")                 -- { "HUM_M", "ELF_FS", ... } body variants available for that mount
MNT.Subscribe("Mounted", function(character, mount, body) end)
MNT.Subscribe("Dismounted", function(character, mount, body) end)
MNT.GiveAllMaxed(character)           -- every mount's horn, all at max level with saddle, bedroll and armour (not while
                                      -- riding)
MNT.GiveHorns(character)              -- every mount horn the character doesn't have yet; returns how many (what the
                                      -- optional mod "Mounts of Faerûn - Cheats" calls)
MNT.MaxOutMounts(character)           -- every mount the player already has, to max level; returns how many went up
                                      -- (also called by the Cheats mod)
MNT.AddToHotbar(character, { "MY_CONTAINER" })  -- put spells or containers on the character's hotbar
```

`Mounted`/`Dismounted` are not raised when the mod rebuilds a mounted character's visual after loading a save.
The API only grows: since 2026-12 the names are English, and the earlier Spanish names (`Montar`, `Desmontar`,
`PlazaDe`, `Monturas`, `CuerposDe`, `Suscribir`, `TodasMaximo`, `DarCuernos`, `NivelMaximo`, `PonerEnBarra`) keep working
as deprecated aliases.

Without Script Extender, apply the request status from any spell, item, passive or status:

```
data "SpellProperties" "ApplyStatus(SELF,MNT_PEDIR_ROTHE,100,1)"       // mount a Deep Rothe
data "SpellProperties" "ApplyStatus(SELF,MNT_PEDIR_DESMONTAR,100,1)"   // dismount
data "RequirementConditions" "HasStatus('MNT_MONTADO')"                 // is the character mounted?
```

## Licence

The code in this repository is licensed under the [GNU General Public License v3.0](LICENSE).

Baldur's Gate 3 and its models, animations and sounds belong to Larian Studios and are not covered by this licence.

## Credits

- **Author**: Capitto91.
- **Saddle and reins leather** (in the release, not in this repository): "[Horse](https://sketchfab.com/3d-models/horse-a6f860e43e364619bccb174a1ac7d0c9)"
  by Henry S (henry_7), licensed under [CC BY 4.0](https://creativecommons.org/licenses/by/4.0/), with modifications.
- **Dragon flight animations** (in the release, not in this repository): from
  "[The Storm Dragon - Warlock Patron](https://www.nexusmods.com/baldursgate3/mods/17392)" by Ninjoma, used with the
  author's permission.
- **Norbyte**: [BG3 Script Extender](https://github.com/Norbyte/bg3se) and [LSLib](https://github.com/Norbyte/lslib).
- **Larian Studios**: Baldur's Gate 3.
