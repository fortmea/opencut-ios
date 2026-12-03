# Feature Specification: Sobreposições (picture-in-picture)

**Feature Branch**: `010-overlays`

**Created**: 2026-12-03

**Status**: Implemented (untested on device)

**Input**: Vídeos e fotos sobre a faixa principal, com posição, escala, rotação, opacidade e modo de mistura.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - PiP (Priority: P1)

Adicionar uma sobreposição no cursor e posicioná-la com gestos.

**Independent Test**: seguir os cenários abaixo num projeto novo.

**Acceptance Scenarios**:

1. **Given** um vídeo principal, **When** adiciono outro como sobreposição, **Then** ele aparece em 60% do tamanho, no centro.

---

### User Story 2 - Mistura (Priority: P3)

Multiplicar, tela, sobrepor, luz suave etc.

**Independent Test**: seguir os cenários abaixo num projeto novo.

**Acceptance Scenarios**:

1. **Given** uma sobreposição, **When** escolho Tela, **Then** o preto dela fica transparente.

---

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: 12 modos de mistura (Core Image).
- **FR-002**: Som das sobreposições entra no mix com volume próprio.
- **FR-003**: Tudo roda no aparelho, sem rede (constituição, princípio I).

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: Os cenários de aceitação passam no aparelho (lote de testes 1).

## Assumptions

- iOS/iPadOS 26 ou mais novo; app instalado por sideload a partir do IPA não assinado.
