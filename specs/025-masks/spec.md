# Feature Specification: Máscaras

**Feature Branch**: `025-masks`

**Created**: 2026-12-03

**Status**: Implemented (untested on device)

**Input**: Círculo, retângulo, linear e espelho, com posição, tamanho, suavização, rotação e inverter.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Máscaras (Priority: P2)

Círculo, retângulo, linear e espelho, com posição, tamanho, suavização, rotação e inverter.

**Independent Test**: testes no host em `app/OpenCutTests` e o cenário abaixo num projeto novo.

**Acceptance Scenarios**:

1. Dado um clipe, quando escolho Máscara > Círculo, então só o círculo aparece; Inverter mostra o contrário.

## Requirements

- **FR-001**: Roda 100% no aparelho, sem rede (constituição, princípio I).
- **FR-002**: Cada ação é um passo de desfazer.
