---
layout: default
title: "Camadas"
lang: pt-BR
layout_class: guide-layout
permalink: /guide/layers/
en_url: /en/guide/layers/
---

<nav class="side"><a href="{{ '/guide/install/' | relative_url }}">Instalar</a><a href="{{ '/guide/start/' | relative_url }}">Primeiros passos</a><a href="{{ '/guide/timeline/' | relative_url }}">Linha do tempo</a><a href="{{ '/guide/layers/' | relative_url }}" class="on">Camadas</a><a href="{{ '/guide/edit/' | relative_url }}">Cortar e ajustar</a><a href="{{ '/guide/text/' | relative_url }}">Texto e legendas</a><a href="{{ '/guide/audio/' | relative_url }}">Áudio</a><a href="{{ '/guide/looks/' | relative_url }}">Filtros, efeitos e transições</a><a href="{{ '/guide/export/' | relative_url }}">Exportar</a><a href="{{ '/guide/keys/' | relative_url }}">Atalhos e iPad</a><a href="{{ '/guide/troubleshooting/' | relative_url }}">Problemas comuns</a></nav>
<div class="guide-body" markdown="1">

# Camadas

Sobreposições, textos e stickers ficam em **camadas** acima da trilha principal. Quanto mais alta a camada, mais à frente o item aparece na imagem.

<img class="shot" src="{{ '/assets/shots/layers-pt.png' | relative_url }}" alt="layers">

- **Segure e arraste para cima ou para baixo** para mudar de camada.
- Durante o arraste, a linha de destino é destacada, e uma barra no topo ou na base mostra que será criada uma camada nova ali. A linha certa vem da posição real do dedo, mesmo com linhas de alturas diferentes.
- Se o item já é o único da camada mais alta (ou mais baixa), um aviso explica que não dá para ir além.
- Ou use o menu **Camada** (**Camada acima** / **Camada abaixo**), fixo à direita da barra de ferramentas ao lado de **Excluir**.
- Itens que se sobrepõem no tempo nunca ficam na mesma camada: o app abre uma camada nova quando preciso.

<video controls muted loop playsinline preload="metadata" src="{{ '/assets/video/layers.mp4' | relative_url }}" title="Mudar de camada arrastando"></video>

### Mexer na imagem

Com um item selecionado, **arraste** a imagem para mover, **pince** para mudar o tamanho e **gire** com dois dedos. A imagem encaixa no centro e nos ângulos retos. Tocar na imagem seleciona o item que está sob o dedo.

<video controls muted loop playsinline preload="metadata" src="{{ '/assets/video/preview.mp4' | relative_url }}" title="Mover, pinçar e girar na imagem"></video>

O **losango** cria um keyframe no ponto de reprodução: mova, redimensione ou mude a opacidade em outro ponto e o item é animado entre eles. Com o cursor sobre um keyframe, o painel **Transformar** mostra a **Suavização** do trecho que começa nele: Suave, Linear, Acelera, Desacelera ou Salto (sem transição).

**Seguir objeto** (painel Transformar, em clipes de vídeo) pede que você toque, na imagem, no objeto a seguir (o acompanhamento vai do cursor até o fim do clipe; para cobrir tudo, ponha o cursor no início). Uma barra de progresso mostra o andamento e dá para cancelar. O reconhecimento de imagem do aparelho acompanha o objeto, respeita curvas de velocidade, e cria keyframes de posição que o mantêm no centro do quadro. O vídeo é ampliado para preencher o quadro, para não aparecerem bordas vazias; funciona bem também como reenquadramento automático de um vídeo horizontal em um quadro vertical. Dá para ajustar os keyframes depois.

Os gestos na imagem só agem sobre o item selecionado **enquanto o cursor está dentro dele**; fora do item, o losango e os gestos ficam desativados.


</div>
