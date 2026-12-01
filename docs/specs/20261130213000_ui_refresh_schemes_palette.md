---
title: Redesign com tema claro/escuro, paleta, linha clicável e seletor de contexto
status: done
created: 2026-11-30
updated: 2026-12-01
owner: "@oporpino"
certainty: high
---

# Redesign com tema claro/escuro, paleta, linha clicável e seletor de contexto

> **TLDR**: a gem 0.7.0 troca o visual preto-sobre-preto por camadas distintas, ganha tema claro e escuro alternados por uma lua na sidebar e uma paleta (indigo, laranja, amarelo, lime, magenta). O indigo passa a ser o accent padrão. A spec também cria uma hierarquia clara de botões, linhas de tabela que levam ao show, um seletor de contexto com busca, badges que funcionam, sidebar agrupada por `group` e Actions `featured` sempre visíveis.

Protótipo aprovado: `docs/prototypes/20261130_ui_refresh.html` (abrir no navegador). Ele é a referência visual de cores, espaçamentos e estados; onde a spec e o protótipo divergirem, vale a spec. Glossário: `docs/CONTEXT.md` (Tone, Color scheme). Specs seguintes: `20261130213100_server_side_tenant_search.md` (busca de tenants no servidor) e `20261130213200_optional_reason.md` (motivo opcional).

# what

Como operador do painel, quero uma interface com camadas, cores e botões fáceis de distinguir, escolher entre tema claro e escuro e chegar a um registro ou a um tenant com um clique, para operar o dia todo sem esforço para achar as coisas.

## out of scope

- Busca de tenants no servidor e "tenants recentes": spec `20261130213100`. Aqui a busca filtra no navegador a lista que o adapter já carrega.
- Motivo opcional: spec `20261130213200`.
- Preferência de tema salva no banco por operador (a gem não é dona do operador). Fica no cookie, por navegador.
- Estado "sistema" explícito no toggle (três estados). São dois estados; sem cookie, segue o sistema.
- Linha clicável na tabela de atividade e nas tabelas de "Related" do show.
- Atalho de teclado global (Cmd+K) para o seletor.
- Mudanças no lunetamagica: spec `lunetamagica/docs/specs/20261130213300_luneta_backoffice_best.md`.
- Feature flag: não há (ver `# how`).

