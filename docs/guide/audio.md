---
layout: default
title: "Áudio"
lang: pt-BR
layout_class: guide-layout
permalink: /guide/audio/
en_url: /en/guide/audio/
---

<nav class="side"><a href="{{ '/guide/install/' | relative_url }}">Instalar</a><a href="{{ '/guide/start/' | relative_url }}">Primeiros passos</a><a href="{{ '/guide/timeline/' | relative_url }}">Linha do tempo</a><a href="{{ '/guide/layers/' | relative_url }}">Camadas</a><a href="{{ '/guide/edit/' | relative_url }}">Cortar e ajustar</a><a href="{{ '/guide/text/' | relative_url }}">Texto e legendas</a><a href="{{ '/guide/audio/' | relative_url }}" class="on">Áudio</a><a href="{{ '/guide/looks/' | relative_url }}">Filtros, efeitos e transições</a><a href="{{ '/guide/export/' | relative_url }}">Exportar</a><a href="{{ '/guide/keys/' | relative_url }}">Atalhos e iPad</a><a href="{{ '/guide/troubleshooting/' | relative_url }}">Problemas comuns</a></nav>
<div class="guide-body" markdown="1">

# Áudio

O menu **Áudio** da barra de ferramentas adiciona:

- **Música ou som** dos Arquivos;
- **Narração** gravada pelo microfone;
- **Texto para fala**, que vira um áudio na linha do tempo.

Com um áudio selecionado você muda volume e velocidade, aplica **efeitos de voz** e usa **Batidas** para detectar o ritmo; depois, os cortes dos clipes podem ser alinhados às batidas. **Extrair áudio** de um vídeo cria um áudio separado e silencia o clipe.

### Separar voz

**Separar voz** separa a voz da música (ou do resto do som) de um clipe de vídeo com som ou de um áudio. Ela usa o pacote opcional **Demucs** (veja *Modelos de IA* em [Primeiros passos]({{ '/guide/start/' | relative_url }})) e roda só no aparelho. Escolha **Voz e música** (padrão), **Só a voz** ou **Só a música** e toque em **Separar**; a barra de progresso tem **Cancelar**. As partes viram áudios novos, **Voz** e **Música**, no mesmo ponto da linha do tempo e com a mesma velocidade do original, cobrindo só o trecho usado; o som original é silenciado. Tudo vira um só passo de desfazer.

Usos: tirar a música de fundo de uma fala (fique só com a voz), fazer um karaokê (só a música) ou ajustar o volume de cada parte. Sons longos levam alguns minutos; o limite é de 20 minutos por vez. Sem o pacote instalado, o botão fica desligado e o painel diz onde instalá-lo.

Em uma **música**, ligue **Abaixar sob a voz** no painel de volume: ela diminui sozinha enquanto há fala e volta depois. **Abaixar sob** escolhe o gatilho: **Narração** (padrão: gravações de voz e textos para fala), **Fala** (narrações e a fala que o aparelho encontra no som dos clipes; na primeira vez ele analisa os clipes, e **Analisar de novo** refaz a análise depois de trocar ou adicionar clipes) ou **Todo o som** (também clipes com som e sobreposições). Projetos antigos que já usavam o abaixar ficam em **Todo o som**, para soar como antes. **Quanto abaixar** ajusta a redução.

**Fade na linha do tempo:** com um áudio selecionado e largo o bastante, duas bolinhas aparecem no alto do bloco, no fim da cunha escura do fade (com fade zero ficam um pouco para dentro das bordas, para não atrapalhar o ajuste das pontas). Arraste a da esquerda para o fade de entrada e a da direita para o de saída (até 5 s; os dois nunca passam da duração). É o mesmo ajuste dos controles **Aparecer gradualmente** e **Sumir gradualmente**, num único passo de desfazer.

A primeira gravação pede acesso ao microfone. Se você negou, ative em Ajustes > OpenCut ou importe um arquivo de áudio.

O som toca mesmo com o aparelho no modo silencioso, como em qualquer player de vídeo.


</div>
