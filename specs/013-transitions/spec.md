# Feature Specification: Transições

**Feature Branch**: `013-transitions`

**Created**: 2026-12-03

**Status**: Implemented (untested on device)

**Input**: 20 transições entre clipes da faixa principal com duração ajustável.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Juntar cenas (Priority: P1)

Tocar o marcador entre clipes, escolher e ajustar a duração.

**Independent Test**: seguir os cenários abaixo num projeto novo.

**Acceptance Scenarios**:

1. **Given** dois clipes, **When** escolho Deslizar ← de 0,5 s, **Then** eles se sobrepõem 0,5 s e o segundo entra pela direita.

---

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: Duração limitada à metade do clipe mais curto.
- **FR-002**: Aplicar a todas as junções.
- **FR-003**: Som em crossfade na sobreposição.
- **FR-004**: Tudo roda no aparelho, sem rede (constituição, princípio I).

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: Os cenários de aceitação passam no aparelho (lote de testes 1).

## Assumptions

- iOS/iPadOS 26 ou mais novo; app instalado por sideload a partir do IPA não assinado.