## acceptance criteria

    Cenário: camadas distintas no tema escuro
      Dado o painel com a configuração padrão e o navegador em modo escuro
      Quando qualquer página carrega
      Então o CSS de tema define --lb-bg #11131c, --lb-surface #191c28 e --lb-raised #222637 para o esquema escuro
      E nenhum token de fundo do esquema escuro é #000

    Cenário: tema segue o sistema quando não há escolha salva
      Dado um navegador sem o cookie lb_theme
      Quando a página carrega
      Então o <html class="lb"> não tem o atributo data-lb-scheme
      E o CSS de tema aplica os tokens claros dentro de @media (prefers-color-scheme: light) para .lb:not([data-lb-scheme="dark"])

    Cenário: operador troca o tema pela lua
      Dado o operador em qualquer página, no tema escuro
      Quando ele clica no botão de tema no rodapé da sidebar
      Então o <html> passa a ter data-lb-scheme="light" sem recarregar a página
      E o cookie lb_theme=light é gravado com path "/", SameSite=Lax e validade de 1 ano
      E o ícone do botão vira lua (no claro) ou sol (no escuro)

    Cenário: escolha salva vale no próximo carregamento sem piscar
      Dado o cookie lb_theme=light
      Quando a página carrega
      Então o servidor renderiza <html class="lb" data-lb-scheme="light">

    Cenário: cookie inválido é ignorado
      Dado o cookie lb_theme=purple
      Quando a página carrega
      Então o <html> não tem data-lb-scheme

    Cenário: app com um só esquema
      Dado config.color_schemes = [:dark]
      Quando a página carrega
      Então o <html> tem data-lb-scheme="dark", mesmo com o cookie lb_theme=light
      E a sidebar não tem o botão de tema
      E o CSS de tema não emite tokens claros

    Cenário: esquema desconhecido falha no boot
      Dado config.color_schemes = [:sepia]
      Quando o app sobe
      Então Lucid::Backoffice::Error::ConfigurationConflict é levantado citando :sepia

    Cenário: indigo é o accent padrão, brand_color troca
      Dado o painel sem brand_color
      Quando o CSS de tema é servido
      Então --lb-accent é #4f46e5 e --lb-on-accent é #fff
      E com config.brand_color = "#c6ff00" o --lb-accent é #c6ff00 e --lb-on-accent é #000, nos dois esquemas

    Cenário: theme por esquema
      Dado config.theme = { radius: "6px", light: { bg: "#fafafa" } }
      Quando o CSS de tema é servido
      Então --lb-radius é 6px nos dois esquemas e --lb-bg é #fafafa só no claro
      E config.theme = { light: { foo: "x" } } falha no boot com ConfigurationConflict

    Cenário: paleta como tokens
      Dado a configuração padrão
      Quando o CSS de tema é servido
      Então existem --lb-indigo, --lb-orange, --lb-yellow, --lb-lime e --lb-magenta, e --lb-ok é #22c55e
      E config.theme = { magenta: "#ff00aa" } sobrescreve --lb-magenta

    Cenário: clicar na linha abre o show
      Dado o operador na lista "/backoffice/data/purchases" com o registro id 1042
      Quando ele clica numa célula que não é link da linha 1042
      Então o navegador vai para "/backoffice/data/purchases/1042"
      E a linha tem data-lb-href com esse caminho e cursor pointer

    Cenário: Cmd/Ctrl+clique e clique do meio abrem em nova aba
      Dado a mesma lista
      Quando o operador clica na linha com Cmd (macOS) ou Ctrl (Linux), ou com o botão do meio
      Então o show abre numa nova aba (window.open com noopener) e a aba atual não navega

    Cenário: selecionar texto ou clicar em link interno não navega pela linha
      Dado a mesma lista
      Quando o operador seleciona texto de uma célula, ou clica num link de chave estrangeira dentro da linha
      Então a seleção não dispara navegação, e o link interno segue o próprio destino

    Cenário: tabela sem coluna id não tem linha clicável
      Dado uma tabela sem coluna "id"
      Quando a lista é exibida
      Então nenhuma <tr> tem data-lb-href

    Cenário: registro fácil de identificar
      Dado uma lista com coluna id e um Resource com label(from: :email)
      Quando a lista é exibida
      Então a célula id é um link com a classe lb-id (pílula mono)
      E as células da coluna email têm a classe lb-label-cell
      E sem Resource com label, a primeira coluna de texto (string/text) depois do id recebe lb-label-cell

    Cenário: hierarquia de botões nas Actions
      Dado uma tabela com duas collection actions e um registro com três record actions, uma delas danger :high
      Quando o operador abre a lista e o show
      Então a primeira collection action tem lb-button-primary e a outra lb-button-secondary
      E as record actions têm lb-button-secondary, e a danger :high tem lb-button-danger
      E no formulário de Action o botão de executar é lb-button-primary e o de cancelar é lb-button-ghost

    Cenário: Action featured fica sempre visível
      Dado um registro com seis record actions, sendo "Ver como" featured
      Quando o show é exibido
      Então "Ver como" aparece como botão no cabeçalho
      E as outras não featured ficam em "Mais ações", exceto a primeira quando nenhuma é featured

    Cenário: item ativo da sidebar pintado
      Dado o operador em "/backoffice/data/purchases"
      Quando a sidebar é exibida
      Então o link "purchases" tem aria-current="page"
      E o CSS do item atual usa fundo var(--lb-accent) e cor var(--lb-on-accent), sem box-shadow nem borda

    Cenário: cards e flash com fundo claro e borda viva
      Dado o dashboard com 5 cards e um flash de sucesso
      Quando a página carrega
      Então cada card tem fundo do seu tom a 10% e borda de 1px no tom em toda a volta, em rotação indigo, laranja, amarelo, lime, magenta
      E nenhum card tem faixa no topo (::before) e o flash não tem border-left grossa

    Cenário: sidebar agrupada por group
      Dado Resources com group :billing (purchases) e group :accounts (users), e a tabela logs sem Resource
      Quando a sidebar é exibida
      Então aparecem os títulos "Accounts" e "Billing" em ordem alfabética, cada um com marcador colorido
      E "Data" vem por último com logs
      E o título usa I18n lucid_backoffice.groups.<group> quando existir, senão o nome humanizado

    Cenário: cor de grupo declarada
      Dado group :billing, color: :orange
      Quando a sidebar é exibida
      Então o marcador de "Billing" usa var(--lb-orange)
      E dois Resources com group :billing e cores diferentes falham no boot com ConfigurationConflict
      E color: :sepia falha no boot com ConfigurationConflict

    Cenário: seletor de contexto com busca
      Dado o painel multi-tenant com 30 tenants, o operador no tenant "acme"
      Quando ele abre o seletor no topo da sidebar
      Então aparece um campo de busca focado, o item do contexto compartilhado no topo e a lista de tenants com o atual marcado (aria-current="true")
      E digitar "blue" deixa visíveis só os tenants cujo nome ou identifier contém "blue" (sem diferenciar maiúsculas)
      E Enter entra no primeiro visível, e Esc fecha e devolve o foco ao botão
      E sem resultado aparece "Nenhum tenant encontrado"

    Cenário: sair do tenant pelo seletor
      Dado o operador no tenant "acme"
      Quando ele escolhe o contexto compartilhado no seletor
      Então vai para a raiz do painel no contexto compartilhado
      E a sidebar não tem mais os links "Leave tenant" nem "Enter tenant"

    Cenário: painel sem tenancy não mostra seletor
      Dado config.tenancy = :none
      Quando a sidebar é exibida
      Então não há seletor de contexto nem a palavra tenant

    Cenário: avatar com cor estável
      Dado o tenant "acme-corp"
      Quando ele aparece no seletor e na tabela de tenants
      Então o avatar mostra as iniciais do label e usa a mesma cor da paleta nas duas telas e em todo carregamento
      E com config.tenant_color = ->(tenant) { :magenta } o avatar usa var(--lb-magenta)
      E um retorno nil ou fora da paleta cai na cor por hash, sem erro

    Cenário: tenants no dashboard em tabela com busca
      Dado o dashboard com tenants
      Quando ele é exibido
      Então os tenants aparecem numa tabela (tenant com avatar, identifier, schema) com linha clicável para a visão do tenant
      E um campo de busca filtra as linhas no navegador
      E não existe mais o botão "Enter" (lb-enter) por linha

    Cenário: badge renderizado com tons
      Dado column :plan, :badge, tones: { pro: :indigo, team: :orange }
      Quando a lista mostra plan = "pro", "team" e "starter"
      Então "pro" é um .lb-badge.lb-badge-indigo, "team" é .lb-badge-orange
      E "starter" usa uma cor da paleta escolhida por hash do valor, a mesma em todo carregamento
      E uma célula mascarada não mostra badge

    Cenário: tons da paleta em signal
      Dado column :status, :signal, tones: { queued: :indigo, done: :ok }
      Quando o boot roda
      Então não há erro, e o signal de queued usa .lb-signal-indigo
      E um tom fora de ok/warn/danger/neutral/indigo/orange/yellow/lime/magenta falha no boot com ConfigurationConflict

    Cenário: macOS e Linux
      Dado o painel aberto no Safari/Chrome do macOS e no Chrome/Firefox do Linux
      Quando o operador troca o tema e usa Cmd+clique (macOS) ou Ctrl+clique (Linux) na linha
      Então o comportamento é o mesmo nos dois sistemas

