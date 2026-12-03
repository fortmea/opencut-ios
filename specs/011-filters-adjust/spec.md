# Feature Specification: Filtros e ajustes

**Feature Branch**: `011-filters-adjust`

**Created**: 2026-12-03

**Status**: Implemented (untested on device)

**Input**: 19 filtros com intensidade e 12 ajustes (brilho, contraste, saturação, exposição, temperatura, matiz, vibração, realces, sombras, nitidez, vinheta, esmaecer).

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Dar um look (Priority: P1)

Escolher filtro e intensidade; aplicar a todos.

**Independent Test**: seguir os cenários abaixo num projeto novo.

**Acceptance Scenarios**:

1. **Given** 5 clipes, **When** aplico Cinema a todos, **Then** todos ficam com o mesmo look.

---

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: Só filtros nativos do Core Image; intensidade por dissolve com o original.
- **FR-002**: Tudo roda no aparelho, sem rede (constituição, princípio I).

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: Ajustes atualizam a prévia sem reconstruir a composição.

## Assumptions

- iOS/iPadOS 26 ou mais novo; app instalado por sideload a partir do IPA não assinado.
