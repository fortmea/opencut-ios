# OpenCut

Editor de vídeo para iPhone e iPad, inspirado no CapCut, que funciona **100% no aparelho** — sem conta,
sem servidor, sem nada saindo do seu telefone.

## O que faz

- Projetos com salvamento automático; importar da galeria e de Arquivos
- Linha do tempo multipista: dividir, aparar, duplicar, reordenar, desfazer/refazer, zoom
- Velocidade 0,1x–10x mantendo o tom; congelar quadro; inverter
- Áudio: música/sons, volume, fades, extrair áudio, narração pelo microfone
- Texto com 18 fontes, contorno, fundo, neon, sombra e estilos; stickers de emoji
- Legendas automáticas com reconhecimento de fala **no aparelho**
- Sobreposições (picture-in-picture) com 12 modos de mistura e opacidade
- 19 filtros, 12 ajustes, 20 efeitos (tremor, glitch, VHS, zoom blur…), 20 transições
- Arrastar/pinçar/girar na prévia, keyframes, animações de entrada e saída
- Recortar, girar, espelhar, chroma key, remover fundo (pessoas)
- Formatos 9:16, 16:9, 1:1, 4:5…; fundo desfocado ou cor
- Exportar MP4 480p–4K, 24–60 fps, H.264/HEVC; salvar na galeria ou compartilhar

## Instalar

Baixe o `OpenCut.ipa` da última [release](https://github.com/fortmea/opencut-ios/releases) (ou do artefato
`ipa` do CI) e instale por sideload (Selo, SideStore, AltStore, LiveContainer…). Requer iOS/iPadOS 26.

## Desenvolver

O projeto segue o [Spec Kit](https://github.com/github/spec-kit): veja `specs/roadmap.md`,
`.specify/memory/constitution.md` e `AGENTS.md`.

```
cd app && brew install xcodegen && xcodegen
open OpenCut.xcodeproj
```

Licença MIT.
