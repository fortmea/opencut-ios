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

### Edição automática

Tudo roda no próprio aparelho, sem internet.

- **Auto** (no painel **Ajustar**): olha alguns quadros do clipe e acerta brilho, contraste, exposição, temperatura, matiz, vibração, realces e sombras de uma vez, com os mesmos controles do painel. Nitidez, vinheta e esmaecer ficam como estavam. Depois é só mexer nos controles; **Desfazer** volta ao que era.
- **Destaques** (barra sem seleção): procura os melhores momentos dos vídeos da trilha principal (mudanças de cena, rostos, nitidez, movimento e, quando o aparelho oferece, a nota de estética do Vision) e monta um vídeo de **15, 30 ou 60 s** no lugar da trilha principal, na ordem original. Com as batidas de uma música marcadas, **Cortar nas batidas da música** faz cada corte cair na batida mais próxima. Textos, sobreposições e áudio ficam onde estão; fotos, vazios e grupos saem da trilha. **Desfazer** volta ao original.
- **Sons** (barra sem seleção): escuta o projeto e põe um **marcador com nome** (Risadas, Aplausos, Música, Fala) onde cada som começa. Os botões de marcador pulam entre eles e mostram o nome. **Apagar marcadores de sons** tira só esses.

</div>
