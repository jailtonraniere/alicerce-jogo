# Alicerce Run

Jogo web em 3D (corrida infinita) de ativação de marca da **Alicerce**, hub de tecnologia para gestão pública. Pensado para eventos do setor público e para o celular: o visitante abre por QR code, corre coletando dados e conectando municípios ao mapa do estado, e entra no ranking do evento só com o nome. Roda no navegador, sem instalar (e pode ser instalado como app).

Feito com Vite + TypeScript + Three.js. Ranking no Supabase. Publicado no GitHub Pages. Identidade visual marinho/ciano (Saira + IBM Plex Sans).

- Jogo publicado: https://jailtonraniere.github.io/alicerce-jogo/
- Roteiro de teste no celular: [docs/roteiro-teste-celular.md](docs/roteiro-teste-celular.md)

## Rodar localmente

```bash
npm install
npm run dev
```

Abra o endereço que o Vite mostrar (porta 5173). Sem as variáveis do Supabase, o ranking fica salvo só no aparelho. Para testar num celular na mesma rede, use o endereço "Network" que o Vite mostra.

Parâmetros de teste na URL:

- `?debug` mostra fps, tempo de CPU por quadro, draw calls, resolução interna e nível de qualidade no canto da tela.
- `?debug&imune` deixa o jogador imune a obstáculos, para avaliar cenário e efeitos.
- `?q=alto`, `?q=medio` ou `?q=baixo` fixa o nível de qualidade.

## Build e preview

```bash
npm run build     # checa tipos e gera dist/
npm run preview   # serve o build local
```

## O que o jogo tem

- **Abertura:** tela de carregamento com a logo e uma barra de progresso. A tela de início só aparece quando a logo em metal e o personagem 3D já estão desenhados, para não mostrar antes uma versão plana. Com rede muito lenta, abre depois de 15 segundos com o que houver.
- **Tela de início:** logo da Alicerce em metal escovado (extrudada da logo vetorizada em `public/logo/`), personagem escolhido em 3D acenando, cenário rodando ao fundo, botão "?" com as instruções e botão "Instalar no celular".
- **Como jogar:** na primeira partida do aparelho aparece um cartão com os gestos (deslizar para os lados, para cima e para baixo), o que coletar e do que desviar.
- **Partida:** pista de circuito com brilho (bloom), holograma do mapa do estado que acende a cada município, itens e obstáculos modelados em código, partículas, efeitos de power-up e câmera de entrada.
- **Pausa:** botão no canto, tecla Esc, e pausa automática ao trocar de app, bloquear a tela ou deitar o celular. Ao continuar, contagem 3, 2, 1.
- **Fim:** título conforme o resultado, recorde pessoal, ranking do evento só com o nome (lembrado no aparelho) e a sua posição em destaque.
- **Personagens 3D:** Gestora, Analista de dados, Técnica (assistente social ou psicóloga), Secretária e Comercial (modelos da Quaternius, CC0). Os originais ficam em `assets-src/quaternius/` e os arquivos do jogo em `public/models/`. Para regerar (só as animações usadas, uma malha por personagem, cores da marca nos vértices): `node tools/build-characters.mjs`. As cores das roupas ficam nesse script.
- **Áudio:** trilha e efeitos sintetizados em tempo real (Web Audio, `src/engine3d/audio.ts`), sem arquivos de som. O botão "Som" liga e desliga.
- **Celular:** instalável (abre em tela cheia e em pé), tela cheia ao jogar no Android, tela sempre acesa na partida, vibração curta na batida e ao conectar município (Android), aviso para girar o celular deitado. O modo 2 jogadores aparece só em tablet e computador.
- **Qualidade automática:** começa no nível médio, tenta o alto se o aparelho tiver folga e desce se ficar abaixo de 45 fps. O nível que funcionou fica salvo no aparelho.
- **Sem 3D:** em aparelho sem WebGL, aparece um aviso claro.

## Desempenho e cache offline

