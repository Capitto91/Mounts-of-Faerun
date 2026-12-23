-- Mounts of Faerûn, server and client: the network channels between the server and the clients (Ext.Net.CreateChannel,
-- Script Extender v32 or later). Both sides create the same channels before any other file uses them; the data travels
-- as a table. The names are not written into saved games.
MNTNet = {
    -- server -> clients: { character, template, mount, seats = { [body] = seat number }, bodyShape, hiddenPieces }
    -- (Server/Mount/Mounting.lua -> Client/Appearance/Appearance.lua)
    Appearance = Ext.Net.CreateChannel(ModuleUUID, "Appearance"),
    -- client -> server: { character, body, seat, taken, text }, the answer to Appearance
    AppearanceReply = Ext.Net.CreateChannel(ModuleUUID, "AppearanceReply"),
    -- both ways: climbing on and off with an animation (Server/Mount/MountDismount.lua <-> Client/MountDismountClient.lua)
    MountDismount = Ext.Net.CreateChannel(ModuleUUID, "MountDismount"),
    -- client -> server: { option, mount, piece }, the option clicked in the menu over a raised mount
    -- (Client/Menu/MenuOptions.lua -> Server/Raising/RaisingMenu.lua)
    MenuOption = Ext.Net.CreateChannel(ModuleUUID, "MenuOption"),
    -- server -> clients: { [guid] = { title, equipment = { piece = true } } } of the raised mounts
    -- (Server/Raising/Raising.lua -> Client/Menu/MountMenu.lua)
    RaisingState = Ext.Net.CreateChannel(ModuleUUID, "RaisingState"),
}
