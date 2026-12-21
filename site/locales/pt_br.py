"""Brazilian Portuguese (pt-BR) lite locale pack for Flipic Lens."""


def get_locale(SIZE: str, UPDATED: str, SHOTS: str, STORE_NAME: str = "") -> dict:
    store_former = f" (publicado inicialmente como {STORE_NAME})" if STORE_NAME else ""
    T = {
        "lang": "pt-BR",
        "home": "/pt-br/",
        "features": "Recursos",
        "guides": "Guias",
        "faq": "FAQ",
        "other": "English",
        "download": "Baixar grátis para Mac",
        "github_alt": (
            'ou baixe pelo <a href="{gh}/releases/latest">GitHub</a> ou na '
            '<a href="{store}">Mac App Store</a> (instalou por lá? '
            '<a href="{review}">deixe uma avaliação</a>)'
        ),
        "facts": [
            "Grátis e de código aberto",
            f"Download de cerca de {SIZE}",
            "macOS 12 ou posterior",
            "Apple Silicon e Intel",
            "Notarizado pela Apple",
            "Sem conta",
        ],
        "phone": (
            "O Flipic Lens é um app para Mac e não pode ser instalado no celular. "
            "Copie o endereço e abra no navegador do seu Mac."
        ),
        "phone_btn": "Copiar flipic.app",
        "phone_done": "Copiado. Cole no seu Mac.",
        "crumbs_home": "Flipic Lens",
        "crumbs_guides": "Guias",
        "updated": f"Atualizado em {UPDATED}",
        "cta": (
            "O Flipic Lens é um visualizador de fotos rápido, gratuito e de código aberto para Mac: "
            "dê um clique duplo em uma foto e navegue pela pasta inteira com as setas."
        ),
        "related": "Mais guias",
        "footer_credit": (
            "As fotos das capturas de tela vêm do Wikimedia Commons sob licença CC0: "
            "Santorini por Aidan Meyer e Anthony Delanoix, Lago Bled por Aleš Krivec, "
            "Hallstatt por Fineas Anton e Martin Horák, Islândia por Alexandre Godreau, "
            "Yosemite por John Salzarulo e Yangshuo por Manon Boyer."
        ),
        "footer_line": (
            f"Flipic Lens{store_former} é um visualizador de fotos e seletor RAW rápido, gratuito e de código aberto para macOS."
        ),
        "src": "Código-fonte",
        "feedback": "Enviar feedback",
        "releases": "Versões",
        "privacy": "Privacidade",
        "terms": "Termos",
        "og_locale": "pt_BR",
        "skip": "Pular para o conteúdo",
        "gh_label": "GitHub",
        "brew": "Ou pelo Homebrew:",
        "stage_label": "Demonstração em vídeo e capturas de tela",
        "tab_reel": "Tour de 1 minuto",
        "tab_deck": "Capturas de tela",
        "reel_meta": (
            "Tour de 1 minuto no macOS mostrando navegação com setas, 46+ formatos, "
            "EXIF, colagem, impressão em lote e seleção RAW"
        ),
        "video_name": "Tour de 1 minuto do Flipic Lens no Mac",
        "video_desc": (
            "Veja o Flipic Lens abrindo pastas de fotos, passando imagens com as setas, "
            "conferindo EXIF com a tecla I, ampliando sob o cursor e organizando arquivos no Mac."
        ),
        "updated_prefix": "Atualizado em ",
        "wm_tail": (
            " Tudo roda localmente no seu Mac — sem upload, sem conta e sem assinatura."
        ),
        "media_lang": "en",
        "lang_aria": "Selecionar idioma",
        "pro_path": "/pt-br/pro/",
        "guides_hub_path": "/pt-br/guides/",
        "changelog_path": "/en/changelog/",
        "all_guides_link": "Ver todos os 8 guias →",
        "legal_prefix": "/en",
        "app_features": [
            "Navegação instantânea com as teclas de seta na pasta inteira",
            "Mais de 46 formatos compatíveis (JPEG, HEIC, PNG, WebP, AVIF, PSD, GIF, TIFF e RAW)",
            "Painel de informações EXIF, IPTC e perfil de cor com a tecla I",
            "Cópia de texto (OCR) em fotos direto no Mac e molduras com dados EXIF",
            "Colagem de fotos em grade e modo livre com exportação em alta resolução",
            "Impressão em lote e folha de contato com várias fotos na mesma página",
            "Zoom a 100%, comparação lado a lado e camadas técnicas (histograma, zebra, focus peaking)",
            "Seleção RAW com estrelas (1–5), etiquetas de cor e gravação XMP para Lightroom",
        ],
    }

    HOME = {
        "title": "Flipic Lens: Visualizador de fotos rápido e grátis para Mac",
        "desc": (
            "Visualizador de fotos rápido e grátis para Mac: setas, 46+ formatos, "
            "EXIF (I), copiar texto, colagem, impressão em lote e seleção RAW para Lightroom."
        ),
        "eyebrow": "Grátis · Código aberto · macOS 12+ · Apple Silicon e Intel",
        "h1": "O visualizador de fotos que o Mac deveria trazer de fábrica.",
        "lede": (
            "Dê um clique duplo em qualquer foto e passe para a próxima com as setas. "
            "Abra mais de 46 formatos, confira dados EXIF com I, copie texto da imagem, "
            "monte colagens, imprima várias fotos em uma folha e selecione RAWs para o Lightroom — "
            "tudo sem importar nada para uma biblioteca."
        ),
        "deck_hint": "Use as setas para ver as telas",
        "deck_alt": "Capturas de tela do Flipic Lens no macOS",
        "prev": "Anterior",
        "next": "Próxima",
        "features": [
            [
                "filmstrip.webp",
                "Tira de miniaturas inferior e navegação por setas no Flipic Lens",
                "Passe todas as fotos da pasta com as setas",
                (
                    "<p>Dê um clique duplo em qualquer foto e aperte <kbd>→</kbd> para ir à próxima "
                    "ou <kbd>←</kbd> para voltar. Clique em <kbd>⇅</kbd> no canto superior direito "
                    "(ou clique direito › Ordenar por) para alternar entre Igual ao Finder, Nome, "
                    "Data de captura, Data de adição, Tamanho ou Avaliação. Role a tira inferior "
                    "com o trackpad ou use os botões laterais do mouse.</p>"
                    "<p>As próximas fotos são preparadas em segundo plano, e miniaturas de HDs externos "
                    "e cartões SD em exFAT ficam em cache no SSD do seu Mac para navegação ágil. "
                    "Aperte <kbd>Espaço</kbd> para ajustar a janela à proporção exata da foto.</p>"
                ),
            ],
            [
                "zoom.webp",
                "Zoom de 100% sob o ponteiro no Flipic Lens para checar nitidez",
                "Zoom de 100% exatamente onde está o cursor",
                (
                    "<p>Aponte para os olhos ou para o detalhe que precisa estar nítido e segure "
                    "<kbd>0</kbd> para ampliar em 100% naquele ponto. Solte para voltar à foto inteira. "
                    "O gesto de pinça e a roda do mouse também fazem zoom direto sobre o ponteiro.</p>"
                    "<p>Ficou em dúvida entre duas fotos de uma sequência? Aperte <kbd>C</kbd> para "
                    "colocar duas lado a lado (<kbd>⇧C</kbd> para quatro): o zoom e o enquadramento "
                    "ficam sincronizados para você comparar o mesmo detalhe.</p>"
                ),
            ],
            [
                "inspect-suite-en.webp",
                "Histograma RGB, zebras, focus peaking e ponto AF no Flipic Lens",
                "Inspeção técnica completa, grátis para todos",
                (
                    "<p>Faça uma checagem rápida antes de editar: aperte <kbd>H</kbd> para o "
                    "histograma RGB e de luminância em tempo real (com percentual de áreas estouradas), "
                    "<kbd>J</kbd> para zebras em vermelho (altas luzes) e azul (sombras), "
                    "<kbd>K</kbd> para focus peaking em ciano e <kbd>A</kbd> para mostrar o ponto "
                    "de foco AF registrado pela câmera.</p>"
                    "<p>Lê metadados AF de EXIF SubjectArea, XMP MWG-RS e MakerNotes da Sony e Fujifilm, "
                    "mantendo tudo alinhado mesmo ao girar a foto em 90°. As quatro camadas são "
                    "totalmente gratuitas.</p>"
                ),
            ],
            [
                "settings-en.webp",
                "Avaliação por estrelas, etiquetas de cor e exportação XMP no Flipic Lens",
                "Estrelas, etiquetas e compatibilidade com Lightroom",
                (
                    "<p>Aperte de <kbd>1</kbd> a <kbd>5</kbd> para dar estrelas (aperte o mesmo "
                    "número de novo para remover), de <kbd>6</kbd> a <kbd>9</kbd> para etiquetas "
                    "vermelha, amarela, verde ou azul, e <kbd>P</kbd> para marcar as escolhidas. "
                    "Tudo é gravado em XMP padrão (incluindo <code>xmp:Label</code>), lido pelo "
                    "Lightroom, Bridge e Capture One; em JPEG e HEIC não há recompressão, e em RAW "
                    "os dados vão para um arquivo sidecar <code>.xmp</code>.</p>"
                    "<p>Ao terminar, <kbd>⇧P</kbd> mostra só as selecionadas (ou filtre por nota mínima) "
                    "e com <kbd>⇧⌘E</kbd> você copia todas para outra pasta. Todos os atalhos podem "
                    "ser personalizados em Ajustes.</p>"
                ),
            ],
            [
                "cleanup-en.webp",
                "Modo limpeza agrupando sequências, duplicatas, olhos fechados e fotos tremidas",
                "Limpe sequências e duplicatas sem medo",
                (
                    "<p>Depois de uma viagem ou evento, aperte <kbd>⇧⌘K</kbd> para abrir o Modo limpeza. "
                    "O Flipic Lens analisa a pasta no próprio Mac e agrupa rajadas parecidas, "
                    "duplicatas exatas, olhos fechados e fotos borradas, destacando a mais nítida "
                    "de cada grupo.</p>"
                    "<p>Você decide o que fica e o que sai. Nada é apagado antes de clicar em "
                    "Mover para o Lixo, e <kbd>⌘Z</kbd> desfaz na hora. Pares RAW + JPG com o mesmo "
                    "nome são tratados juntos.</p>"
                ),
            ],
            [
                "exif.webp",
                "Painel lateral de EXIF, câmera, lente e mapa opcional no Flipic Lens",
                "EXIF completo quando você precisa, limpo no resto do tempo",
                (
                    "<p>Por padrão, a janela mostra apenas a foto. Aperte <kbd>I</kbd> para abrir "
                    "o painel à direita com câmera, lente, velocidade, abertura, ISO, data de captura, "
                    "legendas IPTC e perfil de cor — a imagem desliza para o lado e não fica coberta. "
                    "Aperte <kbd>Esc</kbd> para fechar.</p>"
                    "<p>Fotos com GPS trazem um minimapa que só carrega ao clicar em Mostrar mapa. "
                    "E fotos HDR do iPhone são exibidas em HDR real em telas compatíveis.</p>"
                ),
            ],
            [
                "exif-frame-en.webp",
                "Moldura com dados EXIF da câmera e lente pronta para compartilhar",
                "Moldura EXIF pronta para redes e portfólio",
                (
                    "<p>Aperte <kbd>⇧B</kbd> para adicionar uma moldura elegante à foto e marque "
                    "Dados EXIF para exibir automaticamente câmera, lente, distância focal, abertura, "
                    "velocidade, ISO e data na borda inferior.</p>"
                    "<p>Escolha margens uniformes ou proporções prontas como 4:5, 1:1 e 16:9 com "
                    "fundo branco, preto, desfocado ou personalizado — o contraste do texto se ajusta "
                    "sozinho. Funciona ao salvar, em Exportar como (⌘S) e na Conversão em lote, de graça.</p>"
                ),
            ],
        ],
        "film_feature": [
            "film-en.webp",
            "Simulação de filme analógico no Flipic Lens",
            "Estilos de filme clássico e LUTs 3D .cube",
            (
                "<p>Dê às suas fotos a estética de filme analógico em um clique — sem abrir um "
                "editor pesado. A versão gratuita já inclui dois estilos prontos para usar, com "
                "pré-visualização instantânea em tempo real e exportação sem destruir o arquivo original.</p>"
                "<p>No Pro, você libera mais oito estilos de filme calibrados e suporte a LUTs 3D "
                "<code>.cube</code> personalizadas para aplicar seu visual em lotes inteiros.</p>"
            ),
        ],
        "wm_feature": [
            "wm-editor-en.webp",
            "Editor de marca d’água em lote e texto no Flipic Lens",
            "Marca d’água, colagem e impressão em lote",
            (
                "<p>Além de visualizar fotos, o Flipic Lens resolve tarefas do dia a dia sem "
                "precisar abrir Photoshop ou Canva: adicione marca d’água de texto ou logo em lote, "
                "monte colagens em grade ou modo livre em alta resolução e organize várias fotos "
                "em uma única folha para imprimir ou salvar como PDF.</p>"
                "<p>Tudo roda 100% offline no seu Mac, mantendo a privacidade dos seus arquivos.</p>"
            ),
        ],
        "more_title": "Tudo mais que já vem grátis",
        "more": [
            ["46+ formatos", "JPEG, HEIC, PNG, GIF, WebP, AVIF, TIFF, PSD, ICO, ICNS, BMP, SVG e RAWs de câmera."],
            ["Copiar texto (OCR)", "Selecione e copie texto de capturas de tela, placas e documentos direto na foto."],
            ["Colagem de fotos", "Crie colagens em grade ou modo livre com margens, cores de fundo e exportação em alta."],
            ["Impressão em lote", "Organize várias fotos na mesma página como folha de contato ou envie para PDF."],
            ["Moldura EXIF", "Exporte fotos com borda limpa e dados de câmera, lente, abertura, velocidade e ISO."],
            ["Pares RAW + JPG", "Gerencia arquivos com o mesmo nome juntos ao avaliar, filtrar ou mover para o Lixo."],
            ["Comparação lado a lado", "Veja 2 fotos (C) ou 4 fotos (⇧C) sincronizadas com zoom e movimento espelhados."],
            ["Histograma e zebras", "RGB, luminância, zebras de exposição e focus peaking com um atalho."],
            ["Ponto de foco AF", "Mostra o ponto de foco gravado por câmeras compatíveis, alinhado após rotação."],
            ["Estrelas e etiquetas", "Notas 1–5, etiquetas coloridas 6–9 e bandeira P gravadas em XMP padrão."],
            ["Filtros rápidos", "Filtre por selecionadas, nota mínima, cor, formato ou pesquisa no nome."],
            ["Sem importação", "Aponte para qualquer pasta, cartão SD ou HD externo — zero catálogo para manter."],
            ["Cache inteligente", "Pré-carrega fotos vizinhas e acelera pastas grandes em discos externos exFAT."],
            ["Modo apresentação", "Passe fotos em tela cheia com intervalo ajustável e atalhos simples."],
            ["Giro sem perda", "Gire fotos rapidamente ou ajuste orientação sem perder qualidade de imagem."],
            ["Recorte e conversão", "Converta formatos, redimensione e renomeie lotes direto do visualizador."],
            ["Marca d’água em lote", "Aplique texto ou logo PNG com opacidade, posição e repetição em mosaico."],
            ["HDR nativo", "Exibe fotos HDR do iPhone com brilho real em telas MacBook Pro e monitores HDR."],
            ["Suporte a cores", "Gerenciamento ICC e Display P3 para cores fiéis na sua tela."],
            ["Mapa GPS opcional", "Só consulta o mapa quando você clica em Mostrar mapa — privacidade por padrão."],
            ["Atalhos editáveis", "Mapeie qualquer tecla ao seu fluxo nos Ajustes do app."],
            ["Código aberto", "Código auditável, sem telemetria oculta, sem anúncios e sem cadastro."],
            ["Rápido e leve", f"App nativo Swift/AppKit de cerca de {SIZE}, feito para Apple Silicon e Intel."],
            ["Desfazer seguro", "Mover para o Lixo e alterações de lote respeitam o ⌘Z nativo do macOS."],
            ["Visualizador padrão", "Defina no Finder › Obter Informações para abrir fotos sempre no Flipic Lens."],
        ],
        "vs_title": "Flipic Lens vs. Pré-Visualização do macOS",
        "vs_head": ["Recurso", "Pré-Visualização", "Flipic Lens"],
        "vs": [
            ["Passar fotos com setas", "Só se selecionar todas antes", "Automático em qualquer pasta"],
            ["Formatos RAW, WebP, AVIF, PSD", "Suporte parcial ou lento", "46+ formatos com pré-carregamento"],
            ["Zoom 100% sob o cursor", "Não possui atalho momentâneo", "Segure 0 e solte para voltar"],
            ["EXIF, IPTC e ponto AF", "Janela separada e básica", "Painel I sem cobrir a foto + moldura EXIF"],
            ["Estrelas, etiquetas e XMP", "Não grava XMP", "XMP padrão para Lightroom e Bridge"],
            ["Colagem e impressão em lote", "Fluxo manual demorado", "Ferramentas prontas e integradas"],
        ],
        "keys_title": "Atalhos essenciais",
        "keys": [
            ["← / →", "Foto anterior / próxima na pasta"],
            ["Espaço", "Ajustar janela à proporção da foto"],
            ["0 (segurar)", "Zoom de 100% sob o ponteiro do mouse"],
            ["I", "Abrir ou fechar painel EXIF / Info"],
            ["C / ⇧C", "Comparar 2 ou 4 fotos lado a lado"],
            ["H / J / K", "Histograma / Zebras / Focus peaking"],
            ["A", "Mostrar ponto de foco AF da câmera"],
            ["1 – 5", "Avaliar com 1 a 5 estrelas"],
            ["6 – 9", "Etiquetas de cor (vermelho a azul)"],
            ["P / ⇧P", "Marcar foto / Mostrar só marcadas"],
            ["⇧B", "Abrir moldura com dados EXIF"],
            ["⇧⌘K", "Abrir Modo limpeza (sequências e duplicatas)"],
            ["⌘S", "Exportar como…"],
            ["⇧⌘E", "Exportar ou copiar resultados filtrados"],
        ],
        "guides_title": "Guias práticos para Mac",
        "faq": [
            [
                "O Flipic Lens é realmente gratuito?",
                "Sim. Visualizar fotos, navegar com as setas, abrir 46+ formatos, conferir EXIF (I), copiar texto, montar colagens, imprimir várias fotos na mesma folha, molduras EXIF, estrelas/etiquetas XMP e camadas de inspeção técnica são totalmente gratuitos e sem prazo de validade.",
            ],
            [
                "Por que o Pré-Visualização do Mac não passa para a próxima foto com as setas?",
                "Por padrão, o Pré-Visualização abre apenas os arquivos que estavam selecionados no Finder. Com o Flipic Lens basta dar clique duplo em uma foto: a pasta inteira é aberta automaticamente e as setas ← e → funcionam na hora.",
            ],
            [
                "Ele funciona bem com arquivos RAW de câmera e Lightroom?",
                "Sim. Suporta os principais formatos RAW, trata pares RAW + JPG juntos e grava estrelas (1–5), etiquetas de cor e bandeiras em XMP padrão (sidecar .xmp para RAW), totalmente compatível com Lightroom Classic, Bridge e Capture One.",
            ],
            [
                "Minhas fotos são enviadas para a internet?",
                "Não. Toda a visualização, análise de nitidez, detecção de olhos fechados, cópia de texto (OCR), colagens e marca d’água acontecem localmente no seu Mac. O mapa GPS só é carregado se você clicar explicitamente em Mostrar mapa.",
            ],
            [
                "Funciona em Macs com chip M1/M2/M3/M4 e Intel?",
                "Sim. O aplicativo é universal (Apple Silicon e Intel), exige macOS 12 ou posterior e é notarizado pela Apple.",
            ],
            [
                "Como tornar o Flipic Lens o visualizador padrão no Mac?",
                "No Finder, clique com o botão direito em uma foto › Obter Informações › Abrir com › escolha Flipic Lens e clique em Alterar Todos. Repita para JPEG, PNG, HEIC ou WebP se desejar.",
            ],
            [
                "Consigo imprimir várias fotos na mesma folha?",
                "Sim. O Flipic Lens traz ferramenta dedicada de impressão em lote e folha de contato: escolha grade, margens, legenda com nome do arquivo e imprima direto ou exporte em PDF de alta qualidade.",
            ],
            [
                "Dá para criar colagens sem instalar outro programa?",
                "Sim. Use o Estúdio de Colagem integrado para montar grades automáticas ou composições livres, ajustar bordas e fundos e salvar o resultado em PNG ou JPEG.",
            ],
            [
                "Ele copia texto de capturas de tela e fotos?",
                "Sim. O reconhecimento de texto (OCR) nativo do macOS permite selecionar e copiar trechos de texto direto na imagem aberta, tudo offline.",
            ],
            [
                "Posso abrir fotos direto de um HD externo ou cartão SD?",
                "Sim. Não é necessário copiar para uma biblioteca. O Flipic Lens ainda mantém cache das miniaturas no SSD interno para que pastas grandes em cartões exFAT abram muito mais rápido nas próximas vezes.",
            ],
            [
                "Como funciona a comparação lado a lado?",
                "Aperte C para ver duas fotos lado a lado ou ⇧C para quatro. Quando você aproxima ou arrasta uma imagem, as outras acompanham exatamente na mesma posição.",
            ],
            [
                "O Modo limpeza apaga minhas fotos automaticamente?",
                "Nunca. Ele apenas agrupa duplicatas, sequências, olhos fechados e fotos tremidas e sugere a melhor de cada grupo. Nada sai do lugar até você clicar em Mover para o Lixo — e ⌘Z desfaz.",
            ],
            [
                "O código-fonte é realmente aberto?",
                "Sim. Você pode conferir o código e baixar versões diretamente no GitHub, ou instalar pelo Homebrew e pela Mac App Store.",
            ],
            [
                "Preciso de uma conta para usar?",
                "Não. Não existe cadastro, login obrigatório nem assinatura para os recursos gratuitos.",
            ],
        ],
        "wm_faq": [
            [
                "A marca d’água, a colagem e a impressão em lote têm limite na versão grátis?",
                "Não. Todas essas ferramentas estão liberadas na versão gratuita, sem adicionar marca d’água do Flipic Lens nos seus arquivos e sem limite artificial de resolução.",
            ],
        ],
        "end": (
            "Pronto para navegar pelas suas fotos no Mac sem travamentos e sem importar nada? "
            "Baixe o Flipic Lens grátis agora."
        ),
    }

    HOME_PRO = (
        "A versão gratuita já resolve tudo?",
        (
            "Sim. Visualização rápida, navegação com setas, 46+ formatos, EXIF (I), OCR, colagens, "
            "impressão em lote, molduras EXIF, camadas de inspeção técnica e gravação XMP são "
            "grátis para sempre. Se você seleciona centenas ou milhares de fotos por trabalho, "
            "o Pro adiciona a Mesa de Trabalho de 5 visualizações (comparação de 2 a 9 fotos com "
            "cartão de informações acoplado), zoom direto nos olhos, busca inteligente por conteúdo "
            "e texto, filtro pela lista do cliente, LUTs 3D .cube e mais estilos de filme — em pagamento único."
        ),
        "/pt-br/pro/",
        "Ver o que o Pro adiciona",
    )

    WAITLIST = {
        "h": "Quer receber avisos sobre novidades?",
        "p": "Deixe seu e-mail para saber de grandes atualizações e lançamentos do Flipic Lens. Sem spam.",
        "label": "Seu e-mail",
        "ph": "voce@exemplo.com",
        "btn": "Me avisar",
        "link": "Cancelar a qualquer momento.",
        "sending": "Enviando…",
        "ok": "Pronto! Você entrou na lista.",
        "invalid": "Digite um endereço de e-mail válido.",
        "error": "Não foi possível enviar agora. Tente novamente.",
        "busy": "Muitas tentativas. Aguarde um instante.",
        "nojs": "Ative o JavaScript para se inscrever na lista.",
    }

    VOICES = {"title": "", "note": "", "items": []}

    PRO = {
        "path": "/pt-br/pro/",
        "title": "Flipic Lens Pro: Mesa de trabalho e seleção RAW acelerada",
        "desc": (
            "Conheça o Flipic Lens Pro: comparação de 2 a 9 fotos, zoom nos olhos, "
            "busca por cena e texto, LUTs 3D .cube e pagamento único sem assinatura."
        ),
        "eyebrow": "Flipic Lens Pro · Pagamento único · Sem assinatura",
        "h1": "Mais velocidade para quem seleciona centenas de fotos por dia.",
        "lede": (
            "O visualizador gratuito já entrega tudo para o uso diário. "
            "O Pro foi feito para fotógrafos, editores e criadores que precisam revisar "
            "ensaios inteiros em minutos — com um único pagamento."
        ),
        "try": "Baixar grátis e testar o Pro",
        "hero_alt": "Mesa de trabalho do Flipic Lens Pro com múltiplas fotos em análise",
        "honest_title": "O que continuou grátis",
        "honest": [
            (
                "Não trancamos o básico atrás de paywall. Navegação com setas, 46+ formatos, "
                "painel EXIF (I), OCR, colagens, impressão em lote, molduras EXIF, camadas "
                "técnicas (histograma, zebra, focus peaking, ponto AF) e gravação XMP seguem "
                "100% gratuitos."
            ),
            (
                "O Pro foca em fluxos de alto volume: comparar até 9 fotos de uma vez, "
                "encontrar rostos e texto em pastas enormes e aplicar predefinições de cor "
                "avançadas em lote."
            ),
        ],
        "skip_title": "Talvez você não precise do Pro se…",
        "skip": [
            "Você só quer substituir o Pré-Visualização para passar fotos com as setas.",
            "Você abre pastas pequenas, monta colagens e imprime folhas de contato de vez em quando.",
            "Você já faz toda a catalogação e edição avançada em outro software.",
        ],
        "workbench": {
            "h": "Mesa de trabalho: 5 modos e cartão de Info acoplado",
            "body": (
                "<p>Alterne sem esforço entre visualização individual, grade, tira lateral, "
                "comparação e revisão rápida, mantendo o cartão de dados da câmera sempre visível "
                "ao lado da imagem.</p>"
            ),
            "img": "pro-closed-eyes-en.webp",
            "alt": "Mesa de trabalho do Flipic Lens Pro destacando detecção de olhos fechados",
        },
        "compare": {
            "h": "Compare de 2 a 9 fotos lado a lado",
            "body": (
                "<p>Na dúvida entre uma sequência longa de retratos? Coloque até 9 quadros na "
                "mesma tela com zoom e enquadramento sincronizados e descarte os menos nítidos "
                "com um toque.</p>"
            ),
            "img": "pro-compare-en.webp",
            "alt": "Comparação sincronizada de várias fotos no Flipic Lens Pro",
        },
        "eyes": {
            "h": "Zoom direto nos olhos",
            "body": (
                "<p>Aperte <kbd>E</kbd> e o Flipic Lens Pro amplia instantaneamente no rosto "
                "e nos olhos detectados, pulando de um rosto para outro em fotos de grupo "
                "para conferir foco em segundos.</p>"
            ),
            "shots": [
                ["pro-eyes-fit.webp", "Retrato inteiro ajustado à janela", "Foto completa"],
                ["pro-eyes-zoom.webp", "Após apertar E, zoom direto nos olhos", "Após apertar E"],
            ],
        },
        "search": {
            "h": "Busque fotos pelo que aparece na imagem",
            "body": (
                "<p>Digite termos como “praia”, “bolo”, “noiva” ou “cachorro” e filtre pastas "
                "inteiras localmente no seu Mac — sem enviar nenhuma foto para a nuvem.</p>"
            ),
            "img": "pro-search-en.webp",
            "alt": "Busca semântica offline de fotos no Flipic Lens Pro",
        },
        "text": {
            "h": "Busque fotos pelo texto dentro delas",
            "body": (
                "<p>Encontre rapidamente recibos, slides, placas ou capturas de tela digitando "
                "uma palavra que está escrita na própria foto.</p>"
            ),
            "img": "pro-text-en.webp",
            "alt": "Busca por texto OCR em pastas no Flipic Lens Pro",
        },
        "ba": {
            "h": "Comparação Antes e Depois",
            "body": (
                "<p>Deslize a barra divisória para comparar a foto original com o estilo de "
                "filme ou LUT aplicada antes de exportar o lote inteiro.</p>"
            ),
            "img": "pro-before-after-en.webp",
            "alt": "Comparador antes e depois com controle deslizante no Flipic Lens Pro",
        },
        "film": {
            "h": "Todos os 10 estilos de filme + LUTs 3D .cube",
            "body": (
                "<p>Além dos 2 estilos gratuitos, o Pro libera mais 8 simulações clássicas "
                "e importa suas próprias LUTs 3D no formato <code>.cube</code>.</p>"
            ),
            "img": "film-en.webp",
            "alt": "Estilos de filme analógico e LUTs 3D no Flipic Lens Pro",
        },
        "small_title": "Outros ganhos do Pro",
        "small": [
            ["Lista de seleção do cliente", "Cole os nomes de arquivo enviados pelo cliente e filtre tudo na hora."],
            ["Predefinições de exportação", "Salve receitas de tamanho, formato, moldura EXIF e marca d’água."],
            ["Lote acelerado", "Exporte dezenas de fotos aplicando filme ou LUT 3D em segundos."],
            ["Zoom em grupo", "Em fotos com várias pessoas, navegue rosto por rosto com atalho."],
            ["Detecção avançada", "Agrupamento ainda mais rápido em pastas grandes de eventos."],
            ["Atualizações inclusas", "Pagamento único sem mensalidade surpresa."],
            ["Funciona offline", "Licença ativada direto no app, sem nuvem obrigatória."],
            ["Mesmo app leve", "Nenhum aplicativo extra para instalar — tudo dentro do Flipic Lens."],
        ],
        "buy": "Comprar Flipic Lens Pro",
        "price_note": "Pagamento único · Sem assinatura · Ative no seu Mac",
        "trial": "Você pode baixar o Flipic Lens grátis e testar os recursos Pro antes de decidir.",
        "free_title": "Comparativo rápido: Grátis vs. Pro",
        "free_head": ["Recurso", "Grátis", "Pro"],
        "free_rows": [
            ["Navegação com setas na pasta", "Sim", "Sim"],
            ["46+ formatos (JPEG, HEIC, WebP, AVIF, PSD, RAW)", "Sim", "Sim"],
            ["Zoom 100% sob o cursor (segurar 0)", "Sim", "Sim"],
            ["Painel EXIF, IPTC e mapa opcional (I)", "Sim", "Sim"],
            ["Copiar texto da imagem (OCR)", "Sim", "Sim"],
            ["Colagem (grade e livre)", "Sim", "Sim"],
            ["Impressão em lote / folha de contato", "Sim", "Sim"],
            ["Moldura com dados EXIF (⇧B)", "Sim", "Sim"],
            ["Marca d’água em lote", "Sim", "Sim"],
            ["Histograma, zebras, focus peaking e ponto AF", "Sim", "Sim"],
            ["Estrelas (1–5), etiquetas e gravação XMP", "Sim", "Sim"],
            ["Modo limpeza (duplicatas e tremidas)", "Sim", "Sim"],
            ["Comparar 2 ou 4 fotos lado a lado", "Sim", "Sim"],
            ["Comparar até 9 fotos sincronizadas", "—", "Sim"],
            ["Mesa de trabalho de 5 modos", "—", "Sim"],
            ["Zoom direto nos olhos (tecla E)", "—", "Sim"],
            ["Busca offline por cena e texto", "—", "Sim"],
            ["Filtro pela lista de nomes do cliente", "—", "Sim"],
            ["10 estilos de filme + LUTs 3D .cube", "2 estilos", "Todos + LUTs"],
        ],
        "faq": [
            [
                "É assinatura mensal ou pagamento único?",
                "Pagamento único. Você não paga mensalidade para continuar usando o Flipic Lens Pro.",
            ],
            [
                "Se eu não comprar o Pro, o app para de funcionar?",
                "Não. Todos os recursos gratuitos continuam funcionando normalmente sem limite de tempo.",
            ],
            [
                "A busca por cena e texto envia minhas fotos para servidores?",
                "Não. Toda a indexação e busca acontecem localmente no seu Mac.",
            ],
            [
                "As LUTs 3D .cube funcionam em arquivos RAW?",
                "Sim. Você pode pré-visualizar a LUT sobre a foto aberta e exportar cópias em JPEG, PNG ou TIFF sem alterar o arquivo RAW original.",
            ],
            [
                "Posso usar a minha licença em mais de um Mac meu?",
                "Sim, você pode ativar a licença nos seus próprios Macs conforme os termos da licença.",
            ],
            [
                "Preciso criar conta para usar a versão gratuita?",
                "Não. Só baixe, arraste para Aplicativos e comece a usar.",
            ],
        ],
    }

    GUIDES_HUB = {
        "title": "Guias de fotos no Mac: setas, EXIF, colagem e impressão",
        "desc": (
            "Tutoriais práticos para Mac: passar fotos com setas no Pré-Visualização, "
            "ver dados EXIF, fazer colagens, imprimir várias fotos e escolher visualizador grátis."
        ),
        "h1": "Guias práticos para ver e organizar fotos no Mac",
        "lede": (
            "Passo a passo direto ao ponto para tarefas comuns no macOS — "
            "sem precisar assinar editores pesados."
        ),
        "categories": [
            (
                "Navegação rápida e metadados",
                [
                    "mac-preview-next-image",
                    "view-exif-data-photo-info-mac",
                    "copy-text-from-image-mac-offline",
                ],
            ),
            (
                "Colagem, lote e impressão",
                [
                    "mac-photo-collage-maker-grid-freeform",
                    "combine-photos-side-by-side-vertical-mac",
                    "batch-resize-compress-images-mac",
                    "print-multiple-photos-one-page-contact-sheet-mac",
                ],
            ),
            (
                "Comparativos",
                [
                    "open-source-image-viewers-mac",
                ],
            ),
        ],
    }

    GUIDES = [
        {
            "path": "/pt-br/guides/mac-preview-next-image/",
            "title": "Como passar para a próxima foto no Pré-Visualização do Mac",
            "short": "Próxima foto no Pré-Visualização do Mac",
            "desc": (
                "Por que as setas não mudam de foto no Pré-Visualização do macOS, "
                "3 soluções rápidas e como navegar a pasta inteira com clique duplo."
            ),
            "summary": "Resolva o maior incômodo de quem veio do Windows para o Mac ao ver fotos com as setas.",
            "title_suffix": False,
            "published": UPDATED,
            "updated": UPDATED,
            "howto": {
                "name": "Como passar fotos em sequência no Mac",
                "steps": [
                    "Selecione todas as fotos desejadas no Finder com ⌘A (ou use Visualização Rápida com Espaço).",
                    "Aperte ⌘O para abrir o grupo no Pré-Visualização e navegue com as setas ↓ e ↑.",
                    "Para não precisar selecionar toda vez, instale o Flipic Lens e dê clique duplo em apenas uma foto.",
                ],
            },
            "faq": [
                [
                    "Por que o Pré-Visualização só mostra uma foto?",
                    "Porque o macOS abre apenas os arquivos selecionados no momento no Finder. Se você clicou em uma única foto, não há próxima imagem carregada na barra lateral.",
                ],
                [
                    "Qual atalho do Pré-Visualização funciona melhor com as setas?",
                    "Quando várias fotos são abertas juntas, as setas ↑ e ↓ trocam de imagem na barra lateral de miniaturas.",
                ],
                [
                    "Existe uma alternativa grátis que funciona igual ao visualizador do Windows?",
                    "Sim. O Flipic Lens é gratuito e de código aberto: um clique duplo abre a pasta inteira e as setas ← e → funcionam na hora.",
                ],
            ],
            "body": (
                "<p>Quem chega do Windows costuma estranhar na primeira semana: você dá um clique duplo "
                "em uma foto no Finder, o <strong>Pré-Visualização</strong> abre a imagem, você aperta "
                "<kbd>→</kbd> e… nada acontece. Às vezes o Mac emite apenas um alerta sonoro.</p>"
                "<h2>Por que isso acontece no macOS?</h2>"
                "<p>O Pré-Visualização não varre a pasta automaticamente. Ele exibe somente os arquivos "
                "que foram selecionados quando você os abriu. Se selecionou uma foto, só existe uma foto "
                "na sessão.</p>"
                "<h2>Solução 1: usar Visualização Rápida (Quick Look)</h2>"
                "<ol>"
                "<li>Clique em uma foto no Finder.</li>"
                "<li>Aperte <kbd>Espaço</kbd>.</li>"
                "<li>Use as setas <kbd>←</kbd>, <kbd>→</kbd>, <kbd>↑</kbd> e <kbd>↓</kbd> para navegar.</li>"
                "</ol>"
                "<p>É rápido para dar uma olhada, mas não permite zoom sob o cursor, comparação lado a lado "
                "nem visualização completa de EXIF.</p>"
                "<h2>Solução 2: selecionar todas no Finder antes de abrir</h2>"
                "<ol>"
                "<li>Abra a pasta no Finder e aperte <kbd>⌘A</kbd>.</li>"
                "<li>Aperte <kbd>⌘O</kbd> para abrir todas no Pré-Visualização.</li>"
                "<li>Use <kbd>↓</kbd> e <kbd>↑</kbd> para alternar entre as miniaturas.</li>"
                "</ol>"
                "<p>O problema é que em pastas com centenas de fotos (ou arquivos RAW), esse método pode "
                "ficar lento e ainda exige repetir o passo toda vez.</p>"
                "<h2>Solução 3: abrir uma foto e navegar a pasta inteira</h2>"
                "<p>Com um visualizador dedicado como o <a href=\"/pt-br/\">Flipic Lens</a>, basta dar "
                "clique duplo em qualquer imagem. Ele mantém a mesma ordem do Finder, pré-carrega as "
                "próximas fotos e deixa você usar <kbd>←</kbd> e <kbd>→</kbd> imediatamente.</p>"
                "<ul>"
                "<li>Suporta mais de 46 formatos, incluindo JPEG, HEIC, WebP, AVIF, PSD e RAW.</li>"
                "<li>Aperte <kbd>I</kbd> para ver câmera, lente e abertura sem tampar a foto — "
                "veja também nosso guia sobre <a href=\"/pt-br/guides/view-exif-data-photo-info-mac/\">como ver dados EXIF no Mac</a>.</li>"
                "<li>Grátis, de código aberto e leve para o macOS.</li>"
                "</ul>"
                "<h2>Comparando outros visualizadores?</h2>"
                "<p>Se quiser avaliar opções antes de escolher, confira o comparativo de "
                "<a href=\"/pt-br/guides/open-source-image-viewers-mac/\">visualizadores de imagem de código aberto para Mac</a>.</p>"
            ),
        },
        {
            "path": "/pt-br/guides/view-exif-data-photo-info-mac/",
            "title": "Ver e remover dados EXIF e metadados no Mac (grátis)",
            "short": "Ver EXIF e metadados no Mac",
            "desc": (
                "Visualizador EXIF grátis offline no Mac: tecla I mostra câmera, lente, ISO, GPS e IPTC; "
                "⌘I busca nº de disparos e remova o GPS ao exportar."
            ),
            "summary": "Consulte metadados EXIF, IPTC e GPS no macOS, busque disparos e remova localização ao exportar.",
            "title_suffix": False,
            "published": UPDATED,
            "updated": UPDATED,
            "howto": {
                "name": "Como consultar dados EXIF de uma foto no Mac",
                "steps": [
                    "No Finder, clique com o botão direito na imagem e escolha Obter Informações (⌘I).",
                    "No Pré-Visualização, aperte ⌘I e abra a aba de informações (i) para ver EXIF e GPS.",
                    "No Flipic Lens, aperte apenas I para abrir o painel lateral completo sem cobrir a foto.",
                ],
            },
            "faq": [
                [
                    "O que fica guardado nos dados EXIF?",
                    "Normalmente modelo da câmera, lente, distância focal, abertura (f/), velocidade do obturador, ISO, data e hora de captura, orientação, perfil de cor e, quando ativado, coordenadas GPS.",
                ],
                [
                    "Como esconder ou conferir se a foto tem GPS antes de enviar?",
                    "Abra a foto com o Flipic Lens e aperte I. Se houver coordenadas, o campo GPS aparece claramente no painel e o mapa só carrega quando você clica em Mostrar mapa.",
                ],
                [
                    "Dá para colocar os dados EXIF em uma borda elegante para postar?",
                    "Sim. Aperte ⇧B no Flipic Lens, marque Dados EXIF e exporte a imagem pronta para Instagram ou portfólio — gratuitamente.",
                ],
            ],
            "body": (
                "<p>Quando você precisa descobrir qual lente foi usada em uma foto, confirmar a data "
                "original ou checar se existe localização GPS antes de compartilhar, os metadados "
                "<strong>EXIF</strong> respondem tudo em segundos.</p>"
                "<h2>1. No Finder (mais rápido, mais básico)</h2>"
                "<p>Selecione o arquivo e aperte <kbd>⌘I</kbd>. Expanda a seção <em>Mais Informações</em> "
                "para ver resolução, espaço de cor, modelo da câmera e, em alguns formatos, exposição.</p>"
                "<h2>2. No Pré-Visualização do macOS</h2>"
                "<p>Abra a foto, aperte <kbd>⌘I</kbd> e selecione o ícone <strong>i</strong>. "
                "Você pode alternar entre as abas Geral, Exif, TIFF e GPS. A limitação é que a janela "
                "flutuante costuma ficar em cima da imagem e não traz atalho de moldura nem prova de direitos autorais.</p>"
                "<h2>3. No Flipic Lens (painel completo com a tecla I)</h2>"
                "<p>No <a href=\"/pt-br/\">Flipic Lens</a>, aperte <kbd>I</kbd> e o painel aparece "
                "à direita enquanto a foto desliza para o lado, sem ficar escondida. Câmera, lente, "
                "velocidade, abertura, ISO, data, perfil ICC e legendas IPTC ficam legíveis de uma só vez.</p>"
                f"<figure><img src=\"{SHOTS}exif.webp\" alt=\"Painel lateral EXIF do Flipic Lens exibindo câmera, lente e exposição\" loading=\"lazy\" />"
                "<figcaption>Painel de informações aberto com a tecla I sem cobrir a foto.</figcaption></figure>"
                "<h3>Inspeção avançada e metadados profissionais</h3>"
                "<p>Para fotógrafos que conferem detalhes técnicos de RAWs e JPEGs, o app também reúne "
                "informações estendidas de exposição, perfil de cor e metadados organizados em cartões claros.</p>"
                f"<figure><img src=\"{SHOTS}pro-exif-en.webp\" alt=\"Cartão detalhado de metadados EXIF e perfil de cor\" loading=\"lazy\" />"
                "<figcaption>Leitura rápida de parâmetros técnicos e perfil de cor.</figcaption></figure>"
                "<h3>Direitos autorais e prova de autoria (IPTC/XMP)</h3>"
                "<p>Precisa verificar créditos do fotógrafo, aviso de copyright ou histórico de captura? "
                "Os campos IPTC e XMP aparecem junto aos metadados da câmera.</p>"
                f"<figure><img src=\"{SHOTS}copyright-proof-en.webp\" alt=\"Campos de copyright e metadados IPTC exibidos no visualizador\" loading=\"lazy\" />"
                "<figcaption>Campos de autoria e copyright fáceis de conferir antes de publicar.</figcaption></figure>"
                "<h3>Moldura com dados EXIF pronta para compartilhar</h3>"
                "<p>Em vez de digitar lente e ISO manualmente no editor, aperte <kbd>⇧B</kbd> e marque "
                "<strong>Dados EXIF</strong> para gerar uma borda limpa com câmera, lente, abertura, "
                "velocidade, ISO e data.</p>"
                f"<figure><img src=\"{SHOTS}exif-frame-en.webp\" alt=\"Foto com moldura branca exibindo dados EXIF na borda inferior\" loading=\"lazy\" />"
                "<figcaption>Moldura EXIF gerada automaticamente com contraste ajustado ao fundo.</figcaption></figure>"
                "<h2>Comparativo: onde ver EXIF no Mac</h2>"
                "<table>"
                "<thead><tr><th>Critério</th><th>Finder (⌘I)</th><th>Pré-Visualização (⌘I)</th><th>Flipic Lens (I)</th></tr></thead>"
                "<tbody>"
                "<tr><td>Velocidade ao trocar de foto</td><td>Manual por arquivo</td><td>Janela flutuante sobre a foto</td><td>Painel fixo ao lado da imagem</td></tr>"
                "<tr><td>Exposição completa (f/, ISO, lente)</td><td>Parcial</td><td>Sim</td><td>Sim, com resumo visual</td></tr>"
                "<tr><td>Mapa GPS sob demanda</td><td>Não</td><td>Aba separada</td><td>Só carrega ao clicar</td></tr>"
                "<tr><td>Moldura EXIF para redes</td><td>Não</td><td>Não</td><td>Sim, grátis (⇧B)</td></tr>"
                "<tr><td>Copyright / IPTC / XMP</td><td>Limitado</td><td>Básico</td><td>Completo e fácil de ler</td></tr>"
                "</tbody>"
                "</table>"
                "<p>Quer aproveitar também para imprimir várias fotos ou montar mosaicos? Veja como "
                "<a href=\"/pt-br/guides/print-multiple-photos-one-page-contact-sheet-mac/\">imprimir várias fotos na mesma folha</a> "
                "ou <a href=\"/pt-br/guides/mac-photo-collage-maker-grid-freeform/\">fazer colagens no Mac</a>.</p>"
            ),
        },
        {
            "path": "/pt-br/guides/mac-photo-collage-maker-grid-freeform/",
            "title": "Como fazer colagem de fotos no Mac (grade e livre)",
            "short": "Fazer colagem de fotos no Mac",
            "desc": (
                "Monte colagens de fotos em grade ou modo livre no Mac, ajuste bordas e fundos "
                "e exporte em alta resolução sem marca d’água e 100% offline."
            ),
            "summary": "Crie mosaicos e colagens em alta resolução direto no Mac, em modo grade ou composição livre.",
            "title_suffix": False,
            "published": UPDATED,
            "updated": UPDATED,
            "howto": {
                "name": "Como montar uma colagem de fotos no Mac",
                "steps": [
                    "Abra o Estúdio de Colagem no Flipic Lens e arraste as fotos da pasta.",
                    "Escolha entre layout em grade automática ou posicionamento livre.",
                    "Ajuste espaçamento, bordas arredondadas, proporção e cor de fundo.",
                    "Exporte o resultado em JPEG ou PNG em alta resolução — sem marca d’água.",
                ],
            },
            "faq": [
                [
                    "Preciso pagar ou criar conta para exportar a colagem?",
                    "Não. O Estúdio de Colagem está incluído gratuitamente no Flipic Lens e exporta sem marca d’água.",
                ],
                [
                    "Consigo criar colagem em formato 9:16 para Stories ou 4:5 para Instagram?",
                    "Sim. Escolha a proporção desejada e ajuste o espaçamento entre as fotos antes de salvar.",
                ],
                [
                    "As fotos saem do meu computador?",
                    "Não. Todo o processo acontece offline no seu Mac.",
                ],
            ],
            "body": (
                "<p>Para juntar várias fotos em uma única imagem — seja um resumo de viagem, "
                "um comparativo de antes e depois ou um mural para redes sociais — você não precisa "
                "fazer upload dos seus arquivos para sites cheios de anúncios nem abrir um editor pesado.</p>"
                "<h2>Grade automática ou modo livre?</h2>"
                "<ul>"
                "<li><strong>Grade automática:</strong> ideal quando você quer alinhamento perfeito "
                "em colunas e linhas, com margens e cantos iguais entre todas as fotos.</li>"
                "<li><strong>Modo livre:</strong> ideal para composições criativas estilo polaroid "
                "ou scrapbook, girando e sobrepondo imagens com total liberdade.</li>"
                "</ul>"
                f"<figure><img src=\"{SHOTS}collage-studio-en.webp\" width=\"1600\" height=\"1018\" "
                "alt=\"Estúdio de colagem do Flipic Lens no Mac com layout em grade e controles de margem\" loading=\"lazy\" />"
                "<figcaption>Estúdio de colagem integrado: arraste fotos, ajuste margens e exporte em alta.</figcaption></figure>"
                "<h2>Passo a passo rápido no Mac</h2>"
                "<ol>"
                "<li>Abra uma pasta no <a href=\"/pt-br/\">Flipic Lens</a> e acesse a ferramenta de colagem.</li>"
                "<li>Selecione as fotos que deseja combinar e escolha o layout (grade ou livre).</li>"
                "<li>Defina a proporção final (quadrado 1:1, retrato 4:5, paisagem 16:9 ou personalizado).</li>"
                "<li>Ajuste borda externa, espaço entre quadros e cor de fundo (branco, preto ou tom da foto).</li>"
                "<li>Exporte em JPEG ou PNG sem perda desnecessária de nitidez.</li>"
                "</ol>"
                "<h2>Dica extra: combine com moldura EXIF ou impressão</h2>"
                "<p>Se o objetivo for imprimir várias fotos organizadas no papel (em vez de um único "
                "arquivo de imagem para redes), confira o guia de "
                "<a href=\"/pt-br/guides/print-multiple-photos-one-page-contact-sheet-mac/\">impressão em lote e folha de contato no Mac</a>.</p>"
            ),
        },
        {
            "path": "/pt-br/guides/print-multiple-photos-one-page-contact-sheet-mac/",
            "title": "Como imprimir várias fotos na mesma folha no Mac",
            "short": "Imprimir várias fotos em uma folha",
            "desc": (
                "Organize várias fotos em uma página ou folha de contato no Mac, ajuste grade, "
                "margens e legendas e imprima direto ou salve em PDF de alta qualidade."
            ),
            "summary": "Aprenda a imprimir 2, 4, 6 ou mais fotos em uma única folha A4 ou Carta no macOS sem cortar detalhes.",
            "title_suffix": False,
            "published": UPDATED,
            "updated": UPDATED,
            "howto": {
                "name": "Como imprimir várias fotos em uma página no Mac",
                "steps": [
                    "Abra a pasta de imagens no Flipic Lens e abra a ferramenta de impressão em lote.",
                    "Escolha o tamanho do papel (A4, Carta, etc.) e a grade de linhas e colunas.",
                    "Ative legendas opcionais com nome do arquivo e ajuste o modo preencher ou ajustar.",
                    "Clique em Imprimir ou salve tudo como PDF pronto para a gráfica.",
                ],
            },
            "faq": [
                [
                    "Qual a diferença entre Ajustar e Preencher na grade?",
                    "Ajustar mantém a foto inteira visível sem cortar nenhuma borda. Preencher ocupa todo o retângulo da célula, podendo recortar as laterais.",
                ],
                [
                    "Consigo gerar um PDF para levar a uma gráfica?",
                    "Sim. Na janela de impressão do macOS ou pela própria exportação do Flipic Lens, salve como PDF mantendo resolução nítida.",
                ],
                [
                    "Dá para fazer isso direto no app Fotos da Apple?",
                    "O Fotos permite imprimir folhas de contato, mas exige importar as imagens para a biblioteca. O Flipic Lens trabalha direto sobre qualquer pasta do Mac ou cartão SD.",
                ],
            ],
            "body": (
                "<p>Imprimir uma foto por página desperdiça papel e tinta. Quando você precisa montar "
                "uma <strong>folha de contato</strong>, imprimir fotos 3×4 ou organizar um catálogo "
                "rápido, colocar várias imagens na mesma folha A4 é muito mais prático.</p>"
                "<h2>O jeito mais rápido sem importar nada</h2>"
                "<p>Em vez de copiar tudo para o app Fotos da Apple, use a ferramenta de impressão em lote "
                "do <a href=\"/pt-br/\">Flipic Lens</a> diretamente na pasta onde seus arquivos já estão.</p>"
                f"<figure><img src=\"{SHOTS}multi-print-en.webp\" width=\"2040\" height=\"1340\" "
                "alt=\"Tela de impressão em lote e folha de contato com várias fotos na mesma página no Flipic Lens\" loading=\"lazy\" />"
                "<figcaption>Pré-visualização em tempo real de várias fotos organizadas em uma página A4.</figcaption></figure>"
                "<h2>Passo a passo</h2>"
                "<ol>"
                "<li>Selecione as fotos desejadas (ou use o filtro da pasta no Flipic Lens).</li>"
                "<li>Abra a ferramenta de impressão em lote / folha de contato.</li>"
                "<li>Defina o número de colunas e linhas, a orientação (retrato ou paisagem) e as margens.</li>"
                "<li>Escolha se quer <em>Ajustar</em> (sem cortes) ou <em>Preencher</em> (sem sobras brancas).</li>"
                "<li>Marque a opção de legenda se quiser exibir o nome do arquivo abaixo de cada imagem.</li>"
                "<li>Imprima na hora ou salve como PDF.</li>"
                "</ol>"
                "<h2>Quando usar colagem em vez de impressão em lote?</h2>"
                "<p>Se o destino final for o celular, Instagram ou WhatsApp (uma imagem única em vez de "
                "folhas A4 paginadas), prefira nosso guia de "
                "<a href=\"/pt-br/guides/mac-photo-collage-maker-grid-freeform/\">como fazer colagem de fotos no Mac</a>.</p>"
            ),
        },
        {
            "path": "/pt-br/guides/open-source-image-viewers-mac/",
            "title": "Melhores visualizadores de fotos código aberto para Mac",
            "short": "Visualizadores de código aberto para Mac",
            "desc": (
                "Compare os melhores visualizadores de imagem gratuitos e de código aberto no Mac: "
                "Flipic Lens, qView, FlowVision e XnView MP — velocidade, RAW e recursos."
            ),
            "summary": "Comparativo honesto entre Flipic Lens, qView, FlowVision e XnView MP para quem quer fugir do Pré-Visualização.",
            "title_suffix": False,
            "published": UPDATED,
            "updated": UPDATED,
            "howto": {
                "name": "Como escolher um visualizador de fotos no Mac",
                "steps": [
                    "Defina se você precisa apenas abrir e passar fotos ou também conferir EXIF, RAW e imprimir.",
                    "Compare o suporte a formatos modernos como WebP, AVIF, HEIC e RAWs da sua câmera.",
                    "Teste a velocidade de navegação com as setas em uma pasta real do seu Mac ou HD externo.",
                ],
            },
            "faq": [
                [
                    "Qual é o visualizador mais minimalista?",
                    "O qView aposta em uma janela extremamente limpa, quase sem barra ou controles extras, ótimo para quem só quer abrir e avançar.",
                ],
                [
                    "Qual combina navegação rápida com ferramentas de fotografia?",
                    "O Flipic Lens reúne navegação instantânea com setas, 46+ formatos, painel EXIF (I), OCR, colagem, impressão em lote, histograma/zebras e seleção RAW com XMP.",
                ],
                [
                    "O XnView MP é de código aberto?",
                    "O XnView MP é gratuito para uso pessoal e muito poderoso para gerenciamento em lote, mas não é um projeto de código aberto.",
                ],
            ],
            "body": (
                "<p>Se o Pré-Visualização do macOS deixa a desejar na hora de navegar pastas inteiras, "
                "abrir formatos como WebP e AVIF ou revisar arquivos RAW, vale testar um visualizador "
                "dedicado. Abaixo está um comparativo direto entre quatro opções populares no Mac.</p>"
                "<h2>Tabela comparativa</h2>"
                "<table>"
                "<thead><tr><th>App</th><th>Licença</th><th>Destaque principal</th><th>Melhor para</th></tr></thead>"
                "<tbody>"
                "<tr><td><strong>Flipic Lens</strong></td><td>Código aberto (grátis)</td><td>Setas na pasta, 46+ formatos, EXIF (I), OCR, colagem, impressão e XMP</td><td>Uso diário rápido + seleção RAW</td></tr>"
                "<tr><td><strong>qView</strong></td><td>Código aberto (GPL)</td><td>Interface ultraminimalista e muito leve</td><td>Ver imagens sem nenhuma distração</td></tr>"
                "<tr><td><strong>FlowVision</strong></td><td>Código aberto (GPL)</td><td>Navegação em cascata (waterfall) para galerias</td><td>Explorar pastas com muitas fotos visuais</td></tr>"
                "<tr><td><strong>XnView MP</strong></td><td>Freeware (uso pessoal)</td><td>Conversão e gerenciamento de metadados em massa</td><td>Quem quer um navegador clássico estilo desktop</td></tr>"
                "</tbody>"
                "</table>"
                "<h2>Resumo de cada opção</h2>"
                "<h3>1. Flipic Lens</h3>"
                "<p>Projetado em Swift/AppKit nativo para macOS, abre qualquer pasta com clique duplo "
                "e mantém a ordem do Finder. Além da navegação rápida com <kbd>←</kbd> e <kbd>→</kbd>, "
                "entrega ferramentas práticas no mesmo lugar: painel <a href=\"/pt-br/guides/view-exif-data-photo-info-mac/\">EXIF (I)</a>, "
                "cópia de texto (OCR), <a href=\"/pt-br/guides/mac-photo-collage-maker-grid-freeform/\">colagem</a>, "
                "<a href=\"/pt-br/guides/print-multiple-photos-one-page-contact-sheet-mac/\">impressão em lote</a>, "
                "moldura EXIF, histograma/zebras e gravação XMP compatível com Lightroom.</p>"
                "<h3>2. qView</h3>"
                "<p>Excelente alternativa se você busca apenas uma janela limpa que desaparece em volta "
                "da foto. Não tem recursos avançados de colagem, impressão em grade ou seleção RAW, "
                "mas cumpre muito bem o básico.</p>"
                "<h3>3. FlowVision</h3>"
                "<p>Diferente dos visualizadores tradicionais, foca em navegar grandes diretórios em "
                "grade estilo mural (waterfall). Muito bom para encontrar referências visuais rapidamente.</p>"
                "<h3>4. XnView MP</h3>"
                "<p>Embora não seja código aberto (apenas gratuito para uso pessoal), é um canivete suíço "
                "para abrir formatos antigos, converter lotes e organizar pastas com árvore de diretórios.</p>"
                "<h2>Qual escolher?</h2>"
                "<p>Se você quer resolver de uma vez o problema das <a href=\"/pt-br/guides/mac-preview-next-image/\">setas no Mac</a> "
                "e ainda ganhar EXIF, OCR, colagem, impressão em lote e suporte a RAW sem sair do visualizador, "
                "comece pelo <a href=\"/pt-br/\">Flipic Lens</a>.</p>"
            ),
        },
        {
            "path": "/pt-br/guides/combine-photos-side-by-side-vertical-mac/",
            "title": "Juntar fotos lado a lado, em faixa vertical e grade no Mac",
            "short": "Juntar fotos lado a lado e em faixa",
            "desc": (
                "Junte fotos lado a lado, crie faixas verticais ou grades 2×2 e 9 fotos grátis "
                "e offline no Mac com o Estúdio de Colagem do Flipic Lens."
            ),
            "summary": "Combine fotos lado a lado, em tiras verticais ou grades 2×2 e exporte em alta resolução sem marca d’água.",
            "title_suffix": False,
            "published": UPDATED,
            "updated": UPDATED,
            "howto": {
                "name": "Como juntar fotos lado a lado ou em faixa vertical no Mac",
                "steps": [
                    "Selecione duas ou mais fotos no visualizador ou na mesa de trabalho do Flipic Lens (segure ⌘ ou aperte ⌘A).",
                    "Abra Ferramentas › Estúdio de Colagem e escolha Faixa Longa, Grades de Modelo ou Tela Livre.",
                    "Ajuste espaçamento, bordas e cantos arredondados e exporte em JPG ou PNG em alta resolução.",
                ],
            },
            "faq": [
                [
                    "Juntar fotos em faixa longa ou grade é grátis no Mac?",
                    "Sim. As grades de modelo e as faixas horizontais e verticais do Flipic Lens são totalmente gratuitas, sem marca d’água e sem limite de resolução.",
                ],
                [
                    "O Estúdio de Colagem envia minhas fotos para algum servidor?",
                    "Não. Toda a montagem e a exportação acontecem 100% localmente no seu Mac.",
                ],
            ],
            "body": (
                "<p>Colocar duas fotos lado a lado para um antes e depois, costurar várias imagens em uma "
                "faixa vertical ou montar uma grade 2×2 limpa não deveria exigir o envio de fotos pessoais "
                "para sites cheios de anúncios nem abrir o Photoshop.</p>"
                "<p>O <strong><a href=\"/pt-br/\">Flipic Lens</a></strong> já traz o <strong>Estúdio de Colagem</strong> "
                "(Ferramentas › Estúdio de Colagem): grades padrão e faixas horizontais ou verticais são "
                "totalmente gratuitas e renderizadas localmente em qualidade de impressão.</p>"
                "<div class=\"collage-samples\">"
                f"<figure><img src=\"{SHOTS}collage-sample-editorial.webp\" alt=\"Fundo de papel quente com 1 foto principal e 3 detalhes equilibrados\" width=\"1600\" height=\"1200\" loading=\"lazy\" decoding=\"async\" />"
                "<figcaption>Papel quente · 1 principal + 3 detalhes (Livre)</figcaption></figure>"
                f"<figure><img src=\"{SHOTS}collage-sample-grid.webp\" alt=\"Fundo de linho com grade 2×2 uniforme e bordas finas escuras\" width=\"1600\" height=\"1200\" loading=\"lazy\" decoding=\"async\" />"
                "<figcaption>Linho · Grade 2×2 com bordas finas</figcaption></figure>"
                f"<figure><img src=\"{SHOTS}collage-sample-strip.webp\" alt=\"Tríptico horizontal em fundo escuro fosco com linhas brancas finas\" width=\"1600\" height=\"920\" loading=\"lazy\" decoding=\"async\" />"
                "<figcaption>Câmara escura · Faixa horizontal de 3 fotos (Grátis)</figcaption></figure>"
                "</div>"
                "<h2>Três formas de juntar fotos offline no Mac</h2>"
                "<table><thead><tr><th>Objetivo de layout</th><th>Modo</th><th>Controles</th><th>Grátis / Pro</th></tr></thead><tbody>"
                "<tr><td>Lado a lado / tríptico horizontal</td><td>Faixa Longa (Horizontal)</td><td>Margens, espaçamento em px, bordas finas e cantos</td><td>Grátis</td></tr>"
                "<tr><td>Tira vertical / história contínua</td><td>Faixa Longa (Vertical)</td><td>Alinhamento automático de largura, exportação em alta</td><td>Grátis</td></tr>"
                "<tr><td>Grade 2×2 / 9 fotos ou página editorial</td><td>Grades / Tela Livre</td><td>Texturas de papel, 1 principal + 3 detalhes, subgrades 2×2</td><td>Grades grátis · Livre no Pro</td></tr>"
                "</tbody></table>"
                f"<figure><img src=\"{SHOTS}collage-studio-en.webp\" width=\"1600\" height=\"1018\" "
                "alt=\"Interface do Estúdio de Colagem do Flipic Lens com fundo de papel, grupo 2×2 editável e controles de espaçamento e borda\" loading=\"lazy\" decoding=\"async\" />"
                "<figcaption>Tudo renderiza em tempo real em Ferramentas › Estúdio de Colagem; layouts abertos são salvos localmente em Colagens Recentes.</figcaption></figure>"
                "<h2>Como juntar fotos em 3 passos</h2>"
                "<ol>"
                "<li>Selecione as fotos que deseja unir dentro do Flipic Lens (segure <kbd>⌘</kbd> ou aperte <kbd>⌘A</kbd>).</li>"
                "<li>Escolha <strong>Ferramentas › Estúdio de Colagem</strong>.</li>"
                "<li>Selecione <strong>Faixa Longa</strong> para uniões verticais ou horizontais, <strong>Grades de Modelo</strong> para grades de 4 ou 9 fotos, ou <strong>Tela Livre</strong> (Pro / teste de 7 dias) para misturar subgrades em papel ou fundos personalizados, e exporte em JPG nítido ou PNG transparente.</li>"
                "</ol>"
                "<p>Veja todos os recursos no guia do <a href=\"/pt-br/guides/mac-photo-collage-maker-grid-freeform/\">Estúdio de Colagem no Mac</a>, "
                "ou imprima folhas de prova com o guia de <a href=\"/pt-br/guides/print-multiple-photos-one-page-contact-sheet-mac/\">impressão em lote e folha de contato em PDF</a>.</p>"
            ),
        },
        {
            "path": "/pt-br/guides/batch-resize-compress-images-mac/",
            "title": "Redimensionar e comprimir imagens em lote no Mac (grátis)",
            "short": "Redimensionar e comprimir em lote",
            "desc": (
                "Redimensione pelo lado maior, limite o tamanho em MB, converta HEIC/PNG/JPG "
                "para sRGB, aplique marca d’água e remova GPS offline no Mac (⇧⌘C)."
            ),
            "summary": "Lado maior em px, limite em MB, conversão sRGB, marca d’água e remoção de GPS em um só lote offline.",
            "title_suffix": False,
            "published": UPDATED,
            "updated": UPDATED,
            "howto": {
                "name": "Como redimensionar e comprimir imagens em lote no Mac",
                "steps": [
                    "Abra a pasta no Flipic Lens (ou selecione apenas um grupo de imagens).",
                    "Aperte ⇧⌘C para abrir Conversão em Lote e escolha JPEG/PNG/HEIC, pixels do lado maior ou limite em MB.",
                    "Opcionalmente ative sRGB, remoção de GPS/número de série ou marca d’água, escolha a pasta de saída e inicie.",
                ],
            },
            "faq": [
                [
                    "O redimensionamento em lote sobrescreve minhas fotos originais?",
                    "Nunca. O Flipic Lens sempre grava os resultados em uma pasta ou subpasta separada, nunca sobrescreve arquivos com o mesmo nome e permite cancelar com Esc no meio do processo.",
                ],
                [
                    "Consigo comprimir fotos para ficarem abaixo de 1,5 MB ou 2 MB cada?",
                    "Sim. Tanto Exportar (⌘S) quanto Conversão em Lote (⇧⌘C) permitem definir um limite máximo de tamanho de arquivo em MB.",
                ],
            ],
            "body": (
                "<p>Formulários na web com limite de 1–2 MB, clientes pedindo cópias em sRGB com 1600 px "
                "ou lotes que precisam de marca d’água e remoção de GPS antes de publicar: fazer isso uma "
                "foto por vez no Pré-Visualização leva muito tempo, e compressores online exigem enviar "
                "seus arquivos privados para a internet.</p>"
                "<p>Aperte <kbd>⇧⌘C</kbd> no <strong><a href=\"/pt-br/\">Flipic Lens</a></strong> para abrir "
                "a janela gratuita e offline de <strong>Conversão e Redimensionamento em Lote</strong> e "
                "processar a pasta inteira sem mexer nos originais.</p>"
                f"<figure><img src=\"{SHOTS}convert.webp\" width=\"1440\" height=\"900\" "
                "alt=\"Janela de Conversão em Lote do Flipic Lens mostrando seletor de formato, controle de qualidade e pasta de saída\" loading=\"lazy\" decoding=\"async\" />"
                "<figcaption>⇧⌘C salva cópias redimensionadas e convertidas em uma pasta separada, com progresso em tempo real e cancelamento por Esc.</figcaption></figure>"
                "<h2>O que você resolve em uma única passada offline (Grátis)</h2>"
                "<ul>"
                "<li><strong>Redimensionar pelo lado maior:</strong> limite largura ou altura em 1080, 1600, 2048 px ou qualquer valor personalizado.</li>"
                "<li><strong>Limite máximo de arquivo (MB):</strong> mantenha cada foto exportada abaixo de um limite exato em MB automaticamente.</li>"
                "<li><strong>Converter formatos e sRGB:</strong> converta entre JPEG, PNG e HEIC com conversão opcional para sRGB e cores consistentes na web.</li>"
                "<li><strong>Remoção de dados sensíveis:</strong> remova coordenadas GPS e números de série da câmera/lente preservando os dados de exposição.</li>"
                "<li><strong>Marca d’água e moldura EXIF:</strong> aplique marcas de texto ou logo salvas (com numeração <code>{index}</code>) ou molduras EXIF limpas em todo o lote.</li>"
                "</ul>"
                f"<figure><img src=\"{SHOTS}wm-editor-en.webp\" width=\"1440\" height=\"900\" "
                "alt=\"Editor de marca d’água do Flipic Lens mostrando prévia em mosaico com controles de ângulo e opacidade\" loading=\"lazy\" decoding=\"async\" />"
                "<figcaption>Aplique marcas d’água reutilizáveis de texto ou logo em qualquer lote sem alterar os arquivos originais.</figcaption></figure>"
                "<p>Quer conferir ou proteger metadados antes de exportar? Veja nosso guia de "
                "<a href=\"/pt-br/guides/view-exif-data-photo-info-mac/\">como ver dados EXIF no Mac</a>, "
                "ou combine várias imagens com o <a href=\"/pt-br/guides/combine-photos-side-by-side-vertical-mac/\">guia de fotos lado a lado e faixas verticais</a>.</p>"
            ),
        },
        {
            "path": "/pt-br/guides/copy-text-from-image-mac-offline/",
            "title": "Copiar texto de imagem no Mac offline (OCR grátis e tabelas)",
            "short": "Copiar texto de imagem (OCR offline)",
            "desc": (
                "Copie texto de capturas de tela, documentos e fotos direto no Mac sem enviar "
                "nada. OCR grátis no Flipic Lens e modelo de 13 MB para tabelas."
            ),
            "summary": "OCR instantâneo ao abrir a foto, tabelas prontas para Excel ou Numbers e privacidade total sem upload.",
            "title_suffix": False,
            "published": UPDATED,
            "updated": UPDATED,
            "howto": {
                "name": "Como copiar texto de uma imagem offline no Mac",
                "steps": [
                    "Abra qualquer captura de tela, foto de documento ou imagem no Flipic Lens.",
                    "Arraste para selecionar o texto direto na imagem ou clique com o botão direito › Copiar todo o texto da imagem.",
                    "Opcional: baixe o modelo local de ~13 MB em Ajustes › Visualização › Texto para maior precisão e colagem de tabelas em planilhas.",
                ],
            },
            "faq": [
                [
                    "Copiar texto de imagens é grátis e offline no Flipic Lens?",
                    "Sim. Tanto o reconhecimento nativo quanto o modelo opcional de ~13 MB rodam 100% offline no seu Mac, de graça — nada é enviado para servidores.",
                ],
                [
                    "Posso colar tabelas reconhecidas diretamente no Excel ou Numbers?",
                    "Sim. Após baixar o modelo opcional de ~13 MB em Ajustes › Visualização › Texto, as tabelas copiadas preservam linhas e colunas ao colar no Excel ou Numbers.",
                ],
            ],
            "body": (
                "<p>Extrair texto de uma captura de tela, recibo, cartaz ou tabela impressa não deveria "
                "obrigar você a enviar documentos sensíveis para um site de OCR. O <strong><a href=\"/pt-br/\">Flipic Lens</a></strong> "
                "executa reconhecimento de texto offline assim que a imagem abre — totalmente grátis e sem espera.</p>"
                f"<figure><img src=\"{SHOTS}browse-01.webp\" width=\"1440\" height=\"900\" "
                "alt=\"Visualizador Flipic Lens pronto para seleção instantânea de texto offline ao navegar em uma pasta\" loading=\"lazy\" decoding=\"async\" />"
                "<figcaption>Abra qualquer foto ou captura e selecione o texto na hora, ou use botão direito › Copiar todo o texto da imagem.</figcaption></figure>"
                "<h2>Por que o OCR do Flipic Lens é tão prático</h2>"
                "<ul>"
                "<li><strong>Instantâneo ao abrir + pré-leitura:</strong> enquanto você avança com as setas na pasta, a foto anterior e a próxima já estão reconhecidas em segundo plano.</li>"
                "<li><strong>Modelo local opcional de ~13 MB:</strong> baixe uma única vez em <em>Ajustes › Visualização › Texto</em> (PP-OCRv6 Small, Apache-2.0) para textos muito mais limpos em capturas, documentos e recibos — e <strong>cole tabelas direto no Excel ou Numbers mantendo as células</strong>.</li>"
                "<li><strong>100% privado e offline:</strong> contratos, documentos e trechos de código nunca saem do seu Mac.</li>"
                "<li><strong>Busque em toda a pasta por texto (Pro):</strong> aperte <kbd>⌘F</kbd> e digite palavras como “fatura” ou “WiFi” para filtrar todas as fotos que contêm aquele texto.</li>"
                "</ul>"
                f"<figure><img src=\"{SHOTS}pro-text-en.webp\" width=\"1440\" height=\"900\" "
                "alt=\"Busca por texto no Flipic Lens filtrando uma pasta pela palavra invoice\" loading=\"lazy\" decoding=\"async\" />"
                "<figcaption>Copiar texto dentro da imagem aberta é gratuito; o Pro adiciona busca por texto em toda a pasta com ⌘F.</figcaption></figure>"
                "<p>Precisa ler metadados de câmera ou legendas IPTC embutidas? Confira o guia de "
                "<a href=\"/pt-br/guides/view-exif-data-photo-info-mac/\">dados EXIF e informações da foto no Mac</a>, "
                "ou veja tudo o que o <a href=\"/pt-br/pro/\">Flipic Lens Pro</a> adiciona para fluxos em grande volume.</p>"
            ),
        },
    ]

    return {
        "code": "pt-br",
        "T": T,
        "HOME": HOME,
        "HOME_PRO": HOME_PRO,
        "WAITLIST": WAITLIST,
        "VOICES": VOICES,
        "PRO": PRO,
        "GUIDES_HUB": GUIDES_HUB,
        "GUIDES": GUIDES,
    }
