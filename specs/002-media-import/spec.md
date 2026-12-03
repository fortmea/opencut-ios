# Feature Specification: Importar mídia

**Feature Branch**: `002-media-import`

**Created**: 2026-12-03

**Status**: Implemented (untested on device)

**Input**: Trazer vídeos, fotos e áudio da galeria e de Arquivos, sem rede.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Galeria (Priority: P1)

PhotosPicker em ordem de seleção, sem transcodificar (`.current`).

**Independent Test**: seguir os cenários abaixo num projeto novo.

**Acceptance Scenarios**:

1. **Given** vídeos HEVC 4K da galeria, **When** importo, **Then** entram com duração, tamanho e orientação corretos.

---

### User Story 2 - Arquivos (Priority: P2)

Vídeos e fotos de Arquivos; música e sons (inclusive o áudio de um vídeo).

**Independent Test**: seguir os cenários abaixo num projeto novo.

**Acceptance Scenarios**:

1. **Given** um .mp3 em Arquivos, **When** escolho Áudio > Música, **Then** ele vira uma faixa de áudio no cursor.

---

## Requirements *(mandatory)*

### Functional Requirements

- **FR-001**: Vídeos: duração, tamanho exibido, orientação (`preferredTransform` → `CGImagePropertyOrientation`) e se há áudio.
- **FR-002**: Fotos: tamanho já orientado (EXIF); renderizadas reduzidas a no máximo 4096 px.
- **FR-003**: Formatos não suportados geram uma mensagem e não interrompem os demais.
- **FR-004**: Tudo roda no aparelho, sem rede (constituição, princípio I).

## Success Criteria *(mandatory)*

### Measurable Outcomes

- **SC-001**: Importar 10 clipes de 1 min leva menos de 10 s num iPhone recente (cópia local).

## Assumptions

- iOS/iPadOS 26 ou mais novo; app instalado por sideload a partir do IPA não assinado.
