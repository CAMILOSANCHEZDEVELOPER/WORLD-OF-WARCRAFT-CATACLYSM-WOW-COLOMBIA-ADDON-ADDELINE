# ¿Funcionan estos addons en WoW Forever?

**Tres sí tienen versión propia**, en la carpeta `AddOns-Forever/`: **Núcleo**, **Hora en el chat** y **Copiar del chat**.

Los demás todavía no. Están hechos para el cliente **4.3.4 (Interface 40300)** de WoW Colombia. *World of Warcraft: Forever* es otro cliente (**1.60.1**, Interface **16001**) con el motor moderno. Copiarlos allí, o marcar "Cargar accesorios desactualizados", **no basta**: hay que adaptar el código.

> Estado: los tres módulos adaptados se probaron con el chat simulado fuera del juego, usando como referencia el código de interfaz de Forever 1.60.1; falta confirmarlos jugando. La tabla es una estimación hecha leyendo el código y documentación pública (diciembre de 2026). No es documentación oficial de Blizzard: compruébalo en el juego.

## Diferencias con la versión de 4.3.4

- Los mensajes que el juego protege (en combate o instancias) salen sin hora y no se pueden copiar: los addons no pueden leerlos.
- Copiar muestra los mensajes que el juego conserva en esa ventana (unos 128).
- Si activas la hora propia del juego, Hora no la repite.

## Qué se podría adaptar

| Módulo | Dificultad | Por qué |
|---|---|---|
| Núcleo, Hora, Copiar | ✅ Hecho | En `AddOns-Forever/`. |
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

5. Para cambiar mensajes del chat usa `Addeline.AddChatTransform` (en el núcleo). No reemplaces `AddMessage`: contamina el código del juego. Comprueba con `Addeline.CanRead` antes de leer cualquier valor que pueda ser secreto.
6. Prueba cada módulo en el juego antes de seguir. No digas que un módulo funciona sin haberlo probado.

## Fuentes

- [Código de interfaz de Forever (rama `forever`)](https://github.com/Gethe/wow-ui-source/tree/forever)
- [Referencia de API de WoW Forever (proyecto de la comunidad)](https://github.com/Atraeau/WoW-Addons)
- [Restricciones de addons en Forever (sitio de fans)](https://wowforevertierlist.com/addons/restrictions)
- [Valores secretos (Warcraft Wiki)](https://warcraft.wiki.gg/wiki/Secret_Values)
