# Cipó Livre (Godot)

Porte para o Godot 4.7 do jogo web em `../web/cipo-jogo`: um caçador indígena que anda pela floresta, agarra cipós, balança, solta, dá mortais e mergulha no igarapé.

Tudo é gerado por código, sem nenhum asset externo: o terreno com o rio, a floresta, as folhas, o caçador pintado de jenipapo e urucum e o cocar.

## Rodar

```bash
~/Programs/godot/Godot_v4.7.2-stable_linux.x86_64 --path /mnt/MyDocuments/WORKSPACES/GAMES/cipo/godot
```

Para abrir no editor, acrescente `-e`. Para testar o perfil de celular no PC, acrescente `-- --mobile` no fim.

## Controles

| | Teclado e mouse | Controle (Xbox) |
|---|---|---|
| Andar | WASD / setas | analógico esquerdo |
| Correr / grupar no ar | Shift | L3 ou gatilho direito |
| Andar devagar | Alt, ou C alterna | — |
| Pular / mortal / soltar o cipó | Espaço | A |
| Agarrar e subir no cipó | E | X ou RB |
| Descer no cipó | Q | B ou LB |
| Câmera | mouse | analógico direito |
| Olhos do caçador | V | R3 |
| Recomeçar | R | Back |
| Hora do dia | [ ] | — |
| Tela cheia | F11 | — |

No celular aparecem um analógico flutuante à esquerda, arrasto de câmera à direita e botões que mudam conforme o que o caçador está fazendo.

## Estrutura

| Arquivo | O que faz |
|---|---|
| `scripts/game.gd` | Monta o mundo, ambiente e luz, câmera no estilo GTA, entrada, HUD, recordes e resolução dinâmica |
| `scripts/player.gd` | O controle do jogador: chão, ar, cipó e água; mortais, parafusos e julgamento do pouso (mesmos números da versão web) |
| `scripts/pose.gd` | Esqueleto de 18 ossos, poses procedurais, cinemática direta e IK das pernas |
| `scripts/hunter.gd` | O corpo do caçador: uma malha por osso, gerada por código |
| `scripts/vines.gd` | Cipós com física Verlet; só os que estão em movimento são simulados |
| `scripts/forest.gd` | Árvores-protótipo espalhadas com MultiMesh, as árvores da rota, o corredor livre e o mapa de copa |
| `scripts/terrain.gd` | Altura do chão com o rio (ruído do FastNoiseLite numa grade de 2 m) |
| `scripts/swing_route.gd` | O anel de cipós |
| `scripts/splash.gd` | Respingos com partículas de GPU |
| `scripts/touch_controls.gd` | Controles de toque |
| `shaders/` | Terreno, casca, folhas, caçador, rio (refração, reflexo em espaço de tela, correnteza, espuma) e o atlas de folhas |
| `tests/logic.gd` | Testes de lógica sem janela: bot que encadeia cipós, mortais, pouso na água |
| `tests/shots.tscn` | Screenshots de várias situações (precisa de GPU) |
| `tests/bench.tscn` | Quanto cada parte custa na GPU |

## Testes

```bash
G=~/Programs/godot/Godot_v4.7.2-stable_linux.x86_64
$G --headless --path . -s tests/logic.gd
$G --path . tests/shots.tscn -- /tmp/shots
$G --path . tests/bench.tscn
```

## Desempenho

Numa GTX 1650, em 1280×720, a GPU leva cerca de 22 ms por quadro com tudo ligado:

- fog volumétrico com raios de sol;
- sombras em 2 cascatas;
- SSAO;
- MSAA 2x;
- reflexos no rio.

A resolução dinâmica reduz a resolução 3D (o FSR 1 reamostra a imagem) quando o quadro passa de 20 ms. O HUD mostra o fps e a resolução atual.

O perfil de celular reduz a floresta, as distâncias de detalhe e os passos do reflexo, e desliga o fog volumétrico, que o renderizador Mobile não tem.

## Ainda não portado

- O som da floresta.
- As folhas que descem o rio.
- Parte dos respingos, como o spray e as gotas que escorrem do corpo.
- O personagem com esqueleto e animações de mocap (Meshy + Mixamo). O caçador procedural é provisório.
- A exportação para Android, que precisa dos modelos de exportação do Godot e do SDK do Android.
