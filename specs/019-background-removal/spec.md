# Feature Specification: Remover fundo

**Feature Branch**: `019-background-removal`

**Created**: 2026-12-03

**Status**: Implemented (untested on device)

**Input**: Recortar pessoas do fundo com a segmentação de pessoas do Vision, no aparelho.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Recorte de pessoa (Priority: P3)

Ligar Remover fundo num clipe.

**Independent Test**: seguir os cenários abaixo num projeto novo.

**Acceptance Scenarios**:

1. **Given** um vídeo de uma pessoa, **When** ligo Remover fundo, **Then** só a pessoa fica visível.

---

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: `VNGeneratePersonSegmentationRequest` (qualidade balanceada), reutilizado entre quadros.
- **FR-002**: Tudo roda no aparelho, sem rede (constituição, princípio I).

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: Prévia fluida em 720p num iPhone recente (não testado).

## Assumptions

- iOS/iPadOS 26 ou mais novo; app instalado por sideload a partir do IPA não assinado.
