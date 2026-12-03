# Feature Specification: Integração contínua e releases

**Feature Branch**: `023-ci`

**Created**: 2026-12-03

**Status**: Implemented (untested on device)

**Input**: CI em `macos-26`: XcodeGen, testes no simulador, IPA não assinado; tags `v*` publicam release.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - IPA para sideload (Priority: P1)

Todo push na main gera o artefato; uma tag gera release.

**Independent Test**: seguir os cenários abaixo num projeto novo.

**Acceptance Scenarios**:

1. **Given** uma tag v0.1.0, **When** o workflow termina, **Then** a release tem `OpenCut.ipa` sem assinatura, perfil ou extensão.

---

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: O repositório não é fork (forks não recebem runners macOS na conta).
- **FR-002**: Tudo roda no aparelho, sem rede (constituição, princípio I).

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: Os cenários de aceitação passam no aparelho (lote de testes 1).

## Assumptions

- iOS/iPadOS 26 ou mais novo; app instalado por sideload a partir do IPA não assinado.
