# Feature Specification: Transformar e keyframes

**Feature Branch**: `015-transform-keyframes`

**Created**: 2026-12-03

**Status**: Implemented (untested on device)

**Input**: Arrastar, pinçar e girar itens na prévia com encaixe no centro e em ângulos retos; keyframes de posição, escala, rotação e opacidade.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Movimento (Priority: P1)

Adicionar keyframes em dois pontos e ver o item se mover entre eles.

**Independent Test**: seguir os cenários abaixo num projeto novo.

**Acceptance Scenarios**:

1. **Given** um texto com keyframes em 1 s (esquerda) e 3 s (direita), **When** toco, **Then** ele desliza suavemente entre eles.

---

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: Com keyframes, mexer no item cria/atualiza o keyframe no cursor.
- **FR-002**: Interpolação com easing (smoothstep).
- **FR-003**: Tudo roda no aparelho, sem rede (constituição, princípio I).

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: Os cenários de aceitação passam no aparelho (lote de testes 1).

## Assumptions

- iOS/iPadOS 26 ou mais novo; app instalado por sideload a partir do IPA não assinado.
