# Feature Specification: Biblioteca de projetos

**Feature Branch**: `001-project-library`

**Created**: 2026-12-03

**Status**: Implemented (untested on device)

**Input**: Criar, listar, abrir, renomear, duplicar e excluir projetos; salvar automaticamente.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Criar um projeto a partir da galeria (Priority: P1)

Quem abre o app escolhe vídeos e fotos e cai direto no editor com eles na linha do tempo.

**Independent Test**: seguir os cenários abaixo num projeto novo.

**Acceptance Scenarios**:

1. **Given** nenhum projeto, **When** toco em Novo projeto e escolho 3 vídeos, **Then** o editor abre com os 3 clipes na ordem escolhida.
2. **Given** um projeto aberto, **When** edito e fecho, **Then** ao reabrir tudo está como deixei.

---

### User Story 2 - Gerenciar projetos (Priority: P2)

Renomear, duplicar e excluir pela pressão longa no cartão.

**Independent Test**: seguir os cenários abaixo num projeto novo.

**Acceptance Scenarios**:

1. **Given** um projeto, **When** duplico, **Then** surge "<nome> (cópia)" com as mesmas mídias.
2. **Given** um projeto, **When** excluo e confirmo, **Then** a pasta dele some do disco; a galeria não muda.

---

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: O projeto é salvo em JSON (`Documents/Projects/<id>/project.json`) com `version`.
- **FR-002**: Mídias são copiadas para `Media/` do projeto e referenciadas só pelo nome do arquivo.
- **FR-003**: Salvamento automático até 1 s depois de cada mudança e ao fechar o editor.
- **FR-004**: Mídias que o projeto não usa mais são apagadas ao fechar o editor.
- **FR-005**: Projetos ilegíveis não derrubam a lista; um aviso informa quantos falharam.
- **FR-006**: Tudo roda no aparelho, sem rede (constituição, princípio I).

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: Abrir um projeto com 20 clipes leva menos de 1 s.
- **SC-002**: Nenhuma edição se perde ao fechar o app pelo seletor de apps.

## Assumptions

- iOS/iPadOS 26 ou mais novo; app instalado por sideload a partir do IPA não assinado.