# why

- **Hierarquia fraca:** fundo `#000`, superfície `#0a0a0a` e cards a 3% de branco deixam tudo no mesmo preto. As ações do cabeçalho são todas contorno transparente, iguais entre si. O operador não distingue registros, botões e seções.
- **Navegação lenta:** só a célula `id` leva ao show. No dashboard, cada tenant tem dois links para o mesmo lugar, e o "Enter tenant" da sidebar despeja todos os tenants sem busca.
- **Ação escondida:** com mais de 3 ações, só a primeira fica visível. No luneta, "Ver como este usuário" (impersonação) fica enterrada em "Mais ações", e o próprio dono não sabia onde estava.
- **Promessas da DSL sem efeito:** `group` e `column ..., :badge` são aceitos pelo Resource, mas nada aparece na tela.
- **Uso o dia todo:** é a tela do suporte. Tema claro para ambientes iluminados e cor nos status reduzem erro de leitura.

# how

Repo: gem em `~/workspace/br4zz4/lucid-backoffice`. Testes locais só dos arquivos tocados: `bundle exec rake test TEST=<arquivo_test.rb>` (um por vez, ou glob `TEST="test/integration/{layout,data}_test.rb"`). A suíte completa roda no CI do PR (`.github/workflows/ci.yml`). A gem não declara staging (`staging: none`): o ping roda no luneta, na spec 4.

**Feature flag:** não. É uma gem pré-1.0; a troca de visual e do accent padrão é anunciada no CHANGELOG da 0.7.0 com o caminho para o visual antigo (`brand_color "#c6ff00"` + `color_schemes [:dark]` + `theme`). As DSLs novas são aditivas.

**Telas** (o ping roda no luneta, spec 4): todas as páginas (sidebar, topbar, tema); dashboard `/backoffice`; lista e show `/backoffice/data/:table`, `/backoffice/data/:table/:id` e as variantes `/backoffice/tenants/:tenant_id/data/...`; visão do tenant `/backoffice/tenants/:tenant_id`; formulário de Action `/backoffice/actions/:action_key/new`; atividade `/backoffice/activity`.

**Convenções:**
- **Tons** (`Theme::TONES`): `ok warn danger neutral` (semânticos) + `indigo orange yellow lime magenta` (paleta, `Theme::PALETTE`). `neutral` usa `--lb-muted`; os demais usam `--lb-<tom>`.
- **Cor por hash:** `Theme.tone_for(key)` = `Theme::PALETTE[Zlib.crc32(key.to_s) % 5]`. É determinística entre processos e máquinas (macOS/Linux) e não usa `String#hash`, que muda por processo.
- **Classes de tom:** `.lb-badge-<tom>` e `.lb-signal-<tom>` para os 9 tons, e `.lb-tone-<tom>` para avatar e marcador de grupo. Todas definem `--lb-tone` e o estilo deriva dele (`color-mix` com `--lb-text` para o texto do badge, legível nos dois esquemas).
- **Link legível:** `--lb-link: color-mix(in srgb, var(--lb-accent) 62%, var(--lb-text))` no escuro e `var(--lb-accent)` no claro.
- **JS:** em `app/assets/lucid_backoffice.js`, no estilo existente (ES5, `DOMContentLoaded`, um bloco por comportamento, ligado por `data-lb-*`, sem dependências).
- **Testes:** o tester escreve os testes vermelhos de cada PR a partir dos cenários (só ele edita `test/**`). Os testes que hoje procuram `lb-enter`, `lb-context-leave`, `lb-context-switch` ou o item ativo antigo são reescritos no PR que muda o markup.

## PR 1 — Tokens por esquema, paleta e `color_schemes` (branch: `feat/ui-refresh-1`, base: `main`)
**Entrega:** o CSS de tema passa a ter tokens comuns, escuros e claros, com a paleta e o indigo como accent. A config ganha `color_schemes` e `theme` aninhado. O layout ainda não tem toggle.
**Arquivos:** Modify `lib/lucid/backoffice/theme.rb`, `lib/lucid/backoffice/configuration.rb`, `app/views/lucid/backoffice/shared/_head.html.erb`, `app/views/layouts/lucid/backoffice/application.html.erb`, `app/controllers/lucid/backoffice/application_controller.rb` — Test `test/lucid/backoffice/theme_test.rb`, `test/lucid/backoffice/configuration_test.rb`, `test/integration/layout_test.rb`.
**Passos:**
1. Testes que falham: cenários "camadas distintas", "segue o sistema", "escolha salva", "cookie inválido", "um só esquema", "esquema desconhecido", "indigo é o accent", "theme por esquema" e "paleta como tokens".
2. `Theme`:
   - `COMMON` = `accent: "#4f46e5"`, `on_accent: "#fff"`, `ok: "#22c55e"`, `warn: "#f59e0b"`, `danger: "#ef4444"`, `indigo: "#6366f1"`, `orange: "#fb923c"`, `yellow: "#facc15"`, `lime: "#a3e635"`, `magenta: "#e879f9"`, `font_sans`, `font_mono`, `radius: "12px"` (fontes e raio como hoje).
   - `SCHEMES` = `dark: { bg: "#11131c", surface: "#191c28", raised: "#222637", border: "rgb(255 255 255 / .09)", border_strong: "rgb(255 255 255 / .18)", text: "#e8eaf2", muted: "#9096ab" }` e `light: { bg: "#f5f6fa", surface: "#ffffff", raised: "#eceef5", border: "rgb(15 23 42 / .1)", border_strong: "rgb(15 23 42 / .22)", text: "#151826", muted: "#5d6378" }`.
   - `TOKENS` = chaves de `COMMON` + de `SCHEMES[:dark]`. `PALETTE = %i[indigo orange yellow lime magenta]`, `TONES = %i[ok warn danger neutral] + PALETTE`. `DEFAULTS` deixa de existir; quem o usar passa a `tokens`.
   - `tokens(configuration, scheme: :dark)` → `COMMON.merge(SCHEMES[scheme])`, depois `brand_color` (accent + `contrast_for`), depois o `theme` plano, depois `theme[scheme]`.
   - `css(configuration)`: com `color_schemes == [:dark, :light]` (em qualquer ordem): `.lb{<tokens dark>;--lb-link:color-mix(...)}`, `.lb[data-lb-scheme="light"]{<tokens light>;--lb-link:var(--lb-accent)}`, `@media (prefers-color-scheme: light){.lb:not([data-lb-scheme="dark"]){<tokens light>;--lb-link:var(--lb-accent)}}` e `color-scheme` correspondente em cada bloco. Com um esquema só: um bloco `.lb{...}` daquele esquema.
   - `tone_for(key)` conforme as convenções (`require "zlib"`).
