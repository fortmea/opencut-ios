---
layout: default
title: "Primeiros passos"
lang: pt-BR
layout_class: guide-layout
permalink: /guide/start/
en_url: /en/guide/start/
---

<nav class="side"><a href="{{ '/guide/install/' | relative_url }}">Instalar</a><a href="{{ '/guide/start/' | relative_url }}" class="on">Primeiros passos</a><a href="{{ '/guide/timeline/' | relative_url }}">Linha do tempo</a><a href="{{ '/guide/layers/' | relative_url }}">Camadas</a><a href="{{ '/guide/edit/' | relative_url }}">Cortar e ajustar</a><a href="{{ '/guide/text/' | relative_url }}">Texto e legendas</a><a href="{{ '/guide/audio/' | relative_url }}">Áudio</a><a href="{{ '/guide/looks/' | relative_url }}">Filtros, efeitos e transições</a><a href="{{ '/guide/export/' | relative_url }}">Exportar</a><a href="{{ '/guide/keys/' | relative_url }}">Atalhos e iPad</a><a href="{{ '/guide/troubleshooting/' | relative_url }}">Problemas comuns</a></nav>
<div class="guide-body" markdown="1">

# Primeiros passos

Toque em **Novo projeto** e escolha vídeos e fotos da galeria, ou use **Vazio** e adicione depois pelo botão **+** da linha do tempo. Também dá para importar pelo botão **Arquivos** do editor.

<img class="shot" src="{{ '/assets/shots/library-pt.png' | relative_url }}" alt="library">

Tudo é salvo automaticamente no aparelho. O botão **Continuar** abre o último projeto editado. Segurando um projeto você renomeia, duplica ou exclui.

Para reaproveitar um projeto, segure-o e escolha **Salvar como modelo**. Os modelos aparecem em **Modelos**, logo abaixo de Novo projeto: toque em um para começar um projeto novo com a mesma estrutura e mídias (o modelo não muda); segure para excluí-lo.

### Modelos de IA (opcionais)

Alguns recursos usam um **pacote de modelo** que você instala se quiser: a **câmera lenta suave** usa o RIFE (**RIFE.opencutmodel.zip**) e **Separar voz** usa o Demucs (**Demucs.opencutmodel.zip**, cerca de 80 MB). O OpenCut funciona sem eles e nunca baixa nada sozinho; o modelo roda só no aparelho.

1. No computador ou no próprio aparelho, abra a página **Releases** do repositório do OpenCut no GitHub e baixe o arquivo do pacote que quer (**RIFE.opencutmodel.zip** ou **Demucs.opencutmodel.zip**).
2. Na biblioteca do OpenCut, toque na **engrenagem** (Ajustes) > **Modelos de IA** > **Importar pacote** e escolha o arquivo baixado (no app Arquivos, em **Downloads**). Não precisa descompactar; se já descompactou, escolha a pasta **.opencutmodel**.

O app confere o pacote, prepara o modelo para o aparelho (leva alguns segundos) e o mostra na lista com nome, versão, tipo, tamanho e licença. Toque na licença para ler o texto completo; **Remover** apaga o pacote. Se a pasta não for um pacote, se o formato for mais novo do que o app entende ou se o modelo não tiver as entradas esperadas, o app explica o motivo e nada muda.

### Tela do editor

- No topo: fechar, nome do projeto, resolução e **Exportar**.
- No meio: a prévia, com o tempo, o botão de tocar, o **losango** de keyframes, **desfazer** e **refazer**.
- Embaixo: a linha do tempo e, abaixo dela, a barra de ferramentas, que muda conforme o que está selecionado.

<img class="shot" src="{{ '/assets/shots/editor-pt.png' | relative_url }}" alt="editor">


</div>
