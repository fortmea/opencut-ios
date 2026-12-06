# OpenCut — Roadmap e progresso

Cada linha é uma feature do Spec Kit em `specs/NNN-nome/`; este arquivo é atualizado sempre que uma
feature muda de estágio. Objetivo e restrições: `AGENTS.md` e `.specify/memory/constitution.md`.

## Estágios

`—` não iniciada · `spec` especificada · `plan` planejada · `tasks` tarefas prontas · `built` implementada,
testes no host passam · `device` confirmada num aparelho pelo dono

## Features

| # | Feature | Depende de | Estágio | Lote no aparelho |
|---|---------|-----------|---------|------------------|
| 001 | [Biblioteca de projetos](001-project-library/spec.md): Criar, listar, abrir, renomear, duplicar e excluir projetos; salvar automaticamente. | — | built | [lote 1](004-render-engine/quickstart.md) |
| 002 | [Importar mídia](002-media-import/spec.md): Trazer vídeos, fotos e áudio da galeria e de Arquivos, sem rede. | 001 | built | [lote 1](004-render-engine/quickstart.md) |
| 003 | [Linha do tempo e edição básica](003-timeline-editing/spec.md): Linha do tempo multipista estilo CapCut: cursor fixo no centro, rolagem = tempo, zoom por pinça, seleção, dividir, aparar, duplicar, excluir, reordenar, desfazer/refazer. | 001, 002 | built | [lote 1](004-render-engine/quickstart.md) |
| 004 | [Motor de render único](004-render-engine/spec.md): Prévia e exportação usam a mesma `AVComposition` e o mesmo compositor Core Image. | 003 | built | [lote 1](004-render-engine/quickstart.md) |
| 005 | [Velocidade](005-speed/spec.md): Velocidade constante de 0,1x a 10x em clipes e áudios, mantendo o tom. | 004 | built | [lote 1](004-render-engine/quickstart.md) |
| 006 | [Áudio](006-audio/spec.md): Volume (0–200%), mudo, fade in/out, música e sons de Arquivos, extrair áudio de clipes, formas de onda. | 004 | built | [lote 1](004-render-engine/quickstart.md) |
| 007 | [Narração](007-voiceover/spec.md): Gravar voz pelo microfone a partir do cursor enquanto a linha do tempo toca. | 006 | built | [lote 1](004-render-engine/quickstart.md) |
| 008 | [Texto](008-text/spec.md): Textos com fonte, cor, contorno, fundo, brilho neon, sombra, alinhamento, espaçamento e estilos prontos. | 004 | built | [lote 1](004-render-engine/quickstart.md) |
| 009 | [Stickers](009-stickers/spec.md): Emojis como stickers, com animação pop por padrão. | 008 | built | [lote 1](004-render-engine/quickstart.md) |
| 010 | [Sobreposições (picture-in-picture)](010-overlays/spec.md): Vídeos e fotos sobre a faixa principal, com posição, escala, rotação, opacidade e modo de mistura. | 004 | built | [lote 1](004-render-engine/quickstart.md) |
| 011 | [Filtros e ajustes](011-filters-adjust/spec.md): 19 filtros com intensidade e 12 ajustes (brilho, contraste, saturação, exposição, temperatura, matiz, vibração, realces, sombras, nitidez, vinheta, esmaecer). | 004 | built | [lote 1](004-render-engine/quickstart.md) |
| 012 | [Efeitos](012-effects/spec.md): 20 efeitos combináveis, vários animados no tempo (tremor, pulsar, flash, glitch RGB, VHS, zoom blur…). | 011 | built | [lote 1](004-render-engine/quickstart.md) |
| 013 | [Transições](013-transitions/spec.md): 20 transições entre clipes da faixa principal com duração ajustável. | 004 | built | [lote 1](004-render-engine/quickstart.md) |
| 014 | [Formato e fundo](014-canvas/spec.md): Proporções (Original, 9:16, 16:9, 1:1, 4:5, 3:4, 4:3, 21:9) e fundo (desfoque do próprio vídeo ou cor). | 004 | built | [lote 1](004-render-engine/quickstart.md) |
| 015 | [Transformar e keyframes](015-transform-keyframes/spec.md): Arrastar, pinçar e girar itens na prévia com encaixe no centro e em ângulos retos; keyframes de posição, escala, rotação e opacidade. | 004 | built | [lote 1](004-render-engine/quickstart.md) |
| 016 | [Animações de entrada e saída](016-animations/spec.md): Esmaecer, aproximar, afastar, deslizar (4 direções), girar, pop, quicar e digitar (texto). | 015 | built | [lote 1](004-render-engine/quickstart.md) |
| 017 | [Recortar, girar e espelhar](017-crop-rotate/spec.md): Recorte livre ou por proporção, giro de 90° e espelhamento horizontal/vertical. | 004 | built | [lote 1](004-render-engine/quickstart.md) |
| 018 | [Chroma key](018-chroma-key/spec.md): Remover uma cor (verde, azul ou outra) com intensidade e suavidade. | 010 | built | [lote 1](004-render-engine/quickstart.md) |
| 019 | [Remover fundo](019-background-removal/spec.md): Recortar pessoas do fundo com a segmentação de pessoas do Vision, no aparelho. | 004 | built | [lote 1](004-render-engine/quickstart.md) |
| 020 | [Legendas automáticas](020-captions/spec.md): Reconhecer a fala da linha do tempo com `requiresOnDeviceRecognition` e criar legendas editáveis. | 006, 008 | built | [lote 1](004-render-engine/quickstart.md) |
| 021 | [Congelar quadro e inverter](021-freeze-reverse/spec.md): Congelar o quadro do cursor por 3 s e inverter um clipe (sem som). | 003 | built | [lote 1](004-render-engine/quickstart.md) |
| 022 | [Exportar](022-export/spec.md): MP4 em 480p–4K, 24–60 fps, H.264 ou HEVC; salvar na galeria, compartilhar e manter em Arquivos. | 004 | built | [lote 1](004-render-engine/quickstart.md) |
| 023 | [Integração contínua e releases](023-ci/spec.md): CI em `macos-26`: XcodeGen, testes no simulador, IPA não assinado; tags `v*` publicam release. | — | built | [lote 1](004-render-engine/quickstart.md) |
| 024 | [Curvas de velocidade](024-speed-curves/spec.md): Montagem, herói, bala, acelera e desacelera sobre um clipe de vídeo; a velocidade do clipe é a média, então a duração não muda. | — | built | [lote 1](004-render-engine/quickstart.md) |
| 025 | [Máscaras](025-masks/spec.md): Círculo, retângulo, linear e espelho, com posição, tamanho, suavização, rotação e inverter. | — | built | [lote 1](004-render-engine/quickstart.md) |
| 026 | [Efeitos de voz e redução de ruído](026-voice-effects/spec.md): Agudo, grave, robô, eco, salão, telefone e redução de ruído, renderizados offline com AVAudioEngine; o arquivo mantém a duração. | — | built | [lote 1](004-render-engine/quickstart.md) |
| 027 | [Marcar batidas e encaixar cortes](027-beat-markers/spec.md): Detecta batidas de uma música no aparelho, mostra marcas no áudio e move o fim de cada clipe da faixa principal para a batida mais próxima. | — | built | [lote 1](004-render-engine/quickstart.md) |
| 028 | [Texto para fala](028-text-to-speech/spec.md): Fala com as vozes do sistema, gerada no aparelho e inserida como narração no cursor. | — | built | [lote 1](004-render-engine/quickstart.md) |
| 029 | [Interface em inglês](029-english-ui/spec.md): String Catalog com português (desenvolvimento) e inglês; o sistema escolhe pelo idioma do aparelho. | — | built | [lote 1](004-render-engine/quickstart.md) |
| 030 | [Estabilização](030-stabilization/spec.md): Mede o movimento da câmera com o registro de imagens do Vision, suaviza o caminho e move/amplia cada quadro (10%) para compensar. | — | built | [lote 1](004-render-engine/quickstart.md) |
| 031 | [Seleção múltipla e edição em lote](031-multi-select/spec.md): Modo Selecionar: toques marcam vários itens; excluir, duplicar, velocidade, silenciar e copiar o visual do primeiro para os outros. | — | built | [lote 1](004-render-engine/quickstart.md) |
| 032 | [Exportar e importar projeto como pacote](032-project-package/spec.md): Pasta .opencutproj (project.json + Media) compartilhável; importar cria um projeto novo, sem sobrescrever. | — | built | [lote 1](004-render-engine/quickstart.md) |

