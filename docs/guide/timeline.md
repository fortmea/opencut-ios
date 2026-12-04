---
layout: default
title: "Linha do tempo"
lang: pt-BR
layout_class: guide-layout
permalink: /guide/timeline/
en_url: /en/guide/timeline/
---

<nav class="side"><a href="{{ '/guide/install/' | relative_url }}">Instalar</a><a href="{{ '/guide/start/' | relative_url }}">Primeiros passos</a><a href="{{ '/guide/timeline/' | relative_url }}" class="on">Linha do tempo</a><a href="{{ '/guide/layers/' | relative_url }}">Camadas</a><a href="{{ '/guide/edit/' | relative_url }}">Cortar e ajustar</a><a href="{{ '/guide/text/' | relative_url }}">Texto e legendas</a><a href="{{ '/guide/audio/' | relative_url }}">Áudio</a><a href="{{ '/guide/looks/' | relative_url }}">Filtros, efeitos e transições</a><a href="{{ '/guide/export/' | relative_url }}">Exportar</a><a href="{{ '/guide/keys/' | relative_url }}">Atalhos e iPad</a><a href="{{ '/guide/troubleshooting/' | relative_url }}">Problemas comuns</a></nav>
<div class="guide-body" markdown="1">

# Linha do tempo

O ponto de reprodução fica sempre no centro. **Deslize** a linha do tempo para mover o tempo e **pince** para dar zoom.

<img class="shot" src="{{ '/assets/shots/markers-pt.png' | relative_url }}" alt="markers">

- **Tocar** num bloco o seleciona; tocar de novo solta a seleção. Tocar num lugar vazio também solta.
- **Arrastar as bordas** de um bloco selecionado apara o começo ou o fim. Um vídeo não estende além do arquivo original.
- **Segurar e arrastar** move um bloco no tempo. Na trilha principal, reordena os clipes.
- O **marcador** entre dois clipes abre as transições.

<video controls muted loop playsinline preload="metadata" src="{{ '/assets/video/timeline.mp4' | relative_url }}" title="Zoom, deslizar e marcadores"></video>

### Altura e muitas camadas

A trilha principal fica sempre à vista: as camadas ficam numa área acima dela e o áudio numa área abaixo, e cada área rola sozinha quando há mais linhas do que espaço. Ao selecionar um item (na imagem ou na linha do tempo), a linha dele rola para a vista. Arraste a **alça** no canto superior direito da linha do tempo para dar mais ou menos altura (a escolha fica no aparelho).

### Arrastar blocos

Ao segurar e arrastar um bloco, um **selo de tempo** mostra onde ele começa. Se você levar o dedo até a borda esquerda ou direita da linha do tempo e esperar, ela rola sozinha (mais rápido quanto mais perto da borda) e o bloco acompanha. Ao reordenar clipes da trilha principal, uma **barra rosa** mostra onde o clipe vai entrar.

### Ímã

Ao mover ou aparar sobreposições, textos e áudio, a borda é atraída (cerca de 8 pontos na tela, em qualquer zoom) para o ponto de reprodução, o início da linha do tempo, marcadores, bordas de outros itens e batidas de música; uma linha rosa mostra onde encaixou e o aparelho vibra de leve. O botão **Ímã** liga e desliga isso (a escolha fica no aparelho, não no projeto).

### Marcadores

O botão **Marcador** põe uma bandeira na régua no ponto de reprodução (toque de novo no mesmo lugar para remover). Quando há marcadores, aparecem **Marcador anterior** e **Próximo marcador** para pular entre eles. Marcadores entram no desfazer e são salvos com o projeto.

### Trim

<video controls muted loop playsinline preload="metadata" src="{{ '/assets/video/trim.mp4' | relative_url }}" title="Aparar um clipe"></video>


</div>
