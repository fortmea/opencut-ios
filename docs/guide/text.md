---
layout: default
title: "Texto e legendas"
lang: pt-BR
layout_class: guide-layout
permalink: /guide/text/
en_url: /en/guide/text/
---

<nav class="side"><a href="{{ '/guide/install/' | relative_url }}">Instalar</a><a href="{{ '/guide/start/' | relative_url }}">Primeiros passos</a><a href="{{ '/guide/timeline/' | relative_url }}">Linha do tempo</a><a href="{{ '/guide/layers/' | relative_url }}">Camadas</a><a href="{{ '/guide/edit/' | relative_url }}">Cortar e ajustar</a><a href="{{ '/guide/text/' | relative_url }}" class="on">Texto e legendas</a><a href="{{ '/guide/audio/' | relative_url }}">Áudio</a><a href="{{ '/guide/looks/' | relative_url }}">Filtros, efeitos e transições</a><a href="{{ '/guide/export/' | relative_url }}">Exportar</a><a href="{{ '/guide/keys/' | relative_url }}">Atalhos e iPad</a><a href="{{ '/guide/troubleshooting/' | relative_url }}">Problemas comuns</a></nav>
<div class="guide-body" markdown="1">

# Texto e legendas

**Texto** adiciona um texto no ponto de reprodução. Toque em **Editar** para mudar o conteúdo, a fonte (18 opções), as cores, o contorno, o fundo, o neon e a sombra. **Stickers** são emojis que se comportam como texto.

<img class="shot" src="{{ '/assets/shots/panel-text-pt.png' | relative_url }}" alt="panel-text">

**Legendas** gera legendas automáticas com o reconhecimento de fala **do próprio aparelho**. Se o idioma não tiver modelo no aparelho, o app avisa e não usa a internet. Dá para editar cada legenda depois, como qualquer texto. No painel de legendas, **Exportar SRT** compartilha as legendas num arquivo `.srt` e **Importar SRT** troca as legendas atuais pelas de um arquivo `.srt`.

O painel mostra qual reconhecimento será usado para o idioma escolhido: o **modelo de fala novo do iOS** (tempos de palavra mais precisos) quando ele está instalado, ou o reconhecimento antigo do aparelho. Se o idioma tiver o modelo novo mas ele não estiver instalado, **Instalar modelo de fala do sistema** pede ao iOS para instalá-lo (quem baixa é o sistema; o app não usa a internet).

**Traduzir legendas** (no painel de legendas) traduz as legendas **no aparelho** com o Tradutor da Apple. Escolha o idioma e toque em **Substituir as legendas** (troca o texto de cada legenda, mantendo tempos, estilo e destaque palavra por palavra; **Desfazer** volta ao original) ou em **Exportar SRT traduzido** (gera um `.srt` traduzido sem mudar o projeto, por exemplo para enviar legendas em dois idiomas). Se faltar um idioma, o sistema pede para baixá-lo; se o par de idiomas não puder ser traduzido no aparelho, o app avisa.

**Modelos** (no painel de texto) aplicam de uma vez a fonte, as cores e as animações de entrada e saída: Título, Neon, Máquina de escrever, Faixa inferior, Impacto e Saltitante. **Salvar estilo** guarda o visual do texto selecionado como um modelo seu; segure um modelo seu para excluí-lo. As legendas automáticas têm **Destaque palavra por palavra** (estilo karaokê): as palavras mudam de cor no momento em que são faladas. A opção fica no painel de Legendas e, depois, no painel de texto de cada legenda. Se você editar o texto da legenda, o destaque para.


## Assistente

**Assistente** (na barra de ferramentas, sem nada selecionado) usa o modelo de linguagem **do próprio aparelho** (Apple Intelligence, em aparelhos compatíveis). Nada é enviado para a internet. Se o aparelho não for compatível, se o Apple Intelligence estiver desligado em Ajustes ou se o modelo ainda estiver sendo baixado pelo sistema, o painel avisa.

- **Peça uma edição** com suas palavras: "deixa tudo mais rápido", "põe as legendas em amarelo", "adiciona um marcador aqui". O assistente mostra a lista do que vai fazer e só muda o projeto quando você toca em **Aplicar**, num único passo de desfazer. Ele sabe mudar a velocidade, silenciar, o volume, a cor das legendas, o formato, o filtro e pôr um marcador; sem nada selecionado, age no clipe que está no ponto de reprodução.
- **A partir das legendas** (gere-as antes em **Legendas**):
  - **Título, descrição e hashtags** para copiar e colar na publicação.
  - **Revisar pontuação das legendas** corrige pontuação, maiúsculas e acentos sem mudar as palavras nem os tempos; você revê a lista antes de aplicar.
  - **Escolher os melhores momentos** sugere trechos que somam a duração escolhida (15 a 90 s). Se você confirmar com **Cortar o vídeo**, o resto da trilha principal e as legendas desses trechos são removidos e os espaços se fecham; textos, áudio e marcadores acompanham os trechos que ficam.

</div>
