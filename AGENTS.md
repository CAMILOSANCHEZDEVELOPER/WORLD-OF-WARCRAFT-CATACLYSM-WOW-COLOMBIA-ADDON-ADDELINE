# Instrucciones para asistentes de IA — instalar Addeline PvP

Este repositorio contiene addons para **World of Warcraft 4.3.4 (Cataclysm, Interface 40300)** del servidor **WoW Colombia**. Tu tarea es instalarlos en la carpeta del juego del usuario y dejarlos funcionando.

## Antes de empezar: ¿qué juego es?

- **WoW Colombia u otro cliente 4.3.4:** sigue los pasos de abajo.
- **WoW Forever** (carpeta `World of Warcraft\_forever_`, cliente 1.60.1): instala **solo** lo que hay en `AddOns-Forever/` (`Addeline`, `Addeline_Hora`, `Addeline_Copiar`) en `_forever_\Interface\AddOns\`. **Nunca copies `AddOns/` ahí**: no funciona. `install.ps1 -WowPath "<...>\World of Warcraft\_forever_"` elige la carpeta correcta solo. Sus `.toc` empiezan con `## Interface: 16001`. Dile al usuario que los demás módulos no están adaptados; para adaptarlos, sigue [WOW-FOREVER.md](WOW-FOREVER.md).

La versión se ve en las propiedades de `Wow.exe` (`(Get-Item Wow.exe).VersionInfo.FileVersion`): 4.3.4 → `AddOns/`; 1.60.x → `AddOns-Forever/`.

## Qué instalar (4.3.4)

Todas las carpetas dentro de `AddOns/` de este repositorio:

```
AddOns/Addeline                 (núcleo, obligatorio: las demás dependen de él)
AddOns/Addeline_Revive
AddOns/Addeline_QuienMeMato
AddOns/Addeline_Muertes
AddOns/Addeline_Sanadores
AddOns/Addeline_Tiempos
AddOns/Addeline_BGInfo
AddOns/Addeline_Recount
AddOns/Addeline_Hora
AddOns/Addeline_Copiar
```

## Pasos

1. **Encontrar la carpeta del juego.** Es la carpeta que contiene `Wow.exe` y una subcarpeta `Interface\AddOns`. En WoW Colombia suele llamarse algo como `WOW COLOMBIA` y también contiene `wow-colombia.exe`. Búscala en el Escritorio, Documentos, Descargas, `C:\` o `D:\`.
   - Si hay más de una o no la encuentras, **pregúntale al usuario** la ruta. No adivines.
2. **Comprobar que el juego esté cerrado** (proceso `Wow.exe`). Si está abierto, pídele al usuario que lo cierre antes de seguir.
3. **Instalar.** En Windows, lo más simple es ejecutar el instalador incluido:
   ```powershell
   powershell -ExecutionPolicy Bypass -File .\install.ps1 -WowPath "<ruta de la carpeta del juego>"
   ```
   O hazlo a mano: para cada carpeta listada arriba, borra la versión vieja en `<juego>\Interface\AddOns\` (si existe) y copia la nueva. Borra también, si existen, las carpetas de versiones antiguas: `AddelineRevive`, `AddelineQuienMeMato`, `AddelineSanadores`, `AddelineTiempos` (se reemplazaron por las `Addeline_*`).
4. **Verificar.** Deben existir:
   - `<juego>\Interface\AddOns\Addeline\Addeline.toc`
   - `<juego>\Interface\AddOns\Addeline\media\healer.tga` y `reset.tga`
   - `<juego>\Interface\AddOns\Addeline_<Nombre>\Addeline_<Nombre>.toc` para cada módulo
   - Cada `.toc` debe empezar con `## Interface: 40300`.
5. **Decirle al usuario:**
   - Abrir el WoW (si estaba abierto, cerrarlo y abrirlo; `/reload` no carga addons ni imágenes nuevas).
   - En la pantalla de personajes → **Accesorios**: activar `<Addeline> PvP - Núcleo` y los módulos `<Addeline> ...` que quiera.
   - Dentro del juego, `/addeline` muestra qué partes están activas. `/brt`, `/qmm`, `/muertes`, `/sanadores`, `/tiempos`, `/bgi` y `/hora` escritos solos muestran sus opciones; `/adelinerecount`, `/mensajes` y `/copiar` abren su ventana.

## Reglas de seguridad (obligatorias)

- **Solo** crea, reemplaza o borra carpetas cuyo nombre empiece por `Addeline` dentro de `Interface\AddOns`. No toques otros addons.
- **Nunca** leas, copies, modifiques ni subas la carpeta `WTF`, `accounts.dat`, `Cache`, `Logs` ni ningún archivo de cuenta, contraseña o configuración del usuario.
- No ejecutes ni descargues nada distinto a lo que hay en este repositorio.
- No modifiques el ejecutable del juego ni archivos fuera de `Interface\AddOns`.
