-- Mounts of Faerûn, server. The order matters: each file uses the ones above it while it loads.
-- Shared/: server and client. Server/ and Client/: what runs on each side. Data/: written by the tools, not by hand.
Ext.Require("Shared/Common.lua")                  -- functions that several files use (MNTCommon)
Ext.Require("Shared/Net.lua")                     -- network channels between the server and the clients (MNTNet)
Ext.Require("Data/MountData.lua")                 -- mounts, bodies and seats (herramientas/generar_mod.py)
Ext.Require("Data/TextData.lua")                  -- texts for the player (herramientas/textos_lua.py)
Ext.Require("Shared/Text.lua")                    -- those texts in the language of the game
Ext.Require("Shared/Registry.lua")                -- registry of mounts and bodies of other mods
Ext.Require("Server/SavedData.lua")               -- two small tables kept in the saved game (MNTSavedData)
Ext.Require("Server/Hotbar.lua")

-- Mounting and dismounting
Ext.Require("Server/Mount/Seats.lua")
Ext.Require("Server/Mount/Mounting.lua")
Ext.Require("Server/Mount/Disguise.lua")          -- disguises (Disguise Self…) and mounting
Ext.Require("Server/Mount/Conversations.lua")
Ext.Require("Server/Mount/MountLoading.lua")
Ext.Require("Server/Mount/ActivityLog.lua")
Ext.Require("Server/Mount/Api.lua")               -- API for other mods (README.md)

-- Mounts that are raised
Ext.Require("Data/RaisingData.lua")               -- raising, story and flight (herramientas/cria.py)
Ext.Require("Data/BodyAnimationData.lua")         -- own animations of the small bodies
Ext.Require("Shared/BodyAnimations.lua")
Ext.Require("Server/Raising/Raising.lua")         -- what is saved, levels, state for the menu
Ext.Require("Server/Raising/Inventory.lua")
Ext.Require("Server/Raising/Abilities.lua")
Ext.Require("Server/Raising/Animations.lua")
Ext.Require("Server/Raising/Experience.lua")
Ext.Require("Server/Raising/Equipment.lua")
Ext.Require("Server/Raising/Saddlebags.lua")
Ext.Require("Server/Raising/Calling.lua")
Ext.Require("Server/Raising/Camp.lua")
Ext.Require("Server/Raising/Travel.lua")
Ext.Require("Server/Raising/Horns.lua")
Ext.Require("Server/Raising/Eggs.lua")
Ext.Require("Server/Raising/Rests.lua")
Ext.Require("Server/Raising/RaisingMenu.lua")
Ext.Require("Server/Raising/Riding.lua")
Ext.Require("Server/Raising/Buttons.lua")
Ext.Require("Server/Raising/Loading.lua")         -- a game is loaded
Ext.Require("Server/Raising/Maxed.lua")           -- API of the Cheats mod

-- The rest
Ext.Require("Server/Story.lua")                   -- where each mount is obtained
Ext.Require("Server/Flight.lua")
Ext.Require("Data/MountDismountData.lua")         -- climb-on and climb-off animations (herramientas/muntar_desmuntar.py)
Ext.Require("Server/Mount/MountDismount.lua")
