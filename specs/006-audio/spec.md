# Feature Specification: Áudio

**Feature Branch**: `006-audio`

**Created**: 2026-12-03

**Status**: Implemented (untested on device)

**Input**: Volume (0–200%), mudo, fade in/out, música e sons de Arquivos, extrair áudio de clipes, formas de onda.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Trilha sonora (Priority: P1)

Adicionar música no cursor, aparar, mover e fazer fade.

**Independent Test**: seguir os cenários abaixo num projeto novo.

**Acceptance Scenarios**:

1. **Given** uma música, **When** ponho fade out de 2 s, **Then** ela some suavemente no fim.

---

### User Story 2 - Separar o som (Priority: P2)

Extrair o áudio de um clipe para editá-lo à parte.

**Independent Test**: seguir os cenários abaixo num projeto novo.

**Acceptance Scenarios**:

1. **Given** um clipe com som, **When** toco Extrair áudio, **Then** surge uma faixa de áudio alinhada e o clipe fica mudo.

---

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: Transições na faixa principal fazem crossfade do som.
- **FR-002**: Formas de onda calculadas no aparelho (8 kHz, picos a 20/s).
- **FR-003**: Tudo roda no aparelho, sem rede (constituição, princípio I).

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: Sem estalos entre clipes cortados.

## Assumptions

- iOS/iPadOS 26 ou mais novo; app instalado por sideload a partir do IPA não assinado.
