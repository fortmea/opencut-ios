# Feature Specification: Texto

**Feature Branch**: `008-text`

**Created**: 2026-12-03

**Status**: Implemented (untested on device)

**Input**: Textos com fonte, cor, contorno, fundo, brilho neon, sombra, alinhamento, espaçamento e estilos prontos.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Título (Priority: P1)

Adicionar, editar e posicionar texto direto na prévia.

**Independent Test**: seguir os cenários abaixo num projeto novo.

**Acceptance Scenarios**:

1. **Given** um texto novo, **When** digito e arrasto na prévia, **Then** ele aparece ali na prévia e no export.

---

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: Renderizado com Core Text (seguro em threads), tamanho relativo à altura do canvas.
- **FR-002**: 18 fontes do sistema; emojis por fallback.
- **FR-003**: Tudo roda no aparelho, sem rede (constituição, princípio I).

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: Texto nítido em 4K.

## Assumptions

- iOS/iPadOS 26 ou mais novo; app instalado por sideload a partir do IPA não assinado.
