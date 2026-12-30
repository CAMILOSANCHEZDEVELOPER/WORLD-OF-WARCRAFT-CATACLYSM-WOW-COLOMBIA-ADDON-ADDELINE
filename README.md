# Addeline PvP — Addons para World of Warcraft: Cataclysm (WoW Colombia)

Paquete de addons PvP en **español** para el cliente **4.3.4 (Interface 40300)**, hecho para la comunidad de **WoW Colombia**.

> Creado por **Addeline** — Shaman Draenei, Alianza · WhatsApp **+57 320 941 5494**

> **WoW Forever (1.60.1):** los diez módulos tienen versión propia en `AddOns-Forever/`, con algunas diferencias porque ese juego limita lo que los addons pueden leer. Falta confirmarlos jugando. Detalles: [WOW-FOREVER.md](WOW-FOREVER.md).

---

## ¿Qué trae?

Cada característica es un addon aparte, así que en la lista de **Accesorios** (pantalla de personajes) aparece cada una por separado y la activas o desactivas como quieras, igual que DBM.

| Addon | Qué hace | Comando |
|---|---|---|
| **<Addeline> PvP - Núcleo** | Obligatorio. Íconos y panel de información. | `/addeline` |
| **<Addeline> Revive** | Cuenta regresiva para la próxima resurrección del cementerio en BG: quédate viendo la pelea desde tu cadáver y libera el espíritu cuando se ponga **verde**. Estando vivo muestra un recuadro pequeñito con la próxima ola (`/brt mini`). | `/brt` |
| **<Addeline> ¿Quién me mató?** | Al morir te dice quién te mató, con qué hechizo, cuánto daño y si fue crítico. | `/qmm` |
| **<Addeline> Registro de muertes** | Panel en pantalla con cada muerte de la BG (cerca o en todo el mapa): `[Clase] Asesino` → `[Clase] Víctima`, con el ícono del hechizo. También indica las muertes por caída, lava, etc. | `/muertes` |
| **<Addeline> Marca Sanadores** | Círculo verde sobre los sanadores enemigos y rombo azul sobre los aliados. El aviso del chat dice si el sanador enemigo estuvo desde el inicio, si entró después (minuto) o si acaba de entrar. En la BG, lista pequeña (movible, con X) de sanadores enemigos y aliados con su clase; los que salen de la BG pasan al final como "se fue". | `/sanadores` |
| **<Addeline> Tiempos** | Muestra los segundos que faltan encima de tus poderes en recarga, y en la barra de casteo (la tuya, la del objetivo y la del foco) los segundos que faltan para terminar el hechizo. | `/tiempos` |
| **<Addeline> Info de BG** | Al salir la BG: mapa al **100%** si alguien de tu grupo ya entró; si no, mapa probable que se actualiza en vivo (lista *Quién*: gente entrando, cupos de tu facción, historial) y temporizador completo para entrar. | `/bgi` |
| **<Addeline> Recount** | Medidor de daño y sanación en español, con colores e íconos de clase. Comparte el top 10 en el chat sin chocar con el antispam. Botón de flecha para **recuperar** cualquiera de los últimos 5 borrados. Botón de carta: **mensajes programados** (hasta 255 caracteres) a La Fonda, General, Comercio, Hermandad, Grupo, Banda, Gritar u otro canal, uno o varios a la vez, ya mismo o cada N minutos o segundos, con la cuenta regresiva en la barra del medidor. | `/adelinerecount`, `/mensajes` |
| **<Addeline> Hora en el chat** | Pone la hora a cada mensaje en todas las ventanas del chat (General, Registro de combate, susurros...), al lado del nombre. Formato 24h o 12h, con o sin segundos. | `/hora` |
| **<Addeline> Copiar del chat** | Los links que llegan al chat (Discord, páginas web) salen en azul: clic y Ctrl+C para copiarlos. Botón pequeño en cada ventana del chat para copiar cualquier mensaje. | `/copiar` |

Escribe un comando solo (por ejemplo `/muertes`) para ver sus opciones. `/adelinerecount`, `/mensajes` y `/copiar` abren su ventana; para ver sus opciones usa `/adelinerecount ayuda` y `/copiar ayuda`. Para pausar todos los mensajes programados: `/mensajes parar`.

Novedades de cada versión: [CHANGELOG.md](CHANGELOG.md).

---

## Instalación

### Opción 1 — Con una IA (Claude Code, Cursor, Copilot, etc.)

Pégale esto a tu IA:

> Clona `https://github.com/CAMILOSANCHEZDEVELOPER/WORLD-OF-WARCRAFT-CATACLYSM-WOW-COLOMBIA-ADDON-ADDELINE` y sigue las instrucciones de `AGENTS.md` para instalar los addons en mi carpeta de WoW Colombia (o de WoW Forever).

La IA encontrará tu carpeta del juego, copiará los addons y verificará que todo quede bien.

### Opción 2 — Con el instalador (Windows)

1. Cierra el WoW.
2. Descarga el repositorio (**Code → Download ZIP**) y descomprímelo.
3. Clic derecho en `install.ps1` → **Ejecutar con PowerShell**.
   O desde PowerShell, indicando tu carpeta del juego:
   ```powershell
   powershell -ExecutionPolicy Bypass -File .\install.ps1 -WowPath "C:\Ruta\a\WOW COLOMBIA"
   ```

### Opción 3 — Manual

1. Cierra el WoW.
2. Copia **todas** las carpetas que están dentro de `AddOns/` de este repositorio (`Addeline` y `Addeline_...`) a:
   ```
   <tu carpeta de WoW Colombia>\Interface\AddOns\
   ```
   Debe quedar, por ejemplo: `Interface\AddOns\Addeline\Addeline.toc`
3. Abre el WoW → pantalla de personajes → **Accesorios** → activa los `<Addeline>` que quieras.

> Los addons nuevos y las imágenes solo se cargan al abrir el juego: después de instalar o actualizar, **cierra y abre el WoW** (no basta con `/reload`).

---

## Preguntas frecuentes

- **No veo el ícono de sanador.** Activa las placas de nombre enemigas (tecla **V**).
- **El Registro de muertes no muestra todo.** El registro de combate del WoW solo ve unos 50 m a tu alrededor. Con `/muertes mapa` también se muestran las muertes lejanas usando el marcador de la BG (sin hechizo).
- **Info de BG no adivina el mapa.** Usa la lista *Quién* (`/who`); si el servidor no muestra la zona de quienes están en BG, solo podrá dar el temporizador.
- **Revive dice "??" en la primera muerte.** En la primera muerte de cada BG libera normal: al llegar al cementerio aprende el ciclo y desde ahí te avisa siempre.

- **El instalador encuentra varias carpetas de WoW.** Indica cuál con `-WowPath`. Él elige los addons según la versión: `AddOns` para 4.3.4 y `AddOns-Forever` para WoW Forever.
- **El instalador dice que no hay addons para esa versión.** Solo sirven en 4.3.4 y en WoW Forever (1.60).

## Desinstalar

Borra las carpetas `Addeline` y `Addeline_*` de `Interface\AddOns\`.

---

## Créditos y licencia

- Autor: **Camilo Andrés Serrano Sánchez — Addeline** (Shaman Draenei, Alianza). Contacto: WhatsApp **+57 320 941 5494**.
- Licencia: [MIT](LICENSE).
- Proyecto de la comunidad. No está afiliado a Blizzard Entertainment. *World of Warcraft* es marca registrada de Blizzard Entertainment.
