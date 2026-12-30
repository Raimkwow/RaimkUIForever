# RaimkUIForever

**Español** · [English](README.en.md)

Addon en Lua que mejora la interfaz de **World of Warcraft: Forever**. Es modular: cada parte se activa por separado y se puede volver a la interfaz original en cualquier momento.

![Portada de RaimkUIForever](docs/img/portada.jpg)

**[Descargar en CurseForge](https://www.curseforge.com/wow/addons/raimkuiforever)** · Más de 200 descargas (diciembre de 2026)

## Qué hace

- **Marcos de unidad y barras de lanzamiento** con estilo Retail, sobre los marcos propios de Blizzard.
- **Ventana de bolsas** con secciones automáticas, búsqueda por nivel de objeto y recuento de objetos entre personajes.
- **Menús desplegables** en las barras de acción que también funcionan en combate.
- **Iconos de control de masas** en los marcos de grupo y banda.
- **Perfiles** compartidos entre personajes: crear, copiar, cambiar, restablecer y borrar.
- **Panel de opciones propio**, con una página por módulo.

| Bolsas | Panel de opciones |
|---|---|
| ![Ventana de bolsas](docs/img/bolsas.jpg) | ![Panel de opciones](docs/img/panel.jpg) |

## Tecnologías

| Tecnología | Para qué la uso |
|---|---|
| **Lua** y la API de World of Warcraft | Todo el addon, unas 11.300 líneas |
| **LuaJIT** | Ejecutar las pruebas automáticas fuera del juego ([tests](tests)) |
| **PowerShell** | Lanzar todas las pruebas de una vez |
| **Python** y Pillow | Dibujar las texturas de las barras y los botones ([tools](tools)) |
| **Claude** (IA de Anthropic) | Asistente para programar, probar y documentar |
| **CurseForge** | Publicar las versiones |

## Aspectos técnicos

- **Dirigido por eventos:** el trabajo se hace cuando el juego avisa de un cambio.
- **Restricciones de combate:** el juego bloquea cambios en marcos protegidos durante el combate, así que esos cambios se aplazan hasta que termina.
- **Cambios reversibles:** se guarda el estado original de cada elemento para poder restaurarlo.
- **Datos guardados:** la configuración y los perfiles se conservan entre sesiones.

## Pruebas automáticas

Las pruebas cargan el addon en un cliente de World of Warcraft simulado, sin abrir el juego. Son más de 900 comprobaciones, e incluyen una prueba de estrés que cambia opciones y perfiles al azar y simula combates. En [tests](tests) está cómo ejecutarlas.

## Cómo uso la IA

He desarrollado este addon con **Claude**, la IA de Anthropic, como asistente de programación:

- **Yo decido** qué hace cada función y qué aspecto tiene, y pruebo las versiones dentro del juego.
- **Claude me ayuda** a escribir y revisar el código, las pruebas y la documentación.
- **Compruebo el resultado** con las pruebas automáticas y con el diagnóstico `/ruif status` dentro del juego, porque el código hecho con IA también falla.

## Estructura

```
Core.lua, Compat.lua     Arranque, valores por defecto y compatibilidad
Profiles.lua             Perfiles
Layout.lua               Aplicar y restaurar cambios
Options.lua              Panel de opciones
RaimkAuraKit.lua         Motor de iconos de auras
Modules/                 Un archivo por función
Modules/UnitFrames/      Marcos de unidad, divididos en siete partes
media/                   Texturas
tests/                   Pruebas automáticas
tools/                   Scripts de Python para las texturas
```

## Instalación

Copia el repositorio en `World of Warcraft/_forever_/Interface/AddOns/RaimkUIForever`, reinicia el juego y abre las opciones con `/ruif`.

## Más información

[Guía del addon (en inglés)](docs/GUIDE.md) · [Historial de cambios](CHANGELOG.md)

## Licencia y créditos

© 2026 RaimkEU. Todos los derechos reservados. El código se publica solo para consulta: no se permite copiarlo, redistribuirlo ni publicar versiones modificadas sin permiso escrito. Términos completos en [LICENSE.txt](LICENSE.txt).

Parte del código de los marcos de unidad está adaptado de [Deno Retail Frames](https://github.com/DenoHearth/DenoRetailFrames), de Deniz, con licencia MIT ([aviso completo](licenses/THIRD-PARTY-NOTICES.txt)). World of Warcraft y su material gráfico pertenecen a Blizzard Entertainment.
