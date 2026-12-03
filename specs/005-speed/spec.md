# Feature Specification: Velocidade

**Feature Branch**: `005-speed`

**Created**: 2026-12-03

**Status**: Implemented (untested on device)

**Input**: Velocidade constante de 0,1x a 10x em clipes e áudios, mantendo o tom.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Câmera lenta e acelerado (Priority: P1)

Slider logarítmico e atalhos (0,25x…10x).

**Independent Test**: seguir os cenários abaixo num projeto novo.

**Acceptance Scenarios**:

1. **Given** um clipe de 4 s, **When** ponho 2x, **Then** ele dura 2 s e o som não fica fino.

---

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: Keyframes mantêm o mesmo ponto da fonte ao mudar a velocidade.
- **FR-002**: `audioTimePitchAlgorithm = .spectral` na prévia e no export.
- **FR-003**: Tudo roda no aparelho, sem rede (constituição, princípio I).

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: Mudar a velocidade atualiza a prévia em menos de 0,5 s.

## Assumptions

- iOS/iPadOS 26 ou mais novo; app instalado por sideload a partir do IPA não assinado.
