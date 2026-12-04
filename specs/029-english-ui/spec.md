# Feature Specification: Interface em inglês

**Feature Branch**: `029-english-ui`

**Created**: 2026-12-03

**Status**: Implemented (untested on device)

**Input**: String Catalog com português (desenvolvimento) e inglês; o sistema escolhe pelo idioma do aparelho.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Interface em inglês (Priority: P2)

String Catalog com português (desenvolvimento) e inglês; o sistema escolhe pelo idioma do aparelho.

**Independent Test**: testes no host em `app/OpenCutTests` e o cenário abaixo num projeto novo.

**Acceptance Scenarios**:

1. Dado um aparelho em inglês, quando abro o app, então os textos aparecem em inglês.

## Requirements

- **FR-001**: Roda 100% no aparelho, sem rede (constituição, princípio I).
- **FR-002**: Cada ação é um passo de desfazer.
