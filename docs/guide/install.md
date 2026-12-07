---
layout: default
title: "Instalar"
lang: pt-BR
layout_class: guide-layout
permalink: /guide/install/
en_url: /en/guide/install/
---

<nav class="side"><a href="{{ '/guide/install/' | relative_url }}" class="on">Instalar</a><a href="{{ '/guide/start/' | relative_url }}">Primeiros passos</a><a href="{{ '/guide/timeline/' | relative_url }}">Linha do tempo</a><a href="{{ '/guide/layers/' | relative_url }}">Camadas</a><a href="{{ '/guide/edit/' | relative_url }}">Cortar e ajustar</a><a href="{{ '/guide/text/' | relative_url }}">Texto e legendas</a><a href="{{ '/guide/audio/' | relative_url }}">Áudio</a><a href="{{ '/guide/looks/' | relative_url }}">Filtros, efeitos e transições</a><a href="{{ '/guide/export/' | relative_url }}">Exportar</a><a href="{{ '/guide/keys/' | relative_url }}">Atalhos e iPad</a><a href="{{ '/guide/troubleshooting/' | relative_url }}">Problemas comuns</a></nav>
<div class="guide-body" markdown="1">

# Instalar

O OpenCut não está na App Store. Você instala o arquivo `OpenCut.ipa` (sem assinatura) direto no aparelho.

1. Baixe o `OpenCut.ipa` da [última versão](https://github.com/fortmea/opencut-ios/releases/latest).
2. Instale com uma ferramenta de sideload: **LiveContainer**, **AltStore**, **Sideloadly** ou similar. O app é assinado pela própria ferramenta com o seu Apple ID.
3. Abra o OpenCut. Na primeira vez aparece um tour rápido; ele fica disponível depois no botão de ajuda.

<div class="note">Requer iOS 26. Funciona em iPhone e iPad. Apps assinados com Apple ID gratuito precisam ser reassinados a cada 7 dias.</div>

### Pacotes de modelo (opcional)

Dois recursos usam um modelo que você instala só se quiser: a **câmera lenta suave** (`RIFE.opencutmodel.zip`, 10 MB) e
**separar voz** (`Demucs.opencutmodel.zip`, 102 MB). Baixe-os na mesma [versão](https://github.com/fortmea/opencut-ios/releases/latest)
e importe o `.zip` como veio em **Ajustes** (engrenagem na biblioteca) > **Modelos de IA** > **Importar pacote**. Detalhes em
[Primeiros passos]({{ '/guide/start/' | relative_url }}). O app funciona sem eles e nunca baixa nada sozinho.

### Permissões

- **Fotos**: para importar da galeria e salvar vídeos exportados.
- **Microfone**: só para gravar narração.
- **Reconhecimento de fala**: só para legendas automáticas, sempre no aparelho.


</div>