- **Cache offline:** no build de produção, um service worker (`public/sw.js`) guarda no aparelho tudo o que o jogo usou. Nas próximas visitas o jogo abre rápido e funciona mesmo sem rede. A página sempre busca a versão nova primeiro.
- **Referência medida (PC com GPU integrada, Chrome):** 1 jogador a 60 fps e cerca de 40 draw calls; 2 jogadores a 56 a 60 fps. Com a CPU desacelerada 4 vezes (simulando um celular intermediário), 1 jogador fica entre 52 e 60 fps. Falta medir em celulares reais (veja o roteiro).

## Supabase (ranking do evento)

O ranking está ligado ao projeto Supabase `cbznaalznrdozafaenxw` e guarda **só o nome** (sem contato, órgão ou cargo).

- **Configuração de produção:** `.env.production` (versionado) com a URL, a chave **publicável** (`sb_publishable_…`, pública por natureza, vai dentro do jogo) e o evento padrão `demonstracao`. Nunca coloque ali a chave secreta (`sb_secret_…` ou `service_role`).
- **Trocar o nome do evento** sem mexer no código: no GitHub, crie a Variable `VITE_EVENTO` (Settings > Secrets and variables > Actions) e rode o workflow de publicação. Ela tem prioridade sobre o `.env.production`.
- **Testes locais:** `.env.local` (fora do Git) com os mesmos valores e o evento `teste-conexao`, para não misturar com o ranking real.
- **Banco:** a estrutura vem de três arquivos em `supabase/migrations/`, rodados inteiros no SQL Editor, nessa ordem:
  1. `20261126000001_ranking_so_nome.sql` (já aplicada): tabela, regras e permissões.
  2. `20261209000001_ranking_envio_unico.sql`: permite ao jogo gravar o id de cada pontuação.
  3. `20261215000001_ranking_seguranca.sql`: regras do nome, termos bloqueados, ocultar linhas e freio contra envio em massa.

  Se precisar rodar de novo, rode os três, sempre nessa ordem. O jogo funciona antes do 2 e do 3, só sem essas proteções.
- **Projeto pausado:** no plano gratuito, o Supabase pausa o projeto depois de 7 dias sem uso e o endereço sai do ar. Restaure no painel antes de cada evento.

Como a segurança funciona: o visitante só consegue **gravar** nome, pontos, municípios, personagem, evento e duração, e só **ler** as colunas públicas do ranking. O banco recusa pontuação incoerente (municípios que não batem com os pontos, ou pontos acima do máximo possível para o tempo jogado). O nome precisa ter de 1 a 30 caracteres, sem espaço nas pontas, sem caracteres invisíveis ou que invertem a ordem do texto, e sem termos da lista de bloqueio (que pega variações como `p0rr4` ou `p o r r a`); se for recusado, o jogo pede outro nome na mesma tela. Mais de 120 envios por minuto do mesmo endereço de internet, ou 600 no total, recebem "muitos envios" e esperam na fila do aparelho; o banco guarda só um resumo do endereço, que é apagado na primeira gravação depois de 10 minutos. Cada pontuação entra numa fila no aparelho antes de ser enviada e leva um id gerado ali. Se a rede cair, demorar mais de 8 segundos ou a resposta se perder, a pontuação continua na fila e é reenviada ao abrir o jogo, quando a rede volta e a cada 30 segundos; o id impede que o reenvio crie uma linha repetida. Se o ranking não puder ser lido, a tela de fim avisa que ele não pôde ser carregado, em vez de mostrar um ranking vazio.

Moderação (no SQL Editor): o final de `20261215000001_ranking_seguranca.sql` traz os comandos para ver o topo de um evento com os pontos por segundo (ajuda a achar pontuação forjada), ocultar ou mostrar uma linha sem apagar, e bloquear um termo novo. O final de `20261126000001_ranking_so_nome.sql` traz como remover uma linha ou zerar um evento. Para apagar os testes de conexão: `delete from public.ranking where evento = 'teste-conexao';`

Limite conhecido: como o jogo roda no navegador, alguém com conhecimento técnico consegue enviar uma pontuação inventada que respeite as regras. A defesa prática no evento é olhar o topo do ranking e ocultar o que não fizer sentido.

## Publicar no GitHub Pages (configurado)

