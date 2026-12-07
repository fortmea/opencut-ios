---
layout: default
title: "Problemas comuns"
lang: pt-BR
layout_class: guide-layout
permalink: /guide/troubleshooting/
en_url: /en/guide/troubleshooting/
---

<nav class="side"><a href="{{ '/guide/install/' | relative_url }}">Instalar</a><a href="{{ '/guide/start/' | relative_url }}">Primeiros passos</a><a href="{{ '/guide/timeline/' | relative_url }}">Linha do tempo</a><a href="{{ '/guide/layers/' | relative_url }}">Camadas</a><a href="{{ '/guide/edit/' | relative_url }}">Cortar e ajustar</a><a href="{{ '/guide/text/' | relative_url }}">Texto e legendas</a><a href="{{ '/guide/audio/' | relative_url }}">Áudio</a><a href="{{ '/guide/looks/' | relative_url }}">Filtros, efeitos e transições</a><a href="{{ '/guide/export/' | relative_url }}">Exportar</a><a href="{{ '/guide/keys/' | relative_url }}">Atalhos e iPad</a><a href="{{ '/guide/troubleshooting/' | relative_url }}" class="on">Problemas comuns</a></nav>
<div class="guide-body" markdown="1">

# Problemas comuns

**Não consigo selecionar arquivos em Arquivos.** Rodando dentro do LiveContainer, o seletor padrão falha; o OpenCut usa um seletor próprio que copia o arquivo. Use o botão **Arquivos** (ou **Música**).

**As legendas dizem que o idioma não está disponível.** O reconhecimento de fala é sempre no aparelho. Baixe o idioma em Ajustes > Geral > Teclado > Ditado, ou use um idioma que o aparelho já tenha.

**A prévia fica pesada com 4K.** O OpenCut cria uma cópia leve em segundo plano na primeira vez. Aguarde alguns segundos; a exportação continua usando o arquivo original.

**O aparelho esquenta ao exportar em 4K.** É normal: a exportação usa o processador e o codificador de vídeo por vários minutos. Prefira 1080p para vídeos longos.

**O microfone ou as legendas pedem permissão e eu neguei.** Ative em Ajustes > OpenCut (Microfone, Reconhecimento de Fala). Sem o microfone, você ainda pode importar uma gravação como arquivo de áudio. Antes de pedir uma permissão, o OpenCut salva o projeto.

**O projeto não abre ou parece ter voltado um passo.** A cada gravação o OpenCut guarda a versão anterior como cópia de segurança e a usa sozinho se o arquivo do projeto estiver danificado. Um projeto criado por uma versão mais nova do OpenCut não é aberto nem alterado.

**Quero começar de novo.** Exclua o projeto na biblioteca (segure o cartão). As mídias copiadas para ele são apagadas; os originais na galeria não mudam.

**Um projeto aparece como “Projeto que não abre”.** O arquivo do projeto está danificado (e a cópia de segurança também), ou sumiu. **Recuperar** refaz o projeto a partir das mídias que sobraram na pasta: elas viram clipes na trilha principal, em ordem de nome, e o arquivo danificado fica guardado ao lado. **Excluir** apaga a pasta e libera o espaço. Um projeto criado por uma versão mais nova do OpenCut só pode ser excluído; atualize o app para abri-lo.

**As legendas demoram ou travam.** Toque em **Cancelar** na tela de espera. Se o reconhecimento não responder, ele para sozinho depois de um tempo proporcional ao tamanho do projeto e o app avisa.

**A narração foi interrompida por uma ligação.** O trecho gravado até ali é mantido e entra como narração no ponto em que a gravação começou. Fechar o editor durante a gravação também guarda o que foi gravado.

**A exportação diz que não há espaço.** O app estima o tamanho do arquivo antes de começar. Libere espaço no aparelho ou escolha uma resolução menor. Se uma exportação falhar ou for cancelada, o arquivo incompleto é apagado.

**Algumas mídias não foram importadas.** Ao escolher da galeria, o app avisa quantos arquivos não puderam ser lidos (por exemplo, formatos que o iOS não entrega como vídeo ou foto). Se nenhum puder ser lido, o projeto não é criado. Tente importar pelo botão **Arquivos**.

**Exportar o projeto avisa que faltam arquivos.** Mídias que o projeto usa mas que não estão mais na pasta ficam de fora do pacote; o aviso diz quantas. O pacote temporário é apagado depois que a folha de compartilhamento fecha.


**O pacote de modelo não importa.** Escolha o arquivo `.zip` baixado (ou a pasta `.opencutmodel` já descompactada); o app explica o motivo quando o pacote não serve (arquivo danificado, formato mais novo, modelo diferente). Se o ZIP estiver danificado, baixe de novo e confira com o `.sha256` da página de versões.

**Separar voz demora ou esquenta o aparelho.** O Demucs processa o som em trechos de 7,8 s no aparelho; músicas longas levam alguns minutos. Toque em **Cancelar** se quiser parar: nada muda no projeto. Separe só o trecho que vai usar (corte o clipe antes).

**O assistente diz que o Apple Intelligence não está disponível.** Ele precisa de um aparelho compatível com o Apple Intelligence ativado em Ajustes; o app nunca usa um servidor no lugar.

</div>
