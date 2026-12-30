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

## UI

- Tema blackout azulado (`Background #04070B`, cards `#080D13`..`#101821`).
- Acento `#347BAD` (RGB 52,123,173): extraido do banner `banner.jpg` (hue dominante ~205, azul aco).
- `Roundness 1.0`, `Font Montserrat`, sem glow/efeitos, animacao fluida (springs damping 1.0).
- Sem Dynamic Island.
- Banner como plano de fundo da janela (atras de rail/conteudo translucidos), sem girar.

## Banner

`banner.jpg` na raiz deste repo e o banner padrao (fallback publico). Ordem de busca:

1. `/sdcard/Download/banner.jpg` (ou `.jpeg/.png/.webp`) - local, no celular
2. qualquer imagem `*banner*` em `/sdcard/Download`, `/workspace/Downloads`, `/sdcard/Pictures`
3. maior imagem em `/sdcard/Download`
4. cache `OMNIX_STUDY6/ui/banner.jpg` (farm) ou `OMNIX_STUDY6/ui_test/banner.jpg` (teste)
5. `banner.jpg` deste repo

## Arquivos

- `OMNIX_STUDY6.lua` - farm v7.9.0 (core + Nyx UI, banner como plano de fundo, abas Farm/Morph/Heal/Quest/Raid/Logs/Ajustes, AUTO OFF funcional)
- `OMNIX_UI_TEST.lua` - teste visual da UI v1.6 (sem remotes)
- `banner.jpg` - banner (1309x736)
