# Lote de testes no aparelho 1

Para o dono rodar num iPhone/iPad com iOS 26 depois de instalar o `OpenCut.ipa` (sideload). Cada passo
diz o resultado esperado; anote o número do passo que falhar e mande print ou o log do crash.

1. Abrir o app. **Esperado**: tela "OpenCut" com o botão Novo projeto.
2. Novo projeto → escolher 2 vídeos e 1 foto da galeria. **Esperado**: editor abre com 3 blocos na faixa
   principal, miniaturas aparecem em poucos segundos.
3. Tocar ▶. **Esperado**: toca do começo, o cursor anda, o som sai.
4. Rolar a linha do tempo com o dedo. **Esperado**: pausa e a prévia segue o dedo.
5. Pinçar a linha do tempo. **Esperado**: zoom muda.
6. Tocar no 1º clipe → Dividir com o cursor no meio. **Esperado**: dois blocos; desfazer volta a um.
7. Selecionar um clipe e arrastar a borda direita para a esquerda. **Esperado**: o clipe encurta.
8. Tocar no quadradinho entre dois clipes → Dissolver. **Esperado**: transição suave ao tocar.
9. Com um clipe selecionado: Velocidade 2x. **Esperado**: metade da duração, voz sem ficar aguda.
10. Filtros → Cinema; Ajustar → Brilho +; Efeitos → Tremor. **Esperado**: prévia muda na hora.
11. Sem seleção: Texto → digitar "Olá" → arrastar, pinçar e girar o texto na prévia. **Esperado**: segue o
    dedo, encaixa no centro com uma linha rosa.
12. Com o texto selecionado: ◇ no cursor em 1 s, mover o cursor para 3 s, arrastar o texto. **Esperado**:
    ao tocar, o texto desliza entre os dois pontos.
13. Stickers → 🔥. **Esperado**: sticker com pop.
14. Sobrepor → escolher um vídeo. **Esperado**: aparece menor no centro, sobre o vídeo principal.
15. Formato → 1:1; Fundo → 80%. **Esperado**: quadrado com fundo desfocado.
16. Áudio → Gravar narração (com fones) → gravar 5 s. **Esperado**: faixa "Narração" no cursor.
17. Legendas → Português → Gerar (precisa de fala no vídeo). **Esperado**: legendas na parte de baixo; ou
    mensagem clara se o modelo de fala do aparelho não estiver disponível.
18. Num clipe de vídeo: Congelar. **Esperado**: foto de 3 s entra no cursor. Inverter. **Esperado**: barra de
    progresso, depois o clipe toca ao contrário, sem som.
19. Exportar → 1080p · 30 → Exportar vídeo. **Esperado**: progresso até 100%, depois Salvar na galeria
    (pede permissão) e Compartilhar funcionam; o vídeo na galeria é igual à prévia.
20. Fechar o editor e reabrir o projeto. **Esperado**: tudo como estava.

Relatar também: fluidez da prévia (trava?), aquecimento e tempo do export do passo 19.