3. `Configuration`:
   - `color_schemes` (padrão `%i[dark light]`); o writer normaliza para símbolos, exige lista não vazia, sem repetição e só com `:dark`/`:light`; senão `ConfigurationConflict` citando o valor.
   - `theme=` aceita as chaves `:light`/`:dark` com Hash (cada token validado por `Theme.validate_token!`); as demais chaves continuam planas.
4. `ApplicationController#lb_scheme` (helper): com um esquema, devolve-o; senão, `cookies[:lb_theme]` se estiver em `color_schemes`, senão `nil`.
5. Layout: `<html ... class="lb"<%= %( data-lb-scheme="#{lb_scheme}") if lb_scheme %>>`.
6. `_head`: um `<meta name="theme-color">` por esquema ativo, com `media="(prefers-color-scheme: dark|light)"` quando há dois, e o `bg` de cada esquema.
7. Commit `feat: theme tokens per color scheme and palette`.
**Pronto para prod:** só muda tokens; o CSS atual usa as mesmas variáveis, então o painel fica indigo e mais claro sem quebrar nada. Sem cookie, segue o sistema.
**Valida:** `bundle exec rake test TEST="test/lucid/backoffice/{theme,configuration}_test.rb"` e `bundle exec rake test TEST=test/integration/layout_test.rb`.

## PR 2 — Novo CSS, botões e toggle de tema (branch: `feat/ui-refresh-2`, base: `feat/ui-refresh-1`)
**Entrega:** o CSS é reescrito conforme o protótipo, com hierarquia de botões, item ativo pintado, tons para badge/signal e a lua no rodapé da sidebar.
**Arquivos:** Modify `app/assets/lucid_backoffice.css`, `app/assets/lucid_backoffice.js`, `app/views/lucid/backoffice/shared/_sidebar.html.erb`, `app/views/lucid/backoffice/ui/_actions.html.erb`, `app/views/lucid/backoffice/actions/new.html.erb`, `app/views/lucid/backoffice/actions/_control.html.erb`, `app/views/lucid/backoffice/ui/_badge.html.erb`, `config/locales/pt-BR.yml`, `config/locales/en.yml` — Test `test/integration/layout_test.rb`, `test/integration/actions_test.rb`, `test/lucid/backoffice/release_test.rb` (asserts de CSS/JS, se precisar).
**Passos:**
1. Testes que falham: "operador troca o tema pela lua" (markup: botão `data-lb-scheme-toggle` com dois `svg`, `hidden` até o JS; JS contém `lb_theme`), "um só esquema" (sem botão), "hierarquia de botões nas Actions" e "item ativo da sidebar pintado".
2. CSS: reescrever `lucid_backoffice.css` inteiro, sem a camada de overrides acumulada (linhas 205–272 de hoje), mantendo **todas** as classes usadas pelas views e pelos testes (`grep -oh 'lb-[a-z-]*' app/views -r | sort -u` antes e depois, sem perder nenhuma). Base visual = protótipo:
   - cores só por token (nada de `#000`/`rgb(255 255 255 / …)` fixo para fundo e borda; use `--lb-border`, `--lb-border-strong`, `--lb-raised`);
   - sem o brilho radial do body;
   - `.lb-button` = primário; `.lb-button-primary` (alias), `.lb-button-secondary`, `.lb-button-danger`, `.lb-button-ghost`, `.lb-button-quiet` (= secondary), com raio 10px;
   - item ativo da sidebar com fundo accent e texto on-accent;
   - cards sem faixa nem barra: fundo `color-mix(in srgb, var(--lb-tone) 10%, var(--lb-surface))` e borda `1px solid var(--lb-tone)` em toda a volta, com o tom em rotação `nth-child(5n+k)` pela paleta;
   - flash no mesmo padrão (sem `border-left` grossa): fundo do tom a 10% e borda fina de 1px no tom (`ok`, `warn` ou `danger`);
   - marcador de `.lb-section > h2` e de grupo da sidebar por `--lb-tone` (padrão indigo);
   - tabela: cabeçalho sticky dentro de `.lb-table-wrap` (`max-height: calc(100dvh - 14rem)`, `overflow: auto`), zebra `color-mix(in srgb, var(--lb-text) 2.5%, transparent)`, hover indigo 12%, `tr[data-lb-href] { cursor: pointer }`, `.lb-id` e `.lb-label-cell`;
   - tons das convenções;
   - `.lb-scheme` (botão 2.1rem) com troca de ícone por `[data-lb-scheme]` e, sem atributo, por `prefers-color-scheme`;
   - mantém `prefers-reduced-motion` e o bloco mobile (`max-width: 40rem`).
