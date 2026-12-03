# Feature Specification: Formato e fundo

**Feature Branch**: `014-canvas`

**Created**: 2026-12-03

**Status**: Implemented (untested on device)

**Input**: Proporções (Original, 9:16, 16:9, 1:1, 4:5, 3:4, 4:3, 21:9) e fundo (desfoque do próprio vídeo ou cor).

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Formato para redes (Priority: P1)

Trocar a proporção a qualquer momento.

**Independent Test**: seguir os cenários abaixo num projeto novo.

**Acceptance Scenarios**:

1. **Given** um vídeo 16:9, **When** escolho 9:16 com fundo desfocado, **Then** o vídeo fica centrado sobre a versão desfocada dele.

---

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: Tamanho de render com lados pares.
- **FR-002**: Tudo roda no aparelho, sem rede (constituição, princípio I).

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: Os cenários de aceitação passam no aparelho (lote de testes 1).

## Assumptions

- iOS/iPadOS 26 ou mais novo; app instalado por sideload a partir do IPA não assinado.
