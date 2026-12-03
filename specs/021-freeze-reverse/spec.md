# Feature Specification: Congelar quadro e inverter

**Feature Branch**: `021-freeze-reverse`

**Created**: 2026-12-03

**Status**: Implemented (untested on device)

**Input**: Congelar o quadro do cursor por 3 s e inverter um clipe (sem som).

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Freeze (Priority: P2)

Congelar no cursor.

**Independent Test**: seguir os cenários abaixo num projeto novo.

**Acceptance Scenarios**:

1. **Given** um clipe, **When** toco Congelar, **Then** o clipe é dividido e uma foto de 3 s do quadro entra no meio.

---

### User Story 2 - Inverter (Priority: P3)

Tocar ao contrário.

**Independent Test**: seguir os cenários abaixo num projeto novo.

**Acceptance Scenarios**:

1. **Given** um clipe de 10 s, **When** inverto, **Then** ele toca de trás para frente, com progresso visível.

---

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: Inversão lê pedaços de 0,5 s do fim para o começo (memória baixa), até 1920 px.
- **FR-002**: Tudo roda no aparelho, sem rede (constituição, princípio I).

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: Os cenários de aceitação passam no aparelho (lote de testes 1).

## Assumptions

- iOS/iPadOS 26 ou mais novo; app instalado por sideload a partir do IPA não assinado.
