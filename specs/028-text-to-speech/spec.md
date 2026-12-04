# Feature Specification: Texto para fala

**Feature Branch**: `028-text-to-speech`

**Created**: 2026-12-03

**Status**: Implemented (untested on device)

**Input**: Fala com as vozes do sistema, gerada no aparelho e inserida como narração no cursor.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Texto para fala (Priority: P2)

Fala com as vozes do sistema, gerada no aparelho e inserida como narração no cursor.

**Independent Test**: testes no host em `app/OpenCutTests` e o cenário abaixo num projeto novo.

**Acceptance Scenarios**:

1. Dado um texto, quando toco Adicionar no cursor, então um áudio de narração com a fala entra na linha do tempo.

## Requirements

- **FR-001**: Roda 100% no aparelho, sem rede (constituição, princípio I).
- **FR-002**: Cada ação é um passo de desfazer.
