# Feature Specification: Estabilização

**Feature Branch**: `030-stabilization`

**Created**: 2026-12-03

**Status**: Implemented (untested on device)

**Input**: Mede o movimento da câmera com o registro de imagens do Vision, suaviza o caminho e move/amplia cada quadro (10%) para compensar.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Estabilização (Priority: P2)

Mede o movimento da câmera com o registro de imagens do Vision, suaviza o caminho e move/amplia cada quadro (10%) para compensar.

**Independent Test**: testes no host em `app/OpenCutTests` e o cenário abaixo num projeto novo.

**Acceptance Scenarios**:

1. Dado um clipe de vídeo, quando toco Estabilizar, então a análise roda no aparelho e a imagem fica mais firme; tocar de novo remove.

## Requirements

- **FR-001**: Roda 100% no aparelho, sem rede (constituição, princípio I).
- **FR-002**: Cada ação é um passo de desfazer.