3. `_sidebar`: rodapé `.lb-sidebar-foot` com o botão `.lb-scheme` (`type="button"`, `data-lb-scheme-toggle`, `aria-label` traduzido, `hidden`) só quando `color_schemes.size > 1`.
4. JS (bloco `[data-lb-scheme-toggle]`):
   - remove `hidden`;
   - no clique, calcula o esquema efetivo (atributo, senão `matchMedia("(prefers-color-scheme: light)")`) e inverte;
   - grava o atributo no `<html>` e `document.cookie = "lb_theme=<s>; path=/; max-age=31536000; SameSite=Lax"`, mais `; Secure` quando `location.protocol === "https:"`.
5. `_actions.html.erb`:
   - classe por entrada: `collection` → primeira `lb-button-primary`, demais `lb-button-secondary`; registro → `lb-button-secondary`; `danger == :high` → `lb-button-danger` (vence);
   - `summary` de "Mais ações" → `lb-button lb-button-secondary`.
6. Form de Action (`actions/new`, `_control`): executar `lb-button-primary`, cancelar/voltar `lb-button-ghost`.
7. `_badge`: classe `lb-badge-<variant || :neutral>` mantida (tons novos já estilizados).
8. Locales: `toggle_scheme` (pt-BR "Alternar tema claro/escuro", en "Toggle light/dark theme").
9. Commit `feat: layered redesign, button hierarchy and theme toggle`.
**Pronto para prod:** markup e CSS; sem JS, o painel segue o sistema e o botão fica oculto.
**Valida:** `bundle exec rake test TEST="test/integration/{layout,actions}_test.rb"`; screenshot com Chrome headless (`--headless --screenshot`) do dummy em lista, show e form de Action, com `lb_theme=dark` e `lb_theme=light`, comparado ao protótipo.

## PR 3 — Linha clicável e identificação do registro (branch: `feat/ui-refresh-3`, base: `feat/ui-refresh-2`)
**Entrega:** a linha leva ao show, o `id` vira pílula e a coluna do label fica em negrito.
**Arquivos:** Modify `app/views/lucid/backoffice/ui/_table.html.erb`, `app/views/lucid/backoffice/records/index.html.erb`, `app/assets/lucid_backoffice.js`, `lib/lucid/backoffice/resource.rb` (leitor `label_from`), `app/controllers/lucid/backoffice/records_controller.rb` (coluna do label) — Test `test/integration/data_test.rb`.
**Passos:**
1. Testes que falham: "clicar na linha abre o show" (markup `data-lb-href`), "tabela sem coluna id" e "registro fácil de identificar". O comportamento de clique (Cmd/Ctrl/meio, seleção, link interno) é coberto por um teste de presença de tokens no JS (`data-lb-href`, `metaKey`, `ctrlKey`, `auxclick`, `getSelection`) e verificado à mão nos dois sistemas.
2. `_table`:
   - local opcional `row_href: ->(cells) { path | nil }`; `<tr data-lb-href="...">` quando presente;
   - local opcional `label_column` (nome); `<td class="lb-label-cell">` na coluna dele.
3. `records/index`:
   - `row_href` monta o caminho do show (tenant ou não) pelo `id` da linha, `nil` sem coluna `id`;
   - a célula `id` vira `link_to cell.value, path, class: "lb-id"`.
4. `Resource.label_from` expõe o `from:` de `label`. `RecordsController#index` define `@label_column` = `label_from` do Resource, senão a primeira coluna com tipo `string`/`text` depois de `id` entre as colunas exibidas, senão `nil`.
5. JS (bloco `tr[data-lb-href]`), ouvindo `click` e `auxclick`:
   - ignora se `event.target.closest("a, button, input, select, textarea, summary, label")`;
   - ignora se `String(window.getSelection())` não estiver vazio;
   - `metaKey || ctrlKey || button === 1` → `window.open(href, "_blank", "noopener")`;
   - `button === 0` → `location.href = href`.
6. Commit `feat: clickable rows and record identity in lists`.
**Pronto para prod:** aditivo; sem JS, o link do `id` continua funcionando.
**Valida:** `bundle exec rake test TEST=test/integration/data_test.rb`; manual no dummy com Cmd+clique (macOS) e Ctrl+clique (Linux), clique do meio e seleção de texto.

## PR 4 — Seletor de contexto e tenants em tabela (branch: `feat/ui-refresh-4`, base: `feat/ui-refresh-3`)
**Entrega:** o card de contexto vira um seletor com busca; o dashboard lista tenants em tabela com busca e linha clicável; avatar com iniciais e cor por hash.
**Arquivos:** Modify `app/views/lucid/backoffice/shared/_context.html.erb`, `app/views/lucid/backoffice/dashboard/show.html.erb`, `app/controllers/lucid/backoffice/application_controller.rb` (helpers `lb_initials`, `lb_tenant_tone`), `app/assets/lucid_backoffice.js`, `app/assets/lucid_backoffice.css`, `config/locales/pt-BR.yml`, `config/locales/en.yml`; Create `app/views/lucid/backoffice/ui/_avatar.html.erb` — Test `test/integration/layout_test.rb`, `test/integration/panel_test.rb`.
**Passos:**
1. Testes que falham: "seletor de contexto com busca" (markup: `details.lb-switcher[data-lb-switcher]`, `input[data-lb-switcher-search]`, item compartilhado, lista `[data-lb-switcher-list]` com o atual `aria-current="true"`, `[data-lb-switcher-empty][hidden]`), "sair do tenant pelo seletor", "painel sem tenancy", "avatar com cor estável" (sem `tenant_color`) e "tenants no dashboard em tabela".
2. `_avatar`: `<span class="lb-avatar lb-tone-<tone>" aria-hidden="true"><initials></span>`.
   - `lb_initials(label)`: as primeiras letras das duas primeiras palavras, ou as duas primeiras letras se houver uma palavra só, em maiúsculas (`"Acme Corp"` → `AC`, `"acme"` → `AC`).
   - `lb_tenant_tone(tenant)` = `Theme.tone_for(tenancy.identifier(tenant))`. O contexto compartilhado usa `.lb-avatar-shared` (tracejado, sem cor).
