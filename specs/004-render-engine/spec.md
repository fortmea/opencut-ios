# Feature Specification: Motor de render único

**Feature Branch**: `004-render-engine`

**Created**: 2026-12-03

**Status**: Implemented (untested on device)

**Input**: Prévia e exportação usam a mesma `AVComposition` e o mesmo compositor Core Image.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - O que vejo é o que exporto (Priority: P1)

Qualquer propriedade visual aparece igual na prévia 720p e no export 4K.

**Independent Test**: seguir os cenários abaixo num projeto novo.

**Acceptance Scenarios**:

1. **Given** um texto com contorno no canto, **When** exporto em 1080p e 4K, **Then** posição e tamanho relativos são idênticos à prévia.

---

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: Faixa principal alterna entre duas faixas da composição (A/B) para transições sobrepostas.
- **FR-002**: Sobreposições de vídeo e áudio usam uma faixa por raia.
- **FR-003**: Um vídeo preto mínimo (gerado e guardado em Caches) cobre toda a duração, garantindo um quadro para fotos e textos.
- **FR-004**: Uma única instrução cobre exatamente a duração da composição; o plano (`RenderPlan`) é um valor `Sendable`.
- **FR-005**: Unidades relativas ao canvas para posição, tamanho de texto e parâmetros de filtros.
- **FR-006**: Tudo roda no aparelho, sem rede (constituição, princípio I).

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: Testes de integração no CI renderizam quadros pelo compositor e exportam um MP4.

## Assumptions

- iOS/iPadOS 26 ou mais novo; app instalado por sideload a partir do IPA não assinado.
