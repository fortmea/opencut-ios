// Generated from one table with its English translations; edit text here and in Localizable.xcstrings.
import Foundation

struct HelpTopic: Identifiable {
    let id: String
    let symbol: String
    let title: String
    let body: String
}

struct TourPage: Identifiable {
    let id: String
    let symbol: String
    let title: String
    let body: String
}

enum HelpContent {
    static let topics: [HelpTopic] = [
        HelpTopic(id: "start", symbol: "play.rectangle", title: "Primeiros passos",
                  body: "Toque em Novo projeto e escolha vídeos e fotos da galeria, ou use Vazio e adicione depois pelo botão + da linha do tempo.\nTudo fica salvo automaticamente no aparelho. Nada é enviado para a internet.\nO botão Continuar, na biblioteca, abre o último projeto que você editou.\nSegurando um projeto, Salvar como modelo o guarda em Modelos, abaixo de Novo projeto; tocar num modelo começa um projeto novo a partir dele."),
        HelpTopic(id: "timeline", symbol: "timeline.selection", title: "Linha do tempo",
                  body: "Deslize a linha do tempo para mover o ponto de reprodução, que fica sempre no centro. Pince para dar zoom.\nToque num bloco para selecioná-lo; toque de novo para soltar. Arraste as bordas de um bloco selecionado para aparar.\nSegure e arraste um bloco para movê-lo no tempo ou reordenar os clipes da trilha principal.\nO botão Marcador põe uma bandeira na régua; use os botões de marcador anterior e próximo para pular entre elas.\nAo mover ou aparar blocos, as bordas são atraídas (ímã) para o ponto de reprodução, marcadores e bordas de outros itens; desligue em Ímã.\nA trilha principal fica sempre à vista; arraste a alça no canto da linha do tempo para mudar a altura. Ao arrastar um bloco até a borda, a linha do tempo rola sozinha, e um selo mostra o tempo.\nCom um áudio selecionado, arraste as bolinhas do alto do bloco para ajustar o fade de entrada e de saída."),
        HelpTopic(id: "layers", symbol: "square.3.layers.3d", title: "Camadas",
                  body: "Sobreposições, textos e stickers ficam em camadas acima da trilha principal. Quanto mais alta a camada, mais à frente ela aparece.\nSegure um bloco e arraste para cima ou para baixo para mudar de camada, ou use o menu Camada (fixo à direita da barra de ferramentas) para subir ou descer.\nItens que se sobrepõem no tempo nunca dividem a mesma camada."),
        HelpTopic(id: "preview", symbol: "hand.draw", title: "Mexer na imagem",
                  body: "Com um item selecionado, arraste a imagem para mover, pince para mudar o tamanho e gire com dois dedos. A imagem encaixa no centro e nos ângulos retos.\nToque na imagem para selecionar o item que está embaixo do dedo; tocar de novo no mesmo ponto escolhe o item que está atrás. Toque num lugar vazio para soltar a seleção.\nO losango cria um keyframe na posição do ponto de reprodução, para animar movimento, tamanho e opacidade. No painel Transformar, Suavização muda a curva do trecho que começa no keyframe (Suave, Linear, Acelera, Desacelera, Salto).\nOs gestos só agem enquanto o ponto de reprodução está dentro do item selecionado.\nNo painel Transformar, Seguir objeto pede um toque no objeto que você quer seguir (a partir do ponto de reprodução), mostra o progresso, pode ser cancelado, e cria keyframes que mantêm o objeto no centro do quadro."),
        HelpTopic(id: "edit", symbol: "scissors", title: "Cortar e ajustar",
                  body: "Dividir corta o clipe no ponto de reprodução. Duplicar, Copiar, Colar e Excluir funcionam em qualquer item; copiar e colar também vale entre projetos.\nVelocidade vai de 0,1x a 10x e tem curvas como Herói e Salto. Volume, Animação, Filtros, Ajustar, Efeitos, Recortar, Máscara, Chroma key e Remover fundo estão na barra de ferramentas.\nEstabilizar, Congelar e Inverter levam alguns segundos em clipes longos.\nExcluir e fechar espaço (trilha principal) apaga o clipe e puxa para trás tudo o que vem depois; Excluir simples deixa o espaço. Inserir vazio põe um trecho vazio na trilha principal.\nSelecionar abre a seleção múltipla, para aplicar uma ação a vários clipes de uma vez.\nCortar início e Cortar fim apagam o que vem antes ou depois do ponto de reprodução (⌘[ e ⌘]); valem também para sobreposições, textos e áudio."),
        HelpTopic(id: "groups", symbol: "rectangle.3.group", title: "Grupos de clipes",
                  body: "Agrupar junta dois ou mais clipes seguidos da trilha principal num só: toque em Selecionar, marque os clipes e toque em Agrupar. O grupo tem o mesmo tamanho e continua no mesmo lugar.\nCom o grupo selecionado, Filtros, Ajustar, Efeitos, Animação, Transformar, keyframes, Máscara, Volume e Transição valem para o grupo inteiro, como num clipe só.\nAbrir grupo mostra só os clipes de dentro, e todas as ferramentas de clipe funcionam ali; Desfazer vale só para o que você fez dentro do grupo. Sair do grupo volta ao projeto, e tudo o que foi feito dentro vira um único passo de desfazer.\nDesagrupar devolve os clipes (o visual do próprio grupo é descartado). Dividir, Cortar, Velocidade e Substituir não valem para o grupo fechado; abra-o para editar. Textos, sobreposições e áudio não entram no grupo."),
        HelpTopic(id: "text", symbol: "textformat", title: "Texto e legendas",
                  body: "Texto adiciona um texto no ponto de reprodução; toque em Editar para mudar o conteúdo, a fonte, as cores e o estilo. Stickers são emojis que se comportam como texto.\nLegendas cria legendas automáticas com o reconhecimento de fala do próprio aparelho. Se o idioma não tiver modelo no aparelho, o app avisa e não usa a internet. Exportar SRT compartilha as legendas num arquivo .srt; Importar SRT troca as legendas pelas de um arquivo .srt.\nModelos aplicam fonte, cores e animações de uma vez; Salvar estilo guarda o seu. Nas legendas, Destaque palavra por palavra muda a cor de cada palavra quando ela é falada."),
        HelpTopic(id: "audio", symbol: "music.note", title: "Áudio",
                  body: "No menu Áudio você adiciona música de Arquivos, grava uma narração ou transforma texto em fala.\nSelecione um áudio para mudar volume, velocidade, aplicar efeitos de voz ou marcar as batidas, que servem para alinhar os cortes ao ritmo.\nExtrair áudio separa o som de um clipe de vídeo.\nEm uma música, Abaixar sob a voz reduz o volume enquanto há fala; Abaixar sob escolhe Narração (narrações e texto para fala) ou Todo o som (também clipes com som e sobreposições); Quanto abaixar ajusta a redução."),
        HelpTopic(id: "looks", symbol: "sparkles", title: "Filtros, efeitos e transições",
                  body: "Filtros e Efeitos mostram uma miniatura do resultado. Toque num efeito de novo para tirá-lo; vários efeitos podem ser combinados.\nToque no marcador entre dois clipes para escolher uma transição e a duração dela.\nMistura combina uma sobreposição com o que está embaixo, como no modo Multiplicar.\nEm Filtros, Importar .cube adiciona ao projeto um look LUT de 1D ou 3D, que você aplica como qualquer filtro. Segure a miniatura de um look importado para excluí-lo."),
        HelpTopic(id: "auto", symbol: "wand.and.stars", title: "Edição automática",
                  body: "Em Ajustar, Auto olha alguns quadros do clipe e acerta brilho, contraste, exposição, temperatura, vibração, realces e sombras de uma vez; depois é só mexer nos controles. Desfazer volta ao que era.\nDestaques procura os melhores momentos dos vídeos da trilha principal (mudanças de cena, rostos, nitidez e movimento) e monta um vídeo de 15, 30 ou 60 s no lugar da trilha principal; com as batidas de uma música marcadas, os cortes caem no ritmo. Desfazer volta ao original.\nSons escuta o projeto e põe marcadores com nome onde há risadas, aplausos, música ou fala.\nNuma música com Abaixar sob a voz, Abaixar sob: Fala abaixa o volume onde o aparelho ouviu fala nos clipes e nas narrações.\nTudo roda no próprio aparelho."),
        HelpTopic(id: "export", symbol: "square.and.arrow.up", title: "Exportar",
                  body: "Exportar abre o painel de exportação. Escolha a resolução (480p a 4K) e os quadros por segundo, e toque em Exportar vídeo. Mantenha o app aberto até terminar.\nExportar só o áudio gera um arquivo .m4a.\nO arquivo fica também em Arquivos > No Meu iPhone > OpenCut > Exports, e você pode salvá-lo na galeria ou compartilhar.\nVídeos muito grandes usam uma cópia leve na prévia para ficarem fluidos, mas a exportação usa sempre o original.\nOs atalhos de resolução (Redes sociais, YouTube, Rápido…) ajustam resolução, quadros e codec de uma vez. Exportar GIF gera uma animação de 480 px com até 15 s do início, e Salvar quadro atual cria uma imagem PNG do ponto de reprodução para compartilhar ou salvar na galeria."),
        HelpTopic(id: "keys", symbol: "keyboard", title: "Atalhos e iPad",
                  body: "Com teclado: Espaço toca e pausa; ⌘Z e ⇧⌘Z desfazem e refazem; ⌘C, ⌘X e ⌘V copiam, recortam e colam; ⌘D duplica; ⌘B divide; ⌘M põe um marcador; Delete exclui; as setas andam um quadro e ⌘ com as setas pulam entre marcadores.\nArraste vídeos, fotos ou áudios do app Arquivos para o editor para adicioná-los à trilha principal."),
        HelpTopic(id: "safety", symbol: "lifepreserver", title: "Se algo der errado",
                  body: "Projeto que não abre: ele aparece na biblioteca com os botões Recuperar (refaz o projeto a partir das mídias que sobraram) e Excluir.\nLegendas: o botão Cancelar interrompe o reconhecimento; se demorar demais, ele para sozinho.\nNarração: se uma ligação ou outro app interromper a gravação, o trecho gravado é mantido; fechar o editor durante a gravação também guarda o que foi gravado.\nExportar: o app confere o espaço livre antes de começar e apaga o arquivo incompleto se a exportação falhar ou for cancelada.\nImportar: se algum arquivo não puder ser lido, o app avisa; se nenhum puder, o projeto não é criado."),
    ]

    static let tour: [TourPage] = [
        TourPage(id: "tour.1", symbol: "lock.shield", title: "Edição 100% no seu dispositivo", body: "Sem conta, sem servidor e sem enviar nada. Seus vídeos nunca saem do aparelho."),
        TourPage(id: "tour.2", symbol: "timeline.selection", title: "Monte na linha do tempo", body: "Deslize para mover o ponto de reprodução, pince para dar zoom e toque num bloco para editá-lo."),
        TourPage(id: "tour.3", symbol: "square.3.layers.3d", title: "Camadas e imagem", body: "Arraste um bloco para cima ou para baixo para mudar de camada. Mova, pince e gire direto na imagem."),
        TourPage(id: "tour.4", symbol: "square.and.arrow.up", title: "Exporte e compartilhe", body: "Escolha a resolução, exporte em MP4 e salve na galeria ou compartilhe. Há mais dicas no botão de ajuda."),
    ]
}