## Cycle 2026-12-07 (on-device AI)

Specs in `specs/<NNN>-*/spec.md`, reports in `specs/pipeline/2026-12-07/`. All built, host tests pass in CI; untested on device.

| # | Feature | Stage |
|---|---------|-------|
| 042 | [Object cutout](042-object-cutout/spec.md): Remove fundo de qualquer objeto (Vision foreground instances), tocar para escolher | built |
| 043 | [Auto reframe](043-auto-reframe/spec.md): Reenquadrar para o formato do quadro seguindo rostos/saliência (keyframes) | built |
| 044 | [Face blur](044-face-blur/spec.md): Rostos detectados e seguidos, desfoque ou pixels por rosto | built |
| 045 | [SpeechAnalyzer captions](045-speech-analyzer/spec.md): Legendas com `SpeechTranscriber` (iOS 26), recai no reconhecedor antigo | built |
| 046 | [Caption translation](046-caption-translation/spec.md): Traduzir legendas no aparelho (Translation) ou exportar SRT traduzido | built |
| 047 | [Silence cut](047-silence-cut/spec.md): Cortar silêncios e palavras de preenchimento, com revisão | built |
| 048 | [Auto colour](048-auto-color/spec.md): Botão Auto no Ajustar | built |
| 049 | [Highlights](049-highlights/spec.md): Destaques de 15/30/60 s por cenas, estética, rostos e batidas | built |
| 050 | [Sound classification](050-sound-classification/spec.md): Marcadores de risadas/aplausos/música/fala; ducking sob fala detectada | built |
| 051 | [On-device assistant](051-on-device-assistant/spec.md): Foundation Models: título/hashtags, revisar legendas, melhores momentos, comandos em linguagem natural | built |

