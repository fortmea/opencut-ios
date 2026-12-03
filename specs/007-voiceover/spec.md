# Feature Specification: Narração

**Feature Branch**: `007-voiceover`

**Created**: 2026-12-03

**Status**: Implemented (untested on device)

**Input**: Gravar voz pelo microfone a partir do cursor enquanto a linha do tempo toca.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Gravar (Priority: P1)

Botão de gravar com nível e tempo.

**Independent Test**: seguir os cenários abaixo num projeto novo.

**Acceptance Scenarios**:

1. **Given** permissão do microfone, **When** gravo 5 s, **Then** surge uma faixa "Narração" começando onde o cursor estava.

---

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: AAC 44,1 kHz mono; arquivo movido para as mídias do projeto.
- **FR-002**: Sem permissão: mensagem explicando onde ativar.
- **FR-003**: Tudo roda no aparelho, sem rede (constituição, princípio I).

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: Latência entre o vídeo e a voz menor que 100 ms com fones.

## Assumptions

- iOS/iPadOS 26 ou mais novo; app instalado por sideload a partir do IPA não assinado.
