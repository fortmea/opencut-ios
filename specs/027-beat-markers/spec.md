# Feature Specification: Marcar batidas e encaixar cortes

**Feature Branch**: `027-beat-markers`

**Created**: 2026-12-03

**Status**: Implemented (untested on device)

**Input**: Detecta batidas de uma música no aparelho, mostra marcas no áudio e move o fim de cada clipe da faixa principal para a batida mais próxima.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Marcar batidas e encaixar cortes (Priority: P2)

Detecta batidas de uma música no aparelho, mostra marcas no áudio e move o fim de cada clipe da faixa principal para a batida mais próxima.

**Independent Test**: testes no host em `app/OpenCutTests` e o cenário abaixo num projeto novo.

**Acceptance Scenarios**:

1. Dado um áudio de música, quando toco Batidas > Marcar batidas, então marcas aparecem; Encaixar cortes alinha os cortes sem deixar clipes com menos de 0,4 s.

## Requirements

- **FR-001**: Roda 100% no aparelho, sem rede (constituição, princípio I).
- **FR-002**: Cada ação é um passo de desfazer.
