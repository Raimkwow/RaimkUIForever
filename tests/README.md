# Pruebas · Tests

**Español.** Estas pruebas cargan el addon en un cliente de World of Warcraft simulado (`mockwow.lua`), así que no hace falta abrir el juego. Necesitan [LuaJIT](https://luajit.org/).

**English.** These tests load the addon in a simulated World of Warcraft client (`mockwow.lua`), so the game is not needed. They require [LuaJIT](https://luajit.org/).

```
luajit tests/test_profiles.lua .     # una prueba · one test
.\tests\runall.ps1                   # todas, con PowerShell · all of them, with PowerShell
```

| Archivo · File | |
|---|---|
| `mockwow.lua` | Cliente simulado · Simulated client |
| `instrument.lua` | Vigila los valores que el juego oculta · Watches the values the game hides |
| `stress_ui.lua`, `test_stress.lua` | Prueba de estrés con acciones al azar · Stress test with random actions |
| `check_media.lua` | Comprueba las texturas · Checks the textures |
| `test_*.lua` | Una prueba por función · One test per feature |
