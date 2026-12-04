# Cipó Livre

Um caçador indígena de cipó em cipó sobre um igarapé. Jogo 3D feito em **Godot 4.7**: agarre os cipós, balance, solte, dê mortais e mergulhe no rio, no meio de uma floresta com casas na árvore e outros indígenas.

Tudo é gerado por código, sem nenhum asset externo: o terreno com o rio, a floresta, as folhas, o caçador pintado de jenipapo e urucum, o cocar e até o som da mata. Roda no PC, no Android e no navegador.

![Tela inicial](docs/screenshots/01-tela-inicial.jpg)

## Capturas de tela

| | |
|---|---|
| ![O caçador no começo, na floresta](docs/screenshots/02-inicio-na-floresta.jpg) | ![Câmera livre entre as árvores](docs/screenshots/03-camera-livre.jpg) |
| *O caçador no começo, na floresta* | *Câmera livre entre as árvores* |
| ![Perto de um cipó, a tecla E agarra](docs/screenshots/04-agarrar-cipo.jpg) | ![Menu: jogo, luz, qualidade e controles](docs/screenshots/05-menu.jpg) |
| *Perto de um cipó, a tecla E agarra* | *Menu: jogo, luz, qualidade e controles* |

*As capturas foram feitas na versão web (renderizador Compatibility, WebGL2) rodando por software, sem placa de vídeo: por isso o HUD mostra 1 fps e resolução reduzida. No PC, com o renderizador Forward+, o jogo roda fluido e ainda tem neblina volumétrica, SSAO e exposição automática.*

## Início rápido