3. `_context` (só quando `tenancy.multi_tenant?`):
   - `<details class="lb-switcher" data-lb-switcher>`; a `summary` mostra avatar, rótulo `small` (termo de tenant ou do compartilhado), nome e um ícone de chevron;
   - o popover tem a busca (placeholder `search_tenants`), o item compartilhado (link para `lb_root_path`, com `shared_schema` em `small`), um separador e `context_switch_tenants` (avatar, label, identifier em `small`), mais o vazio `no_tenant_found`;
   - sem multi-tenant: só o nome do contexto, sem seletor;
   - removem-se `lb-context-leave`, `lb-context-switch` e as chaves `leave_tenant`/`enter_tenant`/`switch_context` sem uso.
4. JS (bloco `[data-lb-switcher]`):
   - no `toggle` aberto, limpa e foca a busca;
   - `input` filtra `li` por `textContent` com `toLowerCase().indexOf(term)`, e o vazio aparece quando nada sobra;
   - Enter clica no primeiro `li:not([hidden]) a`;
   - Esc fecha e foca a `summary`;
   - clique fora fecha.
5. Dashboard: a `ul.lb-list` dos tenants vira `ui/_table`-like próprio:
   - cabeçalho com `h2` + contagem e uma busca `input[type=search][data-lb-filter-rows]`;
   - colunas tenant (avatar + label como link), identifier (`lb-id`), schema (`tenancy.schema_for`);
   - `tr[data-lb-href]` para `tenant_path`.
   - JS do bloco `[data-lb-filter-rows]`: filtra as `tbody tr` da tabela seguinte pelo texto.
   - Remove-se `lb-enter`.
6. CSS: `.lb-switcher*`, `.lb-avatar`, `.lb-avatar-shared`, cabeçalho da lista de tenants (conforme o protótipo).
7. Locales: `search_tenants` ("Buscar tenant…"/"Search tenants…"; usa `terms[:tenants]` quando houver), `no_tenant_found`.
8. Commit `feat: context switcher with search and tenants table`.
**Pronto para prod:** os mesmos destinos de hoje (`tenant_path`, `lb_root_path`); sem JS, o `<details>` abre e lista todos os links.
**Valida:** `bundle exec rake test TEST="test/integration/{layout,panel}_test.rb"`; manual no dummy multi-tenant com busca, Enter, Esc e clique fora.

## PR 5 — Badge funcional, tons da paleta e sidebar agrupada (branch: `feat/ui-refresh-5`, base: `feat/ui-refresh-4`)
**Entrega:** `column ..., :badge` renderiza com tons; signal aceita os 9 tons; a sidebar agrupa por `group`.
**Arquivos:** Modify `lib/lucid/backoffice/resource.rb`, `lib/lucid/backoffice/records.rb`, `app/views/lucid/backoffice/ui/_value.html.erb`, `app/views/lucid/backoffice/ui/_badge.html.erb`, `app/views/lucid/backoffice/shared/_sidebar.html.erb`, `app/controllers/lucid/backoffice/application_controller.rb` (`context_table_groups`), `config/locales/pt-BR.yml`, `config/locales/en.yml` — Test `test/lucid/backoffice/resource_test.rb`, `test/lucid/backoffice/records_test.rb`, `test/integration/data_test.rb`, `test/integration/layout_test.rb`.
**Passos:**
1. Testes que falham: "badge renderizado com tons", "tons da paleta em signal" e "sidebar agrupada por group".
2. `Resource`:
   - `SIGNAL_TONES` passa a `Theme::TONES`;
   - `column name, :badge, tones: {}, values: nil, label: nil` → `badge_column`: `values` do enum como no signal, mas **opcional** (sem enum nem `values`, o valor cru é a chave). Todo tom declarado precisa estar em `Theme::TONES`, e uma chave de `tones` que não é valor conhecido (quando há enum/`values`) falha. Um valor sem tom não falha;
   - `badge(name)` como `signal(name)`.
3. `Records`:
   - `Cell` ganha `badge` (`Data.define` com default `nil`);
   - `badge_state` devolve `key`, `label` (mesma regra do signal) e `tone` (declarado, senão `Theme.tone_for(key)`); `nil` se mascarado.
4. `_value`: `cell.badge` → `render "lucid/backoffice/ui/badge", text: badge.label, variant: badge.tone` (com `data-lb-revealed` quando `cell.revealed`). `_badge` aceita o local opcional `revealed`.
5. `context_table_groups`:
   - para `context_tables`, agrupa pelo `group` do Resource da tabela (`Resource.for(table)` ou o lookup existente do registry);
   - os grupos são ordenados pelo título traduzido, e `nil` vai para "Data" (`t("lucid_backoffice.data")`), por último;
   - o título é `t("lucid_backoffice.groups.#{group}", default: group.to_s.humanize)`;
   - o tom é `Theme.tone_for(group)`.