Deferred (owner decision + constitution amendment needed): voice/music separation, frame interpolation, super resolution,
style transfer (bundled third-party model weights).

## Cycle 2026-12-08 (model packs)

Constitution 1.1.0: third-party model weights only as optional packs imported by the user. Reports in `specs/pipeline/2026-12-08/`.

| # | Feature | Stage |
|---|---------|-------|
| 052 | [Model packs](052-model-packs/spec.md): Importar, validar, compilar e remover pacotes `.opencutmodel` (Ajustes → Modelos de IA) | built |
| 053 | [Smooth slow motion](053-smooth-slow-motion/spec.md): Câmera lenta suave 0,5x/0,25x/0,125x com quadros do RIFE (vídeo de alta taxa de quadros) | built |
| 054 | [Model pack builds](054-model-pack-builds/spec.md): Conversão do RIFE 4.6 para Core ML, workflow `model-packs.yml`, pacote de teste TinyBlend | built (pack in release v0.6.0); `.zip` import added 2026-12-06 |

## Cycle 2026-12-09 (model survey + Separar voz)

Survey of future packs: `specs/pipeline/2026-12-09/01-survey.md` (next: Real-ESRGAN, EdgeTAM, Depth Anything V2 Small, MI-GAN).

| # | Feature | Stage |
|---|---------|-------|
| 055 | [Separation packs](055-separation-packs/spec.md): tipo `sourceSeparation`, bloco `separation` no manifesto, STFT/iSTFT do Demucs em Swift (vDSP) | built |
| 056 | [Separar voz](056-voice-separation/spec.md): voz e música, só a voz ou só a música, em faixas de áudio novas | built (device check pending) |
| 057 | [Separation pack build](057-separation-pack-build/spec.md): HTDemucs ft (voz) para Core ML, pacote `Demucs.opencutmodel.zip`, fixtures | built (fp32, 177 MB) |

## Fora do escopo

- Qualquer coisa que dependa de servidor: modelos de IA na nuvem, biblioteca online de músicas/efeitos,
  templates baixados, contas, sincronização. (Constituição, princípio I.)

## 033–037 (2026-12-03)

- 033 Timeline markers (flag on the ruler, jump previous/next, undoable).
- 034 Audio-only export (.m4a).
- 035 Resume the last project from the library.
- 036 Copy / cut / paste items, also between projects (media files copied across).
- 037 Preview proxies for videos above 1920 px; iPad keyboard shortcuts and drag-and-drop of files;
  tiles of filters, effects and transitions show a picture of the result.
- 038 Help and tour inside the app (pt-BR/en); user guide and project site in `docs/` (GitHub Pages, pt-BR + en);
  pictures and videos generated by the UI tests (`scripts/docs-media.sh`).

## Cycle 2026-12-06

- 039 Compound clips: group contiguous main-track clips into one clip, look/animation/keyframes on the group,
  open it to edit, ungroup.

## Cycle 2026-12-05 (backlog)

Ripple delete (separate action), SRT export/import, per-keyframe easing, gap clip, export presets, save frame, GIF,
audio ducking, LUT import (.cube), text templates, karaoke captions, project templates, subject tracking (Vision),
proxy queue, project recovery and lenient decoding, caption/voice robustness, thumbnail LRU, picker and package
reports, flexible timeline height and pinned main track, layer drag feedback, edge auto-scroll, fade handles,
two-column panels, accessibility, toolbar groups, selection cycling, iPad/landscape layout.
Not done: device-only checks (`specs/pipeline/2026-12-05/03-dev-*.md`, "device-only").
Not done: compound clips; device-only checks (`specs/pipeline/2026-12-05/03-dev-*.md`, "device-only").

## Cycle 2026-12-06

- 039 Compound clips (squad G); 040 Interface polish (squad H).
- 041 Engine polish: ducking trigger (Narração / Todo o som), Seguir objeto by tap with progress, cancel and speed
  curves, LUT thumbnail, delete and pasted LUT across projects (`specs/041-engine-polish/spec.md`).
- 040 [Interface polish](040-interface-polish/spec.md): Rótulos curtos nas ferramentas (sem sobreposição em inglês), pinça não seleciona clipe, alça de início do áudio recortável, alça de fade no fim da cunha, paisagem no iPhone testada.; built, host + UI tests.
