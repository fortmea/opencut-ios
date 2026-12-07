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
- Exportar MP4 480p–4K, 24–60 fps, H.264/HEVC (ou só o áudio em .m4a); salvar na galeria ou compartilhar
- Camadas: arraste um bloco para cima ou para baixo, ou use os botões; marcadores na régua
- Copiar/colar itens, também entre projetos; seleção múltipla; atalhos de teclado e arrastar-e-soltar no iPad
- Miniaturas de filtros, efeitos e transições; cópia leve (proxy) de vídeos 4K na prévia
- Ajuda e tour dentro do app
- IA no aparelho (frameworks da Apple): recortar objetos e pessoas, desfocar rostos, reenquadrar para outro formato,
  legendas com palavras destacadas e tradução, cortar silêncios, cor automática, melhores momentos, sons e um
  assistente de edição (Apple Intelligence)
- Pacotes de modelo opcionais (`.opencutmodel.zip`, importados em Ajustes → Modelos de IA; o app nunca baixa nada):
  **RIFE** para câmera lenta suave e **Demucs** para separar voz e música

**Site e guia do usuário:** https://fortmea.github.io/opencut-ios/ (também em inglês).

## Instalar

Baixe o `OpenCut.ipa` da última [release](https://github.com/fortmea/opencut-ios/releases) (ou do artefato
`ipa` do CI) e instale por sideload (Selo, SideStore, AltStore, LiveContainer…). Requer iOS/iPadOS 26.
Os pacotes de modelo opcionais (`RIFE.opencutmodel.zip`, `Demucs.opencutmodel.zip`) ficam na mesma release; o
levantamento dos próximos está em `specs/pipeline/2026-12-09/01-survey.md`.

## Documentação e testes

- `docs/` é o site (GitHub Pages, Jekyll) e o guia do usuário. As imagens e vídeos de `docs/assets` são gerados pelos
  testes de UI: `scripts/docs-media.sh` (precisa de Xcode, xcodegen e ffmpeg).
- `specs/testing/ui-test-matrix.md` lista o que a suíte de UI cobre e o roadmap de testes.

## Desenvolver

O projeto segue o [Spec Kit](https://github.com/github/spec-kit): veja `specs/roadmap.md`,
`.specify/memory/constitution.md` e `AGENTS.md`.

```
cd app && brew install xcodegen && xcodegen
open OpenCut.xcodeproj
```

Licença MIT.
