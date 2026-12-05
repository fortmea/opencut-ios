---
layout: default
title: "Cortar e ajustar"
lang: pt-BR
layout_class: guide-layout
permalink: /guide/edit/
en_url: /en/guide/edit/
---

<nav class="side"><a href="{{ '/guide/install/' | relative_url }}">Instalar</a><a href="{{ '/guide/start/' | relative_url }}">Primeiros passos</a><a href="{{ '/guide/timeline/' | relative_url }}">Linha do tempo</a><a href="{{ '/guide/layers/' | relative_url }}">Camadas</a><a href="{{ '/guide/edit/' | relative_url }}" class="on">Cortar e ajustar</a><a href="{{ '/guide/text/' | relative_url }}">Texto e legendas</a><a href="{{ '/guide/audio/' | relative_url }}">Áudio</a><a href="{{ '/guide/looks/' | relative_url }}">Filtros, efeitos e transições</a><a href="{{ '/guide/export/' | relative_url }}">Exportar</a><a href="{{ '/guide/keys/' | relative_url }}">Atalhos e iPad</a><a href="{{ '/guide/troubleshooting/' | relative_url }}">Problemas comuns</a></nav>
<div class="guide-body" markdown="1">

# Cortar e ajustar

Com um clipe selecionado, a barra de ferramentas mostra tudo o que dá para fazer com ele.

| Ferramenta | O que faz |
|---|---|
| Dividir | Corta o clipe no ponto de reprodução |
| Cortar início / Cortar fim | Apaga o que vem antes / depois do ponto de reprodução (clipes, sobreposições, textos e áudio) |
| Velocidade | 0,1x a 10x mantendo o tom, e curvas como Herói e Salto |
| Volume | Volume e silenciar |
| Animação | Entrada e saída |
| Filtros, Ajustar, Efeitos | Aparência do clipe |
| Transformar, Recortar | Posição, escala, rotação, opacidade, recorte, giro, espelho |
| Mistura | Modos de mistura (só sobreposições) |
| Máscara | Círculo, retângulo, linear e espelho, com suavização |
| Chroma key, Remover fundo | Tira uma cor ou a pessoa do fundo |
| Estabilizar, Congelar, Inverter | Leva alguns segundos em clipes longos |
| Extrair áudio | Separa o som do vídeo |
| Substituir | Troca a mídia mantendo o lugar e os ajustes |
| Copiar, Duplicar, Excluir | Funcionam em qualquer item |
| Excluir e fechar espaço | Só na trilha principal: apaga o clipe e puxa para trás tudo o que vem depois (clipes, sobreposições, textos, áudio e marcadores). **Excluir** simples deixa o espaço como está |
| Inserir vazio | Põe um trecho vazio de 1 s na trilha principal, no ponto de reprodução; ele mostra o fundo da tela, pode ser aparado e dividido como um clipe |

<img class="shot" src="{{ '/assets/shots/panel-speed-pt.png' | relative_url }}" alt="panel-speed">

### Cortar silêncios

**Silêncios** (barra de ferramentas sem seleção) analisa **no aparelho** o som dos clipes de vídeo da trilha principal e propõe trechos para cortar:

- **Silêncios**: onde o som fica abaixo do limite (em dB) por pelo menos o **Silêncio mínimo**; a **Margem** deixa um pouco de silêncio de cada lado para a fala não ficar cortada.
- **Palavras de preenchimento** (opcional): usa o reconhecimento de fala do aparelho e procura as palavras da lista, que você pode editar (português: é, ãh, hum, tipo, né; inglês: um, uh, like, you know). Palavras que também têm sentido, como "tipo" ou "like", chegam desmarcadas.

Revise a lista (tocar num trecho leva o ponto de reprodução até ele), desmarque o que quer manter e toque em **Cortar**. Os clipes são divididos e os trechos saem como em **Excluir e fechar espaço**: o que vem depois (sobreposições, textos, áudio e marcadores) é puxado para trás, e as legendas que ficavam só dentro de um trecho cortado são apagadas. Tudo vira **um único passo de desfazer**. Fotos, vazios, grupos e clipes sem som (ou silenciados) não são cortados.

### Copiar e colar

**Copiar** guarda o item e **Colar** (barra de ferramentas sem seleção) o coloca no ponto de reprodução. Funciona **entre projetos**: a mídia é copiada junto.

### Seleção múltipla

**Selecionar** abre a seleção múltipla. Toque nos clipes para marcá-los e aplique uma ação a todos: velocidade, silenciar, copiar o visual de um para os outros, duplicar ou excluir.

<img class="shot" src="{{ '/assets/shots/multiselect-pt.png' | relative_url }}" alt="multiselect">


### Grupos de clipes

Agrupar junta dois ou mais clipes seguidos da trilha principal num só. Toque em **Selecionar**, marque os clipes e toque em **Agrupar**; o grupo tem o mesmo tamanho e continua no mesmo lugar.

| Ferramenta | O que faz |
|---|---|
| Agrupar | Junta os clipes marcados (seguidos, da trilha principal) num grupo |
| Abrir grupo | Mostra só os clipes de dentro; todas as ferramentas de clipe funcionam ali e Desfazer vale só para o que foi feito dentro |
| Sair do grupo | Volta ao projeto; tudo o que foi feito dentro vira um único passo de desfazer |
| Desagrupar | Devolve os clipes; o visual do próprio grupo (filtro, efeitos, animação, keyframes) é descartado |

Com o grupo selecionado, Filtros, Ajustar, Efeitos, Animação, Transformar, keyframes, Máscara, Volume e Transição valem para o grupo inteiro. Dividir, Cortar, Velocidade e Substituir não valem para o grupo fechado: abra-o para editar. Textos, sobreposições e áudio não entram no grupo, e não é possível agrupar dentro de um grupo.

</div>
