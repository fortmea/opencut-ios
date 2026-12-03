# Tasks: Motor de render único

**Input**: [plan.md](plan.md), [spec.md](spec.md)

## Phase 1: Setup

- [X] T001 `app/project.yml` (XcodeGen): app `OpenCut` iOS 26, Swift 6, iPhone + iPad; alvo de testes
- [X] T002 `app/OpenCut/Info.plist` com descrições de microfone, fala e galeria (só adição) e Arquivos
- [X] T003 `.github/workflows/ci.yml` e `release.yml` em `macos-26` com IPA não assinado

## Phase 2: Fundamentos

- [X] T004 [P] `Model/Project.swift`, `Model/Timeline.swift`, `Model/Motion.swift`, `Model/EditOperations.swift`
- [X] T005 [P] Testes de modelo (`OpenCutTests/ModelTests.swift`)

## Phase 3: Motor (US1)

- [X] T006 `Engine/RenderPlan.swift` (plano `Sendable` e instrução)
- [X] T007 `Engine/CompositionBuilder.swift` (faixas A/B, raias, vídeo preto, mix de áudio com fades)
- [X] T008 `Engine/Compositor.swift` + `Engine/FrameRenderer.swift` (fundo, transformações, opacidade, mistura)
- [X] T009 [P] `Engine/FilterLibrary.swift`, `Engine/Transitions.swift`, `Engine/Keying.swift`, `Engine/TextRasterizer.swift`
- [X] T010 `Engine/PreviewPlayer.swift` (debounce, troca rápida, busca com perseguição)
- [X] T011 `Engine/Exporter.swift` (sessão de export, progresso, salvar na galeria)
- [X] T012 Testes de integração (`OpenCutTests/EngineTests.swift`): duração, cor no centro antes/durante/depois
  da transição, todas as transições e efeitos renderizam, export 480p com tamanho e duração certos

## Phase 4: Polimento

- [X] T013 Zero avisos com `SWIFT_TREAT_WARNINGS_AS_ERRORS = YES`
- [ ] T014 Medir a prévia num aparelho (lote 1) e ajustar `previewShortSide` se cair abaixo de 30 fps
