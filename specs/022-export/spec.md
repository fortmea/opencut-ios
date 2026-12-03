# Feature Specification: Exportar

**Feature Branch**: `022-export`

**Created**: 2026-12-03

**Status**: Implemented (untested on device)

**Input**: MP4 em 480p–4K, 24–60 fps, H.264 ou HEVC; salvar na galeria, compartilhar e manter em Arquivos.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Exportar e postar (Priority: P1)

Escolher qualidade e exportar com progresso.

**Independent Test**: seguir os cenários abaixo num projeto novo.

**Acceptance Scenarios**:

1. **Given** um projeto, **When** exporto 1080p 30 fps, **Then** o arquivo fica pronto, posso salvar na galeria (permissão só de adição) e compartilhar.

---

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: Mesmo `CompositionBuilder` da prévia.
- **FR-002**: Exports em `Documents/Exports`, visíveis no app Arquivos.
- **FR-003**: Tudo roda no aparelho, sem rede (constituição, princípio I).

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: Exportar 1 min 1080p em menos de 1 min num iPhone recente (não testado).

## Assumptions

- iOS/iPadOS 26 ou mais novo; app instalado por sideload a partir do IPA não assinado.
