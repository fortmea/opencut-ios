# Feature Specification: Efeitos

**Feature Branch**: `012-effects`

**Created**: 2026-12-03

**Status**: Implemented (untested on device)

**Input**: 20 efeitos combináveis, vários animados no tempo (tremor, pulsar, flash, glitch RGB, VHS, zoom blur…).

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Efeito de vídeo (Priority: P2)

Ligar efeitos e ajustar a força de cada um.

**Independent Test**: seguir os cenários abaixo num projeto novo.

**Acceptance Scenarios**:

1. **Given** um clipe, **When** ligo Tremor e Glitch RGB, **Then** os dois aparecem juntos e se movem com o tempo.

---

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: Efeitos recebem o tempo local do clipe.
- **FR-002**: Efeitos que borram preservam o tamanho do quadro.
- **FR-003**: Tudo roda no aparelho, sem rede (constituição, princípio I).

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: Os cenários de aceitação passam no aparelho (lote de testes 1).

## Assumptions

- iOS/iPadOS 26 ou mais novo; app instalado por sideload a partir do IPA não assinado.