O workflow `.github/workflows/pages.yml` gera o build e publica a cada envio ao ramo `main`, em `https://jailtonraniere.github.io/alicerce-jogo/`. Para rodar de novo sem commit: **Actions > Publicar no GitHub Pages > Run workflow**. Depois de mudar as variáveis do Supabase, rode o workflow de novo: elas entram no momento do build.

Alternativa: a Vercel também funciona (`vercel.json` já define build, saída e cache). Importe o repositório e cadastre as mesmas três variáveis em Settings > Environment Variables.

## Como jogar

- **Celular:** deslize o dedo. Para os lados troca de pista, para cima pula, para baixo abaixa. Também há botões na tela.
- **Computador:** setas ou A D W S. Esc pausa.
- **2 jogadores (tablet e computador):** tela dividida. Jogador 1 usa A D W S; jogador 2 usa as setas. No tablet, cada um desliza na sua metade. Vence quem fizer mais pontos.
- **Coletar:** dados e indicadores (em ciano) viram pontos e municípios conectados. Coletar em sequência aumenta o combo; deixar um passar zera a sequência.
- **Desviar:** obstáculos em laranja (planilha solta, dado desatualizado, recurso parado). Pule os baixos, abaixe nos altos, troque de pista nos blocos.
- **Power-ups:** escudo, ímã e turbo.

## Estrutura

```
src/
  main.ts            telas em HTML (início, como jogar, pausa, fim, ranking) e recursos de celular
  engine.ts          contrato entre as telas e o motor
  engine3d/          motor 3D (Three.js): cenário, holograma do mapa, personagens, itens,
                     partículas, brilho, áudio, qualidade automática, placar, controles e pausa
  sim/               lógica do jogo sem desenho (pistas, colisões, pontuação, power-ups)
  config.ts          constantes, personagens, balanceamento (TUNING), barramento de eventos
  theme.ts           tokens de cor e fontes da marca
  supabase.ts        ranking (Supabase, com modo local e reenvio sem rede)
  audioUnlock.ts     libera o áudio no toque de JOGAR (necessário no iPhone)
  style.css          estilo das telas
supabase/migrations/ SQL do ranking
public/              favicon, logos (SVG), ícones do app, manifesto, personagens (models/), sw.js
assets-src/          arquivos originais dos personagens 3D
tools/               scripts para preparar e inspecionar os modelos 3D
docs/                roteiro de teste no celular
```

## Personalização rápida

- **Cores e fontes:** `src/theme.ts` e `src/style.css`.
- **Dificuldade, pontos, power-ups:** `src/config.ts` (objeto `TUNING`). Se mudar `pointsPerMunicipio`, ajuste a regra `ranking_municipios_coerentes` na migração.
- **Personagens:** `src/config.ts` (lista `CHARACTERS`) e `tools/build-characters.mjs`.
- **Logo:** `public/logo/` (veja `LEIA-ME.txt`).

## Observações

- Linguagem e tom seguem o padrão institucional da Alicerce: sóbrio, sem travessões, sem gamificar beneficiários nem trivializar recurso público.
- Acessibilidade: alto contraste, botões grandes, `prefers-reduced-motion` respeitado, opção de som.
- O antigo jogo 2D (Phaser) foi removido em novembro de 2026 e continua no histórico do Git.

## Checklist antes do evento

- [x] Logos oficiais em `public/logo/` e símbolo trocado na tela de início.
- [x] Supabase configurado e migração aplicada.
- [ ] `VITE_EVENTO` com o nome do evento (Variable no GitHub) e workflow rodado de novo.
- [ ] Roteiro de teste feito num Android intermediário e num iPhone ([docs/roteiro-teste-celular.md](docs/roteiro-teste-celular.md)).
- [ ] Nos aparelhos do estande: jogo aberto uma vez com Wi-Fi, para ficar guardado no cache offline.
- [ ] QR code gerado apontando para o endereço publicado.
- [ ] Tela/telão do estande com o ranking aberto (a tela de fim mostra o ranking do evento).

## Créditos

- Personagens 3D: [Quaternius](https://quaternius.com), pacotes Ultimate Modular Men e Ultimate Modular Women, licença CC0 1.0. Arquivos obtidos pelo [Poly Pizza](https://poly.pizza/u/Quaternius).
- Motor 3D: [Three.js](https://threejs.org) (MIT).