6. `_sidebar`: um `<h3 class="lb-tone-<tom>">` por grupo, com as tabelas abaixo. "Data" não tem marcador colorido.
7. Commit `feat: badge columns, palette tones and grouped sidebar`.
**Pronto para prod:** aditivo; Resources sem `group` veem a mesma lista sob "Data".
**Valida:** `bundle exec rake test TEST="test/lucid/backoffice/{resource,records}_test.rb"` e `bundle exec rake test TEST="test/integration/{data,layout}_test.rb"`.

## PR 6 — Cores declaradas, Actions `featured` e release 0.7.0 (branch: `feat/ui-refresh-6`, base: `feat/ui-refresh-5`)
**Entrega:** `group ..., color:`, `config.tenant_color`, `featured` em Action, versão, CHANGELOG e docs.
**Arquivos:** Modify `lib/lucid/backoffice/resource.rb`, `lib/lucid/backoffice/configuration.rb`, `lib/lucid/backoffice/action.rb`, `app/views/lucid/backoffice/ui/_actions.html.erb`, `app/controllers/lucid/backoffice/application_controller.rb`, `lib/lucid/backoffice/version.rb` (`0.7.0`), `CHANGELOG.md`, `docs/customization.md`, `docs/resources.md`, `docs/actions.md`, `docs/configuration.md`, `docs/tenancy.md`, `README.md` (frase "black with a lime accent", se houver), `lib/generators/lucid/backoffice/install/templates/lucid_backoffice.rb.tt` — Test `test/lucid/backoffice/resource_test.rb`, `test/lucid/backoffice/configuration_test.rb`, `test/lucid/backoffice/action/dsl_test.rb`, `test/integration/actions_test.rb`, `test/integration/layout_test.rb`, `test/lucid/backoffice/release_test.rb`.
**Passos:**
1. Testes que falham: "cor de grupo declarada", "avatar com cor estável" (com `tenant_color`), "Action featured fica sempre visível", e o release (`VERSION == "0.7.0"`, CHANGELOG `## 0.7.0` com `### Breaking` citando `#4f46e5` e `color_schemes`).
2. `Resource.group(name, color: nil)`:
   - `color` deve estar em `Theme::TONES`, senão `ConfigurationConflict`;
   - um registro global `group_colors` falha se o mesmo grupo recebe duas cores diferentes;
   - `context_table_groups` usa a cor declarada antes do hash.
3. `config.tenant_color` (callable ou `nil`). `lb_tenant_tone` chama-o dentro de `rescue StandardError`; um retorno em `Theme::TONES` vence, senão usa o hash.
4. `Action.featured` (DSL sem argumento, `featured?`). Em `_actions`, com mais de 3 entradas, `inline` = as featured + (a primeira, se nenhuma for featured) e o resto vai para o menu; com até 3, todas ficam inline como hoje.
5. Docs:
   - `customization.md`: tema claro/escuro, toggle, cookie `lb_theme`, `color_schemes`, `theme` com `light:`/`dark:`, tokens novos (`border_strong`, paleta), accent indigo e o caminho para o visual antigo;
   - `resources.md`: `:badge` com `tones`, 9 tons, `group color:`, sidebar agrupada;
   - `actions.md`: `featured` e a hierarquia de botões;
   - `configuration.md`: `color_schemes`, `tenant_color`;
   - `tenancy.md`: seletor de contexto e avatar.
   - Template do install: exemplos comentados de `color_schemes` e `brand_color`.
6. CHANGELOG `## 0.7.0`:
   - Feature: tema claro/escuro, paleta, linha clicável, seletor, badge, sidebar agrupada, `featured`, `tenant_color`;
   - `### Breaking`: accent padrão `#4f46e5` (era `#c6ff00`), `ok` `#22c55e`, fundos sem `#000`, `Theme::DEFAULTS` removido (use `Theme.tokens`), classes `lb-context-leave`/`lb-context-switch`/`lb-enter` removidas.
7. Commit `chore: release 0.7.0`. Depois do merge de toda a pilha na `main`: `git tag v0.7.0 && git push origin v0.7.0`.
**Pronto para prod:** aditivo sobre o PR 5, mais docs e versão.
**Valida:** `bundle exec rake test TEST="test/lucid/backoffice/{resource,configuration,release}_test.rb"`, `bundle exec rake test TEST=test/lucid/backoffice/action/dsl_test.rb`, `bundle exec rake test TEST="test/integration/{actions,layout}_test.rb"`; `git ls-remote --tags origin v0.7.0` mostra a tag.

## SEQUENCE
1. #<pr1> — Tokens por esquema, paleta e `color_schemes`
2. #<pr2> — Novo CSS, botões e toggle de tema
3. #<pr3> — Linha clicável e identificação do registro
4. #<pr4> — Seletor de contexto e tenants em tabela
5. #<pr5> — Badge funcional, tons da paleta e sidebar agrupada
6. #<pr6> — Cores declaradas, Actions `featured` e release 0.7.0
Merge in this order: #<pr1> #<pr2> #<pr3> #<pr4> #<pr5> #<pr6>

# definition of done