Precisa do [Godot 4.7](https://godotengine.org/download) (o projeto foi feito no 4.7.2):

```bash
git clone git@github.com:felipemarques/cipo-godot.git
cd cipo-godot
godot --path .
```

Para abrir no editor, acrescente `-e`. Para testar o perfil de celular no PC, acrescente `-- --mobile` no fim. Os controles estão na seção [Controles](#controles).

## Editando no Godot

Para abrir no editor:

```bash
godot -e --path .
```

Abra o `main.tscn`. O mundo é gerado por código, mas também dentro do editor: depois de uns segundos, a janela 3D mostra o terreno, o rio, a floresta, as casas, os cipós e o caçador parado no ponto de partida.

| Nó | O que dá para mexer no Inspector |
|---|---|
| **Game** | Velocidades de andar, trotar e correr; força do pulo; força do balanço e velocidade máxima no cipó; alcance das mãos; velocidade de escalada |
| **WorldEnvironment** | O céu (PhysicalSky), a neblina, a neblina volumétrica, o bloom, o SSAO, a exposição automática |
| **Sun** | A hora do dia (o sol se move e muda de cor na hora) e a força da luz ao meio-dia |
| **World** | A semente da floresta, quantas casas, a altura das plataformas, a distância das casas, o espaço entre os cipós das trilhas e o botão **Gerar de novo** (use depois de mudar esses valores) |
| **Camera** | A câmera do jogo; o botão Prévia mostra a vista do começo |
| **Inicio** | Marca o ponto de partida: selecione e aperte F para ir até lá na janela 3D |

- O que o World gera não fica salvo na cena: é refeito a cada vez que a cena abre, e por isso não aparece na árvore de nós.
- Os valores de neblina e raios de sol da cena são a base: o menu do jogo multiplica por eles.
- Para desligar a geração no editor (por exemplo, para abrir a cena mais rápido), desmarque World → Editor → Preview In Editor.

## Casas na árvore e trilhas

Quatro casas na árvore ficam na mata, fora do anel. Cada uma tem:
- uma plataforma de tábuas a uns 19 m do chão;
- cobertura de palha, postes e uma rede;
- estacas em espiral no tronco, que mostram que ele pode ser escalado.

**Trilhas de cipós:**
- ligam cada casa às vizinhas, num arco por fora do anel;
- cada casa também tem uma trilha curta até o cipó mais próximo do anel;
- o primeiro cipó de cada trilha pende logo além da beira da plataforma: da beira, E agarra.

**Escalar:**
- perto do tronco de uma casa, E agarra o tronco;
- W/S sobem e descem (Shift mais rápido), A/D contornam e Espaço salta para longe;
- no topo, o caçador passa pelo vão junto ao tronco e sai na plataforma;
- na plataforma, E junto ao vão faz descer pelo tronco;
- a plataforma é chão de verdade: dá para andar, pousar nela vindo de um cipó e cair da beira.

## Outros indígenas

A mata tem outras pessoas. Cada uma usa o mesmo corpo e a mesma física do caçador, conduzida por um "cérebro" simples que aperta os mesmos botões que um jogador:

- **nos cipós:** percorrem o anel de cipó em cipó, às vezes com um mortal no voo. Um deles faz o circuito das casas na árvore: pousa na plataforma, dá a volta e pega o cipó da trilha seguinte;
- **nadando:** sobem e descem um trecho do rio, cada um na sua raia, e param para boiar de vez em quando;
- **andando:** passeiam perto do anel e embaixo das casas, param e olham em volta; alguns levam uma lança.

Cada um tem aparência própria:
- pintura de jenipapo e urucum mais ou menos forte;
- cocar de arara-vermelha, arara-canindé ou gavião-real, ou nenhum;
- tanga de outra cor e tom de pele levemente diferente.

Quem está a mais de 150 m da câmera fica pausado e escondido. Entre 70 e 150 m, eles se mexem na metade da frequência. Quem se perde (cai do cipó, sai do rio) é devolvido ao seu caminho quando ninguém está olhando. A quantidade fica em Menu → Jogo → Outros indígenas: Nenhum, Poucos ou Muitos (o padrão é Muitos no PC e Poucos no celular).

**Desempenho:** as 12 pessoas custam cerca de 1,3 ms de CPU por quadro. Cipós soltos voltam a "dormir" assim que param de balançar, e os que estão longe da câmera nem são simulados.

## Controles

| | Teclado e mouse | Controle (Xbox) |
|---|---|---|
| Andar | WASD / setas | analógico esquerdo |
| Correr / grupar no ar | Shift | L3 ou gatilho direito |
| Andar devagar | Alt, ou C alterna | — |
| Pular / mortal / soltar o cipó | Espaço | A |
| Agarrar e subir no cipó · escalar o tronco | E | X ou RB |
| Descer no cipó | Q | B ou LB |
| Câmera | mouse | analógico direito |
| Olhos do caçador | V | R3 |
| Recomeçar | R | Back |
| Hora do dia | [ ] | — |
| Câmera lenta · pausa | T · P | — |
| Som | M | — |
| Tela cheia | F11 | — |
| Menu | Esc | Start |

No celular aparecem:

- um analógico flutuante à esquerda;
- arrasto de câmera à direita;
- botões que mudam conforme o que o caçador está fazendo;
- o botão ☰, que abre o menu.

## Menu

O menu abre com Esc, com Start no controle ou com ☰ no celular, e também pelo botão Opções da tela inicial. Tudo se aplica na hora, com o jogo visível atrás. As escolhas ficam salvas em `user://settings.cfg`.

- **Jogo:**
  - som da floresta e volume;
  - destacar os cipós e marcadores na tela (veja abaixo);
  - olhos do caçador;
  - câmera lenta;
  - sensibilidade e inversão da câmera;
  - tela cheia e painel;
  - zerar os recordes.
- **Luz:**
  - hora do dia, brilho, exposição automática, contraste e saturação;
  - neblina, raios de sol e vento.
- **Qualidade:**
  - predefinições Baixa, Média, Alta e Ultra;
  - resolução 3D (com FSR) e resolução dinâmica;
  - suavização: MSAA 2x/4x, TAA ou FSR 2;
  - limite de quadros e VSync;
  - sombras, SSAO, neblina volumétrica e bloom;
  - reflexos na água;
  - densidade das árvores, vegetação rasteira e distância das copas;
  - desempenho: detalhe dos modelos (LOD), oclusão pelo relevo e texturas das folhas.
- **Controles:** a tabela de teclas e botões.

**Achar os cipós.**
- Os cipós que dá para agarrar são mais claros e fibrosos que as lianas escuras que só enfeitam as árvores, com um brilho quente leve.
- O que está ao alcance pulsa, com uma faixa de luz onde as mãos vão fechar, e mostra a tecla (E, ou "Agarrar" no celular).
- No ar ou balançando, o próximo cipó do caminho brilha.
- Losangos na tela marcam os cipós mais próximos, mesmo atrás das folhas.

Os destaques e os marcadores ligam e desligam separadamente, no menu Jogo.

A densidade da floresta muda sem recarregar. Cada árvore tem um sorteio fixo e só as que ficam abaixo da densidade escolhida são desenhadas. As colisões com os troncos e a sombra das copas acompanham a mudança.

## Estrutura

| Arquivo | O que faz |
|---|---|
| `main.tscn` | A cena: Game, WorldEnvironment, Sun, World, Camera e Inicio |
| `scripts/game.gd` | O jogo: caçador, câmera no estilo GTA, entrada, HUD, menu, recordes e resolução dinâmica; aplica as configurações |
| `scripts/world.gd` | Gera o mundo (também no editor): terreno, rio, floresta, casas, cipós |
| `scripts/sky_clock.gd` | O sol pela hora do dia |
| `scripts/settings.gd` | Configurações, predefinições de qualidade, salvar e carregar |
| `scripts/menu.gd` | O menu de pausa |
| `scripts/jungle.gd` | O som da floresta, sintetizado ao carregar (insetos, pássaros, vento, cipó, respingos, passos) |
| `scripts/player.gd` | O controle do jogador: chão, ar, cipó e água; mortais, parafusos e julgamento do pouso (mesmos números da versão web) |
| `scripts/pose.gd` | Esqueleto de 18 ossos, poses procedurais, cinemática direta e IK das pernas |
| `scripts/hunter.gd` | O corpo do caçador: uma malha por osso, gerada por código |
| `scripts/people.gd` | Os outros indígenas: nos cipós, nadando e andando |
| `scripts/vine_guide.gd` | O destaque dos cipós e os marcadores na tela |
| `scripts/vines.gd` | Cipós com física Verlet; só os que estão em movimento são simulados |
| `scripts/forest.gd` | Árvores-protótipo espalhadas com MultiMesh, as árvores da rota, o corredor livre e o mapa de copa |
| `scripts/terrain.gd` | Altura do chão com o rio (ruído do FastNoiseLite numa grade de 2 m) |
| `scripts/swing_route.gd` | O anel de cipós |
| `scripts/splash.gd` | Respingos com partículas de GPU |
| `scripts/touch_controls.gd` | Controles de toque |
| `shaders/` | Terreno, casca, folhas, caçador, rio (refração, reflexo em espaço de tela, correnteza, espuma) e o atlas de folhas |
| `tests/logic.gd` | Testes de lógica sem janela: bot que encadeia cipós, mortais, pouso na água |
| `tests/shots.tscn` | Screenshots de várias situações; com `--menu`, as abas do menu e as predefinições (precisa de GPU) |
| `tests/bench.tscn` | Quanto cada parte custa na GPU |

## Android

Já está configurado: os modelos de exportação do Godot estão em `~/.local/share/godot/export_templates/4.7.2.stable` (só os de Android), o SDK em `~/Android/Sdk` e o Java e a chave de depuração vêm do Android Studio. Para gerar o APK:

```bash
godot --headless --path . --export-debug "Android" build/cipo-livre.apk
```

- O APK sai em `build/cipo-livre.apk` (ARM64 e x86_64, Android 7 ou mais novo, assinado com a chave de depuração).
- A predefinição "Android emulador" gera uma versão x86_64 para o emulador do Android Studio. O emulador sem janela não mostra a imagem do Vulkan; ele serve só para ver se o jogo abre sem erros.
- No celular o Godot usa o renderizador Mobile (Vulkan). Nele não existem FSR, TAA, SSAO nem neblina volumétrica; o menu esconde essas opções.

Cada tag `vX.Y.Z` enviada ao GitHub gera o APK de release assinado (`cipo-livre-X.Y.Z.apk`, ARM64 e x86_64) e o publica em [Releases](https://github.com/felipemarques/cipo-godot/releases) com um `SHA256SUMS` (`.github/workflows/release.yml`). A tag precisa ser igual à versão da predefinição "Android".

Para publicar na Play Store falta o formato AAB (`gradle_build/export_format`).

## Web (navegador)

O mesmo projeto também é exportado para a web, sem threads, para rodar em qualquer servidor comum:

```bash
godot --headless --path . --export-release "Web" build/web/index.html
python3 tools/serve_web.py 8060
```

`tools/serve_web.py` serve por **HTTPS** na rede local: fora do localhost, o navegador só roda jogos Godot em "contexto seguro".
- Na primeira vez ele cria um certificado próprio para os endereços desta máquina (`build/cert`).
- Cada navegador avisa uma vez que o certificado não é reconhecido: "Avançado → Continuar".
- Ele mostra os endereços ao iniciar, por exemplo `https://192.168.0.10:8060/`.
- Se houver um `cipo-livre.apk` dentro de `build/web`, ele também pode ser baixado no celular por esse endereço.

- No navegador o Godot usa o renderizador Compatibility (WebGL2). Por isso:
  - não há neblina volumétrica nem SSAO;
  - não há exposição automática (o APK também não tem: ela só existe no Forward+ do PC);
  - o céu físico vira o céu procedural do Godot, porque o físico sai cinza e não ilumina a cena nesse renderizador;
  - a luz do céu é uma cor fixa e quente, e os reflexos do céu ficam desligados: sem isso o chão da mata fica azulado;
  - a cor e o brilho foram acertados comparando as mesmas vistas com o renderizador Mobile, o do APK (`tests/shots.tscn -- --look`, rodado com `--rendering-method mobile` e `--rendering-method gl_compatibility`); os ajustes ficam em `Game → Web` no Inspector (exposição, luz do céu, saturação);
  - não há oclusão pelo relevo (o Godot da web não tem).
- O som é gerado sem thread e leva menos de 1 s.
- O som toca pelo próprio navegador (o modo "Sample" do Godot), fora do ciclo do jogo: não engasga quando o fps cai, como acontecia no tablet quando o Godot misturava o som a cada quadro. Para isso os canais de som (Mata, Aves, Ar) ficam em `default_bus_layout.tres`: o navegador só conhece os canais que existem desde o início. No navegador não há eco nem o filtro do vento.
- Com mouse, arrastar com o botão apertado gira a câmera. Serve para quando o navegador não prende o ponteiro, como no tablet.
- O mundo leva uns 10 s para ser gerado no navegador (no PC são 2,5 s).
- Tamanho: o jogo em si ocupa 380 KB; o motor do Godot em WebAssembly, 38 MB (uns 9 MB pela rede, se o servidor comprimir).
- Para publicar: a pasta `build/web` pode ir para o itch.io (aceita projetos Godot direto) ou para qualquer hospedagem de arquivos estáticos, como GitHub Pages ou Netlify.

## Testes

```bash
G=godot
$G --headless --path . -s tests/logic.gd -- --defaults
$G --path . tests/shots.tscn -- /tmp/shots --defaults
$G --path . tests/shots.tscn -- /tmp/shots --defaults --menu
$G --path . --rendering-method mobile tests/shots.tscn -- /tmp/look-mobile --defaults --look
$G --path . tests/bench.tscn -- --defaults
```

## Desempenho

Numa GTX 1650, em 1280×720, a GPU leva cerca de 12 ms por quadro no perfil Alta (`tests/bench.tscn`).

A resolução dinâmica reduz a resolução 3D (o FSR 1 reamostra a imagem) quando o quadro passa do tempo de um quadro a 60 fps, ou ao limite escolhido. O HUD mostra o fps e a resolução atual.

No celular, o jogo começa em Média. SSAO e neblina volumétrica ficam desligadas, porque o renderizador Mobile não tem.

Técnicas usadas:
- **LOD:** o terreno e os troncos ganham níveis de detalhe gerados na hora (`ImporterMesh.generate_lods`); o Godot troca de nível pelo tamanho na tela. A opção "Detalhe dos modelos" define quantos pixels a simplificação pode deslocar (Baixo 4, Médio 2, Alto 1, Máximo 0,5). No lugar de largada, o LOD corta de 1,13 para 0,86 milhão de triângulos por quadro. As árvores já tinham LOD próprio: versões perto/longe com `visibility_range` e folhas que somem com dithering.
- **Culling:** o frustum culling é do próprio Godot, e a floresta e o terreno são divididos em blocos para ele descartar o que está fora da tela. A oclusão usa uma cópia grosseira do relevo, afundada 2 m, como oclusor (`OccluderInstance3D`): o que um morro esconde não é desenhado. Como a mata é quase plana, o ganho só aparece atrás dos morros; ela vem ligada no Alta e no Ultra e desligada no Baixa e no Média (no celular custaria CPU à toa).
- **Batching:** as árvores são `MultiMesh` (uma chamada de desenho por bloco e peça); o corpo de cada indígena é uma só malha com esqueleto (antes, uma malha por osso); as casas são malhas combinadas.
- **Texturas e materiais:** as folhas vêm de um atlas desenhado na hora, com mipmaps, de 256 px (Leves) ou 512 px (Nítidas); o ruído do chão é uma textura pequena em vez de cálculo por pixel; poucos materiais, compartilhados por toda a floresta.
- **Efeitos de longe:** troncos distantes e folhas não projetam sombra (a sombra das copas vem de um substituto simples); indígenas a mais de 40 m também não; os que estão longe pensam na metade da taxa e somem além de certa distância; cipós longe ou parados "dormem"; respingos e sons só perto da câmera; o detalhe do chão some com a distância.

`--defaults` roda com as configurações padrão e não grava configurações nem recordes, para os testes não mexerem no que é seu.

## Ainda não portado

- As folhas que descem o rio.
- Parte dos respingos, como o spray e as gotas que escorrem do corpo.
- O personagem com esqueleto e animações de mocap (Meshy + Mixamo). O caçador procedural é provisório.

## Licença

Cipó Livre é software livre sob a [GNU Affero General Public License v3.0](LICENSE) (AGPL-3.0).
