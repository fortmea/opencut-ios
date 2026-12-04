# Feature Specification: Efeitos de voz e redução de ruído

**Feature Branch**: `026-voice-effects`

**Created**: 2026-12-03

**Status**: Implemented (untested on device)

**Input**: Agudo, grave, robô, eco, salão, telefone e redução de ruído, renderizados offline com AVAudioEngine; o arquivo mantém a duração.

## User Scenarios & Testing *(mandatory)*

### User Story 1 - Efeitos de voz e redução de ruído (Priority: P2)

Agudo, grave, robô, eco, salão, telefone e redução de ruído, renderizados offline com AVAudioEngine; o arquivo mantém a duração.

**Independent Test**: testes no host em `app/OpenCutTests` e o cenário abaixo num projeto novo.

**Acceptance Scenarios**:

1. Dado um áudio selecionado, quando toco Voz > Reduzir ruído, então os trechos só com ruído ficam quase mudos e a fala é mantida. Desfazer volta ao original.

## Requirements

- **FR-001**: Roda 100% no aparelho, sem rede (constituição, princípio I).
- **FR-002**: Cada ação é um passo de desfazer.
