# Feature Specification: Seleção múltipla e edição em lote

**Feature Branch**: `031-multi-select`

**Created**: 2026-12-03

**Status**: Implemented (untested on device)

**Input**: Modo Selecionar: toques marcam vários itens; excluir, duplicar, velocidade, silenciar e copiar o visual do primeiro para os outros.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Seleção múltipla e edição em lote (Priority: P2)

Modo Selecionar: toques marcam vários itens; excluir, duplicar, velocidade, silenciar e copiar o visual do primeiro para os outros.

**Independent Test**: testes no host em `app/OpenCutTests` e o cenário abaixo num projeto novo.

**Acceptance Scenarios**:

1. Dado o modo Selecionar, quando marco três clipes e toco Excluir, então os três saem em um passo de desfazer.

## Requirements

- **FR-001**: Roda 100% no aparelho, sem rede (constituição, princípio I).
- **FR-002**: Cada ação é um passo de desfazer.
