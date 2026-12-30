# omnix-loaders

Loaders publicos do Omini-X (o repo de estudos `Havert157/FELIP-O-DO-GROSSO` e privado).
Aqui ficam so os scripts que o Delta precisa baixar por `raw.githubusercontent.com`.

## Loadstrings (Delta Android)

Auto-farm completo (hub -> raid -> 3 rounds -> Return -> re-entra):

```lua
loadstring(game:HttpGet("https://raw.githubusercontent.com/Havert157/omnix-loaders/main/OMNIX_STUDY6.lua"))()
```

Teste visual da UI (sem farm, dados falsos):

```lua
loadstring(game:HttpGet("https://raw.githubusercontent.com/Havert157/omnix-loaders/main/OMNIX_UI_TEST.lua"))()
```

## Banner

O `OMNIX_UI_TEST.lua` procura a imagem nesta ordem:

1. `/sdcard/Download/banner.jpg` (ou `.jpeg/.png/.webp`) - local, no celular
2. qualquer `*banner*` imagem em `/sdcard/Download`, `/workspace/Downloads`, `/sdcard/Pictures`
3. maior imagem em `/sdcard/Download`
4. cache `OMNIX_STUDY6/ui_test/banner.jpg`
5. `banner.jpg` na raiz deste repo (fallback publico)

Para trocar o banner de todo mundo: suba `banner.jpg` na raiz deste repo.
A cor de acento padrao e `#2EA8FF` (RGB 46,168,255).

## Arquivos

- `OMNIX_STUDY6.lua` - farm v7.7.2 (core + Nyx UI via adapter)
- `OMNIX_UI_TEST.lua` - teste visual da UI v1.4 (sem remotes)
