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
| `MountsOfFaerunCheats/` | Mounts of Faerûn - Cheats (`MNTT_MonturasTrucos`), optional: one button that gives every mount at max level |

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
MNT.Montar(character, "Rothe")        -- request mounting (async; false if the mount is unknown or already ridden)
MNT.Desmontar(character)              -- dismount; true if the character was mounted
MNT.PlazaDe(character)                -- nil, or { montura = "Rothe", genet = "ELF_F", n = 1, estado = "MNT_ROTHE_ELF_F_1" }
MNT.Monturas()                        -- { { clave = "Rothe", nombre = "Rothe", pedir = "MNT_PEDIR_ROTHE" }, ... }
MNT.CuerposDe("Rothe")                -- body variants available for that mount
MNT.Suscribir("Montado", function(character, montura, genet) end)
MNT.Suscribir("Desmontado", function(character, montura, genet) end)
MNT.TodasMaximo(character)            -- every mount's horn, at max level and fully equipped (used by the Cheats mod)
MNT.PonerEnBarra(character, { "MY_CONTAINER" })  -- put spells or containers on the character's hotbar
```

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
