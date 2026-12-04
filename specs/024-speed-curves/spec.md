# Feature Specification: Curvas de velocidade

**Feature Branch**: `024-speed-curves`

**Created**: 2026-12-03

**Status**: Implemented (untested on device)

**Input**: Montagem, herói, bala, acelera e desacelera sobre um clipe de vídeo; a velocidade do clipe é a média, então a duração não muda.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Curvas de velocidade (Priority: P2)

Montagem, herói, bala, acelera e desacelera sobre um clipe de vídeo; a velocidade do clipe é a média, então a duração não muda.

**Independent Test**: testes no host em `app/OpenCutTests` e o cenário abaixo num projeto novo.

**Acceptance Scenarios**:

1. Dado um clipe de vídeo, quando escolho Herói em Velocidade, então o trecho do meio fica lento e as pontas rápidas, e o clipe dura o mesmo. Dividir um clipe com curva mantém o corte e o tempo total.

## Requirements

- **FR-001**: Roda 100% no aparelho, sem rede (constituição, princípio I).
- **FR-002**: Cada ação é um passo de desfazer.
