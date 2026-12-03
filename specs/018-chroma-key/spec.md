# Feature Specification: Chroma key

**Feature Branch**: `018-chroma-key`

**Created**: 2026-12-03

**Status**: Implemented (untested on device)

**Input**: Remover uma cor (verde, azul ou outra) com intensidade e suavidade.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Fundo verde (Priority: P2)

Ligar chroma key numa sobreposição.

**Independent Test**: seguir os cenários abaixo num projeto novo.

**Acceptance Scenarios**:

1. **Given** uma sobreposição com fundo verde, **When** ligo chroma key, **Then** o verde some e a faixa principal aparece por trás.

---

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: Cubo de cor 32³ (Core Image); cinzas e tons escuros são preservados.
- **FR-002**: Tudo roda no aparelho, sem rede (constituição, princípio I).

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: Os cenários de aceitação passam no aparelho (lote de testes 1).

## Assumptions

- iOS/iPadOS 26 ou mais novo; app instalado por sideload a partir do IPA não assinado.
