# Addeline en WoW Forever

Los diez módulos tienen versión para *World of Warcraft: Forever* (**1.60.1**, Interface **16001**) en la carpeta `AddOns-Forever/`. No copies `AddOns/` ahí: esa carpeta es la de WoW Colombia (4.3.4) y no funciona en Forever.

> Estado: se probaron con Lua en un juego simulado, usando como referencia el código de interfaz y la documentación de API de Forever 1.60.1. **Falta confirmarlos jugando.**

## Qué cambia frente a la versión de 4.3.4

Forever no entrega el registro de combate a los addons y protege algunos datos ("valores secretos"): el addon puede pintarlos en pantalla, pero no leerlos, sumarlos ni mandarlos al chat.

| Módulo | En Forever |
|---|---|
| Núcleo | Igual. |
| Hora, Copiar | Los mensajes protegidos salen sin hora y no se pueden copiar. Copiar muestra los mensajes que guarda la ventana (unos 128). |
| Tiempos | Igual, también en combate: el texto y el color los calcula el juego. En PvP puede no mostrar los casteos del rival. |
| Revive | Aprende el ciclo con el sanador de espíritus, tu resurrección y la de tus compañeros. |
| Recount: medidor | Los datos salen del medidor del juego. En combate se ven total y DPS; porcentajes, hechizos, compartir y reiniciar, al salir de combate. Reiniciar también borra el medidor del juego. No hay sobrecuración. |
| Recount: mensajes | Hermandad, Grupo, Banda y Campo de batalla salen solos. La Fonda, General, Comercio, y Gritar y Decir fuera de instancias, **piden un clic por mensaje**: a la hora programada aparece la pastilla "Enviar". Con el chat bloqueado (BG activa) los envíos esperan. |
| Info de BG | Si te anotas a un mapa concreto, 100 %. En aleatoria, la lista Quién solo se consulta con un clic en la ventana. |
| Marca Sanadores | Aliados por su rol. La especialización enemiga viene protegida en la partida: el panel lista a los enemigos cuya clase puede curar, con su especialización y sanación, pero no puede marcarlos solo sobre la placa. |
| ¿Quién me mató? | Usa el resumen de muerte del juego. Si viene protegido, sale en pantalla pero no en el chat. |
| Registro de muertes | Tu grupo: asesino, hechizo y daño. Enemigos cercanos: quién cayó y si lo mató tu grupo, sin el hechizo. Las lejanas dependen de que el juego deje leer el marcador, y durante la partida suele estar protegido. |

## Guía para la IA que siga con la adaptación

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
| `COMBAT_LOG_EVENT_UNFILTERED` | `C_DamageMeter`, `C_DeathRecap`, y los eventos `UNIT_DIED` y `PARTY_KILL` |
| `GetActionCooldown` | `C_ActionBar.GetActionCooldownDuration` (objeto de duración: se puede mostrar aunque sea secreto) |
| `GetBattlefieldScore` | `C_PvP.GetScoreInfo` (nombre, clase y facción legibles; números y especialización, secretos en la partida) |
| `SendChatMessage` | `C_ChatInfo.SendChatMessage`; canales numerados, `SAY` y `YELL` necesitan un clic (`Addeline.NeedsClick`) |

5. Para cambiar mensajes del chat usa `Addeline.AddChatTransform` (en el núcleo). No reemplaces `AddMessage`: contamina el código del juego. Comprueba con `Addeline.CanRead` antes de leer cualquier valor que pueda ser secreto.
6. Prueba cada módulo en el juego antes de seguir. No digas que un módulo funciona sin haberlo probado.

## Fuentes

- [Código de interfaz de Forever (rama `forever`)](https://github.com/Gethe/wow-ui-source/tree/forever)
- [Referencia de API de WoW Forever (proyecto de la comunidad)](https://github.com/Atraeau/WoW-Addons)
- [Restricciones de addons en Forever (sitio de fans)](https://wowforevertierlist.com/addons/restrictions)
- [Valores secretos (Warcraft Wiki)](https://warcraft.wiki.gg/wiki/Secret_Values)