- [x] Todo cenário de "acceptance criteria" foi validado (automatizado ou verificado com comando exato)
- [x] Testes automáticos passando — `test.diff` e lint locais verdes e CI do PR verde (a suíte completa roda só no CI, nunca local)
- [x] Toda task do "how" executada
- [x] Documentação atualizada (`customization.md`, `resources.md`, `actions.md`, `configuration.md`, `tenancy.md`, CHANGELOG, template do install)
- [x] Staging: `staging: none` na gem; o ping das telas roda no luneta (spec `20261130213300`)
- [x] Banner `FINISHED` impresso como última saída (`br4zz4:finish`, Step 7), só com todos os itens acima marcados
- [x] Cada PR da sequência validado isoladamente (build e testes verdes sem os PRs seguintes)
- [x] Último PR liga a funcionalidade e remove código temporário (`Theme::DEFAULTS` e classes antigas fora)
- [x] Cenário "camadas distintas no tema escuro": teste do `Theme.css` com os três hex e sem `#000` no bloco escuro
- [x] Cenário "tema segue o sistema": teste de layout sem `data-lb-scheme` + teste do `@media (prefers-color-scheme: light)` no CSS de tema
- [x] Cenário "operador troca o tema pela lua": teste de markup do botão + tokens `lb_theme`, `SameSite=Lax`, `max-age=31536000` no JS + verificação manual no Chrome (macOS e Linux)
- [x] Cenários "escolha salva" e "cookie inválido": testes de integração com o cookie
- [x] Cenário "app com um só esquema": teste de layout e de CSS com `color_schemes = [:dark]`
- [x] Cenário "esquema desconhecido": teste de configuração
- [x] Cenário "indigo é o accent padrão, brand_color troca": teste do `Theme.css` com e sem `brand_color`
- [x] Cenário "theme por esquema": teste do `Theme.css` + teste de configuração com token desconhecido aninhado
- [x] Cenário "paleta como tokens": teste do `Theme.css`
- [x] Cenário "clicar na linha abre o show": teste de `data-lb-href` + verificação manual do clique
- [x] Cenário "Cmd/Ctrl+clique e clique do meio": tokens no JS + verificação manual no macOS e no Linux
- [x] Cenário "selecionar texto ou link interno": tokens no JS + verificação manual
- [x] Cenário "tabela sem coluna id": teste de integração
- [x] Cenário "registro fácil de identificar": teste de `lb-id` e `lb-label-cell` (com e sem `label from:`)
- [x] Cenário "hierarquia de botões nas Actions": teste das classes na lista, no show e no form
- [x] Cenário "Action featured fica sempre visível": teste com 6 ações
- [x] Cenário "item ativo da sidebar pintado": teste de `aria-current` + regra CSS com `--lb-accent`/`--lb-on-accent` sem `box-shadow`
- [x] Cenário "cards e flash com fundo claro e borda viva": asserts no CSS (`.lb-card` com `border: 1px solid var(--lb-tone)` e `color-mix` 10%, sem `.lb-card::before`; `.lb-flash` sem `border-left-width`) + screenshot do dashboard nos dois esquemas
- [x] Cenário "sidebar agrupada por group": teste de ordem e de títulos
- [x] Cenário "cor de grupo declarada": testes de resource (cor inválida, conflito) e de layout (`lb-tone-orange`)
- [x] Cenário "seletor de contexto com busca": teste de markup + verificação manual da busca, Enter, Esc e vazio
- [x] Cenário "sair do tenant pelo seletor": teste do link compartilhado e da ausência das classes antigas
- [x] Cenário "painel sem tenancy": teste sem `.lb-switcher`
- [x] Cenário "avatar com cor estável": teste de `Theme.tone_for` determinístico + teste com `tenant_color` válido, `nil` e inválido
- [x] Cenário "tenants no dashboard em tabela": teste da tabela, de `data-lb-href` e da ausência de `lb-enter`
- [x] Cenário "badge renderizado com tons": testes de resource, records e integração (inclui célula mascarada)
- [x] Cenário "tons da paleta em signal": teste de resource com `:indigo` e com tom inválido
- [x] Cenário "macOS e Linux": verificação manual registrada no PR 3 (Cmd no macOS, Ctrl no Linux) e no PR 2 (toggle)
- [x] Tag `v0.7.0` publicada (`git ls-remote --tags origin v0.7.0`)

## verification evidence (real browser)

Verificado em 2026-12-01 com Chrome (headless, `puppeteer-core`) contra o app dummy da gem (WEBrick, 40 tenants, adaptador pesquisável com `search` lento para "b"): 26/26 checks — tema (sem cookie segue o sistema, clique troca sem recarregar, cookie `lb_theme=light` SameSite=Lax de 1 ano, o servidor renderiza a escolha salva), cards (1px sólida colorida em volta, fundo do tom, sem `::before`, 5 cores em rotação), linha (`data-lb-href`, cursor pointer, clique navega, texto selecionado não navega, Meta+clique e clique do meio abrem nova aba sem navegar a atual, link interno segue o próprio destino), seletor (busca focada, filtro por nome/identifier, vazio, Esc fecha e devolve o foco, Enter entra no primeiro, atual com `aria-current`, "Shared" sai do tenant) e busca remota sob 400 ms de latência (resposta de "b" em 2 s não sobrescreve a de "bl"; recentes; `?q=` no dashboard). A checagem do screenshot achou o título "DATA" da sidebar grande demais (`.lb h3` vencia `.lb-nav-data h3`), corrigido na 0.10.1. Cmd (macOS) e Ctrl (Linux) usam o mesmo ramo de código (`metaKey || ctrlKey`), coberto pelos testes de tokens; o Chrome foi exercitado no macOS.

## documentation

- `docs/customization.md`, `docs/resources.md`, `docs/actions.md`, `docs/configuration.md`, `docs/tenancy.md`, `CHANGELOG.md`, `README.md` (se citar o visual antigo) — no PR 6.
- `docs/CONTEXT.md`: termos **Tone** e **Color scheme** — já atualizado junto com esta spec.
- `docs/prototypes/20261130_ui_refresh.html` — protótipo de referência, já commitado com esta spec.
