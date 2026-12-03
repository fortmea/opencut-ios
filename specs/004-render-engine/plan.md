# Implementation Plan: Motor de render único

**Branch**: `004-render-engine` | **Date**: 2026-12-03 | **Spec**: [spec.md](spec.md)

## Summary

Uma única função transforma o valor `Project` numa `AVComposition` + `AVVideoComposition` (compositor
próprio) + `AVAudioMix`. A prévia (`AVPlayer`) e a exportação (`AVAssetExportSession`) consomem o mesmo
resultado, então o que se vê é o que se exporta.

## Technical Context

**Language/Version**: Swift 6 (modo de linguagem 6, concorrência estrita)
**Primary Dependencies**: AVFoundation, Core Image, Core Text, Vision, Speech — nada de terceiros
**Storage**: JSON por projeto + pasta `Media/`
**Testing**: Swift Testing no simulador (CI `macos-26`), incluindo render de quadros e export real
**Target Platform**: iOS/iPadOS 26
**Performance Goals**: prévia 30 fps em 720p com 2 clipes, filtros e texto num iPhone recente
**Constraints**: 100% local; sem dependências externas

## Constitution Check

- I. 100% local — ✅ só frameworks do sistema; nenhuma API de rede.
- II. Um caminho de render — ✅ `CompositionBuilder` + `Compositor` + `FrameRenderer` servem prévia e export.
- III. Projeto é valor — ✅ o builder lê um `Project` e devolve um resultado novo.
- IV. Testes — ✅ testes de integração renderizam quadros e exportam um MP4 no CI.
- V. Nada extra — ✅ sem terceiros; IPA sem extensões.

## Design

```
Project ──► CompositionBuilder (MainActor) ──► BuiltTimeline
              │  faixa "blank" escalada para a duração total
              │  principal A/B (vídeo e áudio) — transições sobrepõem
              │  sobreposições: 1 faixa de vídeo + 1 de áudio por raia
              │  áudios: 1 faixa por raia
              └► RenderPlan (Sendable) dentro de RenderInstruction (1 só, cobre tudo)
AVFoundation threads ──► Compositor.startRequest ──► FrameRenderer.render(plan, t)
              fundo (cor | desfoque do clipe) → clipe principal (ou transição A→B)
              → sobreposições (com mistura) → textos (Core Text, cache)
```

- **Unidades**: posição em frações do canvas, texto em fração da altura, parâmetros de filtro escalados
  por `altura/1080`. Assim 720p e 4K coincidem.
- **Troca rápida**: `TimelineStructure` resume faixas e cortes. Se não mudou, a prévia troca só
  `videoComposition` e `audioMix` do `AVPlayerItem` (filtros, texto, transformações ficam instantâneos).
- **Fotos e textos depois do fim**: o vídeo preto de 1 s (128×128) gerado uma vez em Caches é esticado sob
  toda a linha do tempo; o compositor sempre recebe pedidos de quadro.

## Project Structure

```
app/
├── project.yml                 # XcodeGen
├── OpenCut/
│   ├── App/                    # @main
│   ├── Model/                  # Project, Timeline, Motion, EditOperations (puros)
│   ├── Persistence/            # ProjectStore
│   ├── Editor/                 # EditorModel (undo, ações)
│   ├── Engine/                 # builder, compositor, renderer, filtros, transições, export, mídia
│   ├── UI/                     # SwiftUI
│   └── Resources/              # Assets
└── OpenCutTests/               # Swift Testing
```
