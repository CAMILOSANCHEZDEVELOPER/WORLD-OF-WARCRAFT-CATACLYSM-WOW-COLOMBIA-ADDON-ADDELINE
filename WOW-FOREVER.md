# ¿Funcionan estos addons en WoW Forever?

**Todavía no.** Están hechos para el cliente **4.3.4 (Interface 40300)** de WoW Colombia. *World of Warcraft: Forever* es otro cliente (**1.60.1**, Interface **16001**) con el motor moderno. Copiarlos allí, o marcar "Cargar accesorios desactualizados", **no basta**: hay que adaptar el código.

> Estado: ningún módulo se ha adaptado ni probado en Forever. La tabla es una estimación hecha leyendo el código y documentación pública (diciembre de 2026). No es documentación oficial de Blizzard: compruébalo en el juego.

## Qué se podría adaptar

| Módulo | Dificultad | Por qué |
|---|---|---|
| Núcleo | Baja | El panel de opciones usa `InterfaceOptions_AddCategory`, que ya no existe. |
| Hora en el chat | Baja | Cambia poco. Dentro de instancias el chat puede llegar como "valor secreto" y no se podrá modificar. |
| Copiar del chat | Baja / media | Igual que Hora, y además sus ventanas usan `SetBackdrop`. |
| Tiempos | Media | Las recargas y los casteos ajenos pueden venir como "valores secretos" en combate. |
| Recount: mensajes programados | Media | El envío automático a canales puede estar restringido; hay que probarlo. |
| Revive | Media / alta | `GetAreaSpiritHealerTime` existe, pero también usa el registro de combate. |
| Info de BG | Alta | Los `SendWho` / `GetWhoInfo` globales ya no existen. |
| Marca Sanadores | Alta | El marcador de la BG existe, pero también usa el registro de combate. |
| ¿Quién me mató? | Probablemente no viable | Depende del registro de combate, que los addons ya no pueden leer. |
| Registro de muertes | Probablemente no viable tal cual | Lo mismo. Como mucho, una versión solo con el marcador de la BG. |
| Recount: medidor | Probablemente no viable tal cual | Lo mismo: necesitaría otra fuente de datos. |

## Guía para la IA que haga la adaptación

1. **No cambies los archivos de `AddOns/`**: son la versión que funciona en 4.3.4. Trabaja en una carpeta aparte, `AddOns-Forever/`.
2. Confirma la versión en el juego: `/dump select(4, GetBuildInfo())`. Úsala en `## Interface:`.
3. La carpeta del juego es `World of Warcraft\_forever_\Interface\AddOns\`.
4. Cambios que se repiten en casi todos los módulos:

| En 4.3.4 | En el motor moderno |
|---|---|
| `frame:SetBackdrop(...)` | Crear el frame con la plantilla `"BackdropTemplate"` |
| `textura:SetTexture(r, g, b, a)` | `textura:SetColorTexture(r, g, b, a)` |
| `SetMinResize` / `SetMaxResize` | `SetResizeBounds` |
| `GetNumRaidMembers` / `GetNumPartyMembers` | `GetNumGroupMembers`, `IsInRaid`, `IsInGroup` |
| `PARTY_MEMBERS_CHANGED`, `RAID_ROSTER_UPDATE` | `GROUP_ROSTER_UPDATE` |
| `GetSpellInfo(id)` | `C_Spell.GetSpellInfo(id)` (devuelve una tabla) |
| `EasyMenu` | `MenuUtil.CreateContextMenu` |
| `InterfaceOptions_AddCategory` | API `Settings` |
| `SendWho`, `GetWhoInfo` | `C_FriendList` |
| Canal `"BATTLEGROUND"` | `"INSTANCE_CHAT"` |
| `COMBAT_LOG_EVENT_UNFILTERED` | Sin reemplazo directo para addons |

5. Empieza por Núcleo, Hora y Copiar; prueba cada uno en el juego antes de seguir. No digas que un módulo funciona sin haberlo probado.

## Fuentes

- [Referencia de API de WoW Forever (proyecto de la comunidad)](https://github.com/Atraeau/WoW-Addons)
- [Restricciones de addons en Forever (sitio de fans)](https://wowforevertierlist.com/addons/restrictions)
- [Valores secretos (Warcraft Wiki)](https://warcraft.wiki.gg/wiki/Secret_Values)
