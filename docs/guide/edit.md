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
| Velocidade | 0,1x a 10x mantendo o tom, curvas como Herói e Salto, e câmera lenta suave |
| Volume | Volume e silenciar |
| Animação | Entrada e saída |
| Filtros, Ajustar, Efeitos | Aparência do clipe |
| Transformar, Recortar | Posição, escala, rotação, opacidade, recorte, giro, espelho |
| Mistura | Modos de mistura (só sobreposições) |
| Máscara | Círculo, retângulo, linear e espelho, com suavização |
| Chroma key, Remover fundo | Tira uma cor ou a pessoa do fundo |
| Isolar | Recorta do fundo as pessoas ou qualquer objeto em destaque; toque na imagem para escolher quais objetos ficam |
| Rostos | Encontra os rostos do clipe e os desfoca ou pixela, seguindo cada um |
| Reenquadrar | Só na trilha principal: amplia o vídeo para preencher o formato do quadro e segue o assunto |
| Estabilizar, Congelar, Inverter | Leva alguns segundos em clipes longos |
| Extrair áudio | Separa o som do vídeo |
| Substituir | Troca a mídia mantendo o lugar e os ajustes |
| Copiar, Duplicar, Excluir | Funcionam em qualquer item |
| Excluir e fechar espaço | Só na trilha principal: apaga o clipe e puxa para trás tudo o que vem depois (clipes, sobreposições, textos, áudio e marcadores). **Excluir** simples deixa o espaço como está |
| Inserir vazio | Põe um trecho vazio de 1 s na trilha principal, no ponto de reprodução; ele mostra o fundo da tela, pode ser aparado e dividido como um clipe |

<img class="shot" src="{{ '/assets/shots/panel-speed-pt.png' | relative_url }}" alt="panel-speed">

### Câmera lenta suave

Ao desacelerar um vídeo, os quadros se repetem e o movimento fica travado. **Câmera lenta suave**, no painel **Velocidade** (clipes de vídeo da trilha principal ou sobreposições), cria **no aparelho** os quadros que faltam entre cada par de quadros originais, com o modelo de interpolação RIFE. Escolha **0.5x**, **0.25x** ou **0.125x** (2, 4 ou 8 vezes mais quadros).

O app grava um novo arquivo de vídeo (no máximo 1920 pixels no lado maior) e o coloca no lugar da mídia do clipe; a velocidade do clipe é dividida pelo mesmo fator. O som acompanha a velocidade sem mudar o tom, como em qualquer clipe desacelerado. Uma barra mostra o andamento e dá para cancelar; o resultado é **um único passo de desfazer**. A velocidade final não pode ficar abaixo de 0,1x, e a curva de velocidade continua valendo.

O modelo RIFE não vem com o app: é um **pacote de modelo** opcional. Baixe `RIFE.opencutmodel.zip` na página **Releases** do repositório, abra o arquivo no app Arquivos (ele vira a pasta `RIFE.opencutmodel`) e instale-a em **Ajustes → Modelos de IA**, na tela de projetos. Sem o pacote, os botões ficam desligados e o painel avisa onde instalar. Em clipes longos ou em 8×, o processamento pode levar alguns minutos.

### Recorte, rostos e reenquadrar

Estes recursos usam o reconhecimento de imagem do próprio aparelho; nada é enviado para a internet.

**Isolar** abre as opções de **Remover fundo**. Em **Pessoas**, o fundo atrás das pessoas some (como antes). Em **Objeto**, qualquer objeto em destaque fica, como um animal, um produto ou uma pessoa. Com vários objetos na imagem, toque em **Escolher na imagem** e toque nos objetos que devem ficar; tocar de novo perto de um ponto escolhido o desmarca, e **Concluir** fecha a escolha. **Todos** volta a manter todos os objetos. Se o objeto se mover, o app fica com o objeto mais perto do ponto escolhido.

**Rostos** (clipes de vídeo) procura os rostos do clipe inteiro e os segue. Escolha **Desfoque** ou **Pixels** e a **Intensidade**; cada rosto encontrado tem um botão para ligar ou desligar, e a seta leva o cursor até onde ele aparece. **Procurar de novo** refaz a busca (por exemplo, depois de aparar o clipe).

**Reenquadrar** (clipes de vídeo da trilha principal) serve quando o formato do clipe é diferente do quadro, como um vídeo horizontal num quadro 9:16. O app olha o vídeo inteiro (rostos primeiro, senão o que mais chama a atenção), amplia o clipe para preencher o quadro e cria keyframes de posição que acompanham o assunto com movimento suave. Uma barra mostra o andamento e dá para cancelar; o resultado é um único passo de desfazer, e os keyframes podem ser ajustados depois no painel Transformar.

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

### Edição automática

Tudo roda no próprio aparelho, sem internet.

- **Auto** (no painel **Ajustar**): olha alguns quadros do clipe e acerta brilho, contraste, exposição, temperatura, matiz, vibração, realces e sombras de uma vez, com os mesmos controles do painel. Nitidez, vinheta e esmaecer ficam como estavam. Depois é só mexer nos controles; **Desfazer** volta ao que era.
- **Destaques** (barra sem seleção): procura os melhores momentos dos vídeos da trilha principal (mudanças de cena, rostos, nitidez, movimento e, quando o aparelho oferece, a nota de estética do Vision) e monta um vídeo de **15, 30 ou 60 s** no lugar da trilha principal, na ordem original. Com as batidas de uma música marcadas, **Cortar nas batidas da música** faz cada corte cair na batida mais próxima. Textos, sobreposições e áudio ficam onde estão; fotos, vazios e grupos saem da trilha. **Desfazer** volta ao original.
- **Sons** (barra sem seleção): escuta o projeto e põe um **marcador com nome** (Risadas, Aplausos, Música, Fala) onde cada som começa. Os botões de marcador pulam entre eles e mostram o nome. **Apagar marcadores de sons** tira só esses.

</div>
