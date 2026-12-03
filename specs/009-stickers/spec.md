# Feature Specification: Stickers

**Feature Branch**: `009-stickers`

**Created**: 2026-12-03

**Status**: Implemented (untested on device)

**Input**: Emojis como stickers, com animação pop por padrão.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Enfeitar (Priority: P2)

Grade de emojis; toque adiciona no cursor.

**Independent Test**: seguir os cenários abaixo num projeto novo.

**Acceptance Scenarios**:

1. **Given** a grade, **When** toco 🔥, **Then** um sticker de 3 s aparece no centro com pop.

---

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: Stickers são textos com `isSticker` e tamanho maior.
- **FR-002**: Tudo roda no aparelho, sem rede (constituição, princípio I).

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: Os cenários de aceitação passam no aparelho (lote de testes 1).

## Assumptions

- iOS/iPadOS 26 ou mais novo; app instalado por sideload a partir do IPA não assinado.
