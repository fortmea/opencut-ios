# Feature Specification: Exportar e importar projeto como pacote

**Feature Branch**: `032-project-package`

**Created**: 2026-12-03

**Status**: Implemented (untested on device)

**Input**: Pasta .opencutproj (project.json + Media) compartilhável; importar cria um projeto novo, sem sobrescrever.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Exportar e importar projeto como pacote (Priority: P2)

Pasta .opencutproj (project.json + Media) compartilhável; importar cria um projeto novo, sem sobrescrever.

**Independent Test**: testes no host em `app/OpenCutTests` e o cenário abaixo num projeto novo.

**Acceptance Scenarios**:

1. Dado um projeto, quando toco Exportar projeto, então a folha de compartilhamento oferece o pacote; Importar o traz de volta como cópia.

## Requirements

- **FR-001**: Roda 100% no aparelho, sem rede (constituição, princípio I).
- **FR-002**: Cada ação é um passo de desfazer.
