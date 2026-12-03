# Feature Specification: Legendas automáticas

**Feature Branch**: `020-captions`

**Created**: 2026-12-03

**Status**: Implemented (untested on device)

**Input**: Reconhecer a fala da linha do tempo com `requiresOnDeviceRecognition` e criar legendas editáveis.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Legendar (Priority: P1)

Escolher o idioma e gerar.

**Independent Test**: seguir os cenários abaixo num projeto novo.

**Acceptance Scenarios**:

1. **Given** um vídeo com fala em português, **When** gero legendas, **Then** surgem textos curtos sincronizados na parte de baixo.
2. **Given** um idioma sem modelo no aparelho, **When** tento gerar, **Then** uma mensagem explica que não está disponível.

---

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: Linhas de até 6 palavras ou 2,8 s, quebradas em pausas e fim de frase.
- **FR-002**: Gerar de novo substitui as legendas anteriores.
- **FR-003**: Tudo roda no aparelho, sem rede (constituição, princípio I).

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: Nenhum áudio sai do aparelho.

## Assumptions

- iOS/iPadOS 26 ou mais novo; app instalado por sideload a partir do IPA não assinado.
