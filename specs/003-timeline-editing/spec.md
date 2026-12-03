# Feature Specification: Linha do tempo e edição básica

**Feature Branch**: `003-timeline-editing`

**Created**: 2026-12-03

**Status**: Implemented (untested on device)

**Input**: Linha do tempo multipista estilo CapCut: cursor fixo no centro, rolagem = tempo, zoom por pinça, seleção, dividir, aparar, duplicar, excluir, reordenar, desfazer/refazer.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Cortar e montar (Priority: P1)

Dividir no cursor, aparar pelas bordas, apagar e reordenar clipes.

**Independent Test**: seguir os cenários abaixo num projeto novo.

**Acceptance Scenarios**:

1. **Given** um clipe selecionado, **When** toco Dividir com o cursor no meio, **Then** ficam dois clipes que somam a mesma duração.
2. **Given** um clipe selecionado, **When** arrasto a borda esquerda, **Then** o início do trecho usado muda e os clipes seguintes acompanham.
3. **Given** um clipe, **When** pressiono e arrasto para depois do vizinho, **Then** a ordem troca.

---

### User Story 2 - Desfazer (Priority: P1)

Toda ação é um passo; um gesto ou slider inteiro é um passo só.

**Independent Test**: seguir os cenários abaixo num projeto novo.

**Acceptance Scenarios**:

1. **Given** 3 mudanças, **When** toco desfazer 3 vezes, **Then** o projeto volta ao estado inicial; refazer avança de novo.

---

### User Story 3 - Navegar (Priority: P2)

Rolar para buscar o tempo, pinça para zoom, tocar para tocar/pausar.

**Independent Test**: seguir os cenários abaixo num projeto novo.

**Acceptance Scenarios**:

1. **Given** a reprodução em andamento, **When** rolo a linha do tempo, **Then** a reprodução pausa e o quadro segue o dedo.

---

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: Faixas: textos/stickers (raias), sobreposições (raias), principal, áudio (raias); raias atribuídas sem sobreposição.
- **FR-002**: Divisões menores que 0,1 s são recusadas.
- **FR-003**: Aparar respeita os limites da mídia; fotos podem durar qualquer tempo.
- **FR-004**: Histórico de até 100 passos.
- **FR-005**: Tudo roda no aparelho, sem rede (constituição, princípio I).

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: Busca quadro a quadro sem travar com 10 clipes 1080p.
- **SC-002**: Desfazer/refazer em menos de 100 ms.

## Assumptions

- iOS/iPadOS 26 ou mais novo; app instalado por sideload a partir do IPA não assinado.
