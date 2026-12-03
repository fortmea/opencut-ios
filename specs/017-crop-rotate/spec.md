# Feature Specification: Recortar, girar e espelhar

**Feature Branch**: `017-crop-rotate`

**Created**: 2026-12-03

**Status**: Implemented (untested on device)

**Input**: Recorte livre ou por proporção, giro de 90° e espelhamento horizontal/vertical.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Enquadrar (Priority: P2)

Recortar um vídeo para 1:1.

**Independent Test**: seguir os cenários abaixo num projeto novo.

**Acceptance Scenarios**:

1. **Given** um vídeo 16:9, **When** escolho 1:1, **Then** fica o maior quadrado centrado.

---

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: Recorte em coordenadas normalizadas da fonte já orientada.
- **FR-002**: Tudo roda no aparelho, sem rede (constituição, princípio I).

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: Os cenários de aceitação passam no aparelho (lote de testes 1).

## Assumptions

- iOS/iPadOS 26 ou mais novo; app instalado por sideload a partir do IPA não assinado.
