-- Mounts of Faerûn, client. The order matters: each file uses the ones above it while it loads.
Ext.Require("Shared/Common.lua")                  -- functions that several files use (MNTCommon)
Ext.Require("Shared/Net.lua")                     -- network channels between the server and the clients (MNTNet)
Ext.Require("Data/MountData.lua")                 -- mounts, bodies and seats (herramientas/generar_mod.py)
Ext.Require("Data/TextData.lua")                  -- texts for the player (herramientas/textos_lua.py)
Ext.Require("Shared/Text.lua")                    -- those texts in the language of the game
Ext.Require("Shared/Registry.lua")                -- registry of mounts and bodies of other mods

-- The rider's look on the mount
Ext.Require("Client/Appearance/Materials.lua")
Ext.Require("Client/Appearance/Slots.lua")
Ext.Require("Client/Appearance/Appearance.lua")

-- Right-click menu on a raised mount
Ext.Require("Client/Menu/Noesis.lua")
Ext.Require("Client/Menu/MenuOptions.lua")
Ext.Require("Client/Menu/MenuTemplate.lua")
Ext.Require("Client/Menu/MountMenu.lua")

-- Animations
Ext.Require("Data/BodyAnimationData.lua")         -- own animations of the small bodies: their keys are linked here too
Ext.Require("Shared/BodyAnimations.lua")
Ext.Require("Data/RecoveryData.lua")              -- no "leaving wild shape" gesture when dismounting (herramientas/recuperar.py)
Ext.Require("Client/Recovery.lua")
Ext.Require("Client/MountDismountClient.lua")     -- climbing on and off: the new model in its place
Ext.Require("Client/PhotoModeFlight.lua")         -- flying in photo mode too
