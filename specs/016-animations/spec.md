# Feature Specification: Animações de entrada e saída

**Feature Branch**: `016-animations`

**Created**: 2026-12-03

**Status**: Implemented (untested on device)

**Input**: Esmaecer, aproximar, afastar, deslizar (4 direções), girar, pop, quicar e digitar (texto).

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Entrada animada (Priority: P2)

Escolher animação de entrada/saída e duração.

**Independent Test**: seguir os cenários abaixo num projeto novo.

**Acceptance Scenarios**:

1. **Given** um texto com Digitar de 1 s, **When** toco, **Then** as letras aparecem uma a uma.

---

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: Entrada + saída nunca passam da duração do item.
- **FR-002**: Tudo roda no aparelho, sem rede (constituição, princípio I).

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: Os cenários de aceitação passam no aparelho (lote de testes 1).

## Assumptions

- iOS/iPadOS 26 ou mais novo; app instalado por sideload a partir do IPA não assinado.
