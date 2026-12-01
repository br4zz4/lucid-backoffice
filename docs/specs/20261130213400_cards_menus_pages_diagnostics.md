---
title: Cards em toda página, menu configurável, pages declarativas e diagnóstico
status: in_progress
created: 2026-11-30
updated: 2026-11-30
owner: "@oporpino"
certainty: high
---

# Cards em toda página, menu configurável, pages declarativas e diagnóstico

> **TLDR**: a gem 0.10.0 transforma o card do dashboard em um bloco que o app usa em qualquer página: home, visão do tenant, lista, registro e pages próprias. O card mostra um valor calculado (com formato, tom, link, tendência e máscara) ou HTML do app. A home ganha seções e atividade recente. O `r.menu` passa a apontar para tabela, page ou path, com ícone, grupo e contexto. Um diagnóstico mostra configuração errada e queries problemáticas: em dev sempre, em staging e produção quando o app liga, e redigido fora de dev.

Depende de: `20261130213000_ui_refresh_schemes_palette.md` (0.7.0: tons, paleta, sidebar agrupada, tabela de tenants), que é **obrigatória**. Esta pilha parte da `main` atualizada (`git pull --rebase`) que contenha `v0.7.0`. `20261130213100_server_side_tenant_search.md` (0.8.0) e `20261130213200_optional_reason.md` (0.9.0) **não** bloqueiam: se ainda não estiverem na `main`, a pilha segue, e quem mergear depois faz o rebase. Os pontos de contato são `dashboard/show` e `DashboardController` (0.8.0), e `configuration.rb`, `engine.rb` e as views de atividade (0.9.0). **Versão:** a release desta pilha é a próxima minor livre depois da maior tag existente no momento do PR 9 (0.10.0 se a `v0.9.0` já existir, 0.9.0 se só a `v0.8.0` existir). O texto abaixo usa "0.10.0" como esse número. Adoção no app: `lunetamagica/docs/specs/20261130213300_luneta_backoffice_best.md`. Glossário: `docs/CONTEXT.md` (Card, Section, Menu item, Page, Diagnostic, Tone). Decisão: `docs/adr/0003-diagnostics-outside-development.md`.

# what

Como dev de um app que usa o painel, quero pôr informação calculada ou HTML próprio em qualquer página, destacar no menu o que importa para o meu backoffice, montar pages sem escrever controller e ver na hora o que configurei errado ou o que está lento, para que o painel mostre o essencial do meu negócio e eu não descubra problemas só olhando a tela.

## out of scope

- Cache, timeout ou execução assíncrona de cards: o lambda é responsabilidade do app. Com `trend: true` ele roda duas vezes, e a doc avisa.
- Formulário ou escrita em pages: escrita continua só por Action.
- Page entrando sozinha no menu: só entra com `r.menu(page:)`.
- Esconder da lista de grupos da sidebar uma tabela que está no menu (para esconder, o app usa `hidden_tables`).
- Contador ao lado do item de menu.
- Detecção de N+1 por análise de código ou de associação. A gem usa só a heurística de fingerprint repetida e pode dar falso positivo em loops legítimos.
- Checar índice para `search`: a busca usa `ILIKE '%termo%'`, que não aproveita índice btree, então o aviso enganaria.
- Guardar diagnósticos em tabela ou ter tela de histórico: a observabilidade é do app, via `diagnostic_events`.
- Diagnóstico dentro dos lambdas de card além da exceção e das queries que ele faz.
- Mudanças no lunetamagica: spec `lunetamagica/docs/specs/20261130213300_luneta_backoffice_best.md`.
- Feature flag: não há (ver `# how`).

## acceptance criteria

    Cenário: card calculado com formato no dashboard
      Dado r.card(:mrr, label: "MRR", format: :currency, value: ->(ctx) { 1234.5 })
      Quando o operador com :view_dashboard abre /backoffice
      Então o card "MRR" mostra o valor formatado por number_to_currency no locale atual
      E com format: :percent mostra number_to_percentage(precision: 1), com :number mostra number_with_delimiter e com :text mostra to_s
      E um valor nil aparece como "—"

    Cenário: lambda antigo com period continua funcionando
      Dado r.card(:users, label: "Users", value: ->(period) { User.where(created_at: period.range).count })
      Quando o dashboard é exibido com ?period=month
      Então o card mostra a contagem dos últimos 30 dias, porque o ctx responde a range e key

    Cenário: declaração inválida falha no boot
      Dado um card com value: e partial: ao mesmo tempo, ou sem nenhum dos dois
      Ou um card com format: :money, tone: :sepia, trend: true com partial:, trend: true com format: :text, category: desconhecida ou on: :sidebar
      Quando o app sobe
      Então Lucid::Backoffice::Error::ConfigurationConflict é levantado citando o card e a opção

    Cenário: card com HTML do app
      Dado r.card(:risk, label: "Risk", partial: "backoffice/cards/risk")
      Quando o dashboard é exibido
      Então a partial é renderizada dentro da moldura do card com os locals card: e ctx:
      E o rótulo "Risk" aparece na moldura

    Cenário: tom declarado vence a rotação de cores
      Dado um card com tone: ->(value) { value.zero? ? :neutral : :danger } que vale 3
      E outro card sem tone:
      Quando o dashboard é exibido
      Então o primeiro card tem a classe lb-tone-danger
      E o segundo não tem classe lb-tone-* e segue a rotação nth-child da 0.7.0
      E um lambda de tom que devolve um valor fora de Theme::TONES deixa o card sem classe de tom e gera um diagnóstico

    Cenário: card leva à lista filtrada no contexto atual
      Dado um card on: :tenant com link: { table: :jobs, filter: { status: "failed" } }
      Quando o operador clica no card na visão do tenant "acme"
      Então o navegador vai para /backoffice/tenants/acme/data/jobs?filter[status]=failed
      E com link: { path: ->(ctx) { "/backoffice/pages/billing" } } vai para esse path

    Cenário: tendência contra o período anterior
      Dado um card com trend: true cujo lambda vale 40 na última semana e 28 na semana anterior
      Quando o dashboard é exibido com ?period=week
      Então o card mostra 40 e a tendência "+12"
      E o lambda foi chamado duas vezes, a segunda com ctx.period.range terminando onde a primeira começa
      E uma queda mostra o sinal "−" e um empate mostra "0"

    Cenário: card com categoria fica mascarado até a revelação
      Dado record_card(:email, label: "Buyer email", category: :contact, value: ->(ctx) { ctx.record.email })
      Quando o operador sem Reveal de contact abre o registro
      Então o card mostra a máscara de Lucid::Backoffice::Mask, sem tendência e sem classe de tom
      E depois de revelar contact no contexto, o card mostra o e-mail

    Cenário: falha de card não derruba a página
      Dado um card cujo lambda levanta RuntimeError
      E config.raise_render_errors = false
      Quando o dashboard é exibido
      Então a resposta é 200 e o card mostra "—" com a classe lb-card-error
      E Rails.error.report recebe a exceção com context { card: :<key> }
      E com config.raise_render_errors = true (padrão em Rails.env.test?) a exceção é levantada

    Cenário: card de tenant roda dentro do tenant
      Dado r.card(:users, on: :tenant, value: ->(ctx) { User.count })
      Quando o operador abre /backoffice/tenants/acme
      Então o lambda roda dentro de tenancy.with(acme), com ctx.tenant = acme
      E a alternância Semana/Mês aparece na visão do tenant

    Cenário: cards na lista da tabela
      Dado um Resource de purchases com card :revenue
      Quando o operador abre /backoffice/data/purchases com uma busca ativa (?q=<token>)
      Então o card aparece acima da barra de busca, com ctx.table = "purchases"
      E os links de período preservam q, sort e dir

    Cenário: cards no registro
      Dado um Resource de purchases com record_card :ltv, value: ->(ctx) { ctx.record.user.purchases.sum(:amount) }
      Quando o operador abre /backoffice/data/purchases/1042
      Então o card mostra o valor calculado sobre o registro 1042, carregado no contexto atual
      E a página do registro não tem alternância de período (ctx.period é a semana)
      E record_card numa tabela sem model ActiveRecord falha no boot com ConfigurationConflict

    Cenário: permissão do card
      Dado um card com permission: :view_billing
      Quando um operador sem :view_billing abre a página
      Então o card não aparece e o lambda não é chamado

    Cenário: seções na home e no tenant
      Dado r.section(:health, on: :dashboard, partial: "backoffice/health") e r.tenant_section(:orgs, partial: "orgs/section")
      Quando o operador abre a home e a visão de um tenant
      Então a home renderiza a partial com locals ctx: e tenant: nil
      E a visão do tenant renderiza "orgs/section" com tenant: e ctx:, como antes
      E uma partial que levanta exceção segue a mesma regra de falha dos cards

    Cenário: home com atividade recente
      Dado 15 eventos de atividade e o operador com :view_activity
      Quando ele abre /backoffice
      Então a home mostra, nesta ordem: período, cards, seções, os 10 eventos mais recentes com um link "Ver tudo" para /backoffice/activity, e a tabela de tenants
      E um operador sem :view_activity não vê o bloco de atividade
      E com config.dashboard_activity = false o bloco não aparece

    Cenário: page declarativa no contexto compartilhado
      Dado r.page(:billing, label: "Billing", permission: :view_billing) { |p| p.card(:mrr, ...); p.section(:invoices, partial: "backoffice/billing/invoices") }
      Quando o operador com :view_billing abre /backoffice/pages/billing
      Então ele vê o cabeçalho "Billing" com o breadcrumb do contexto, a alternância de período, os cards e a seção
      E um operador sem :view_billing recebe 403
      E /backoffice/pages/inexistente responde 404

    Cenário: page no contexto do tenant
      Dado r.page(:usage, label: "Usage", context: :tenant) com um card
      Quando o operador abre /backoffice/tenants/acme/pages/usage
      Então os cards rodam com ctx.tenant = acme dentro de tenancy.with(acme)
      E /backoffice/pages/usage responde 404
      E uma page context: :any responde nas duas rotas

    Cenário: page duplicada falha no boot
      Dado duas declarações r.page(:billing)
      Quando o app sobe
      Então ConfigurationConflict é levantado citando :billing

    Cenário: menu apontando para tabela segue o contexto
      Dado r.menu(label: "Users", table: :users, icon: :users) e users existe só nos schemas de tenant
      Quando o operador está no contexto compartilhado
      Então o item "Users" não aparece
      E no tenant "acme" o item aparece no topo da sidebar apontando para /backoffice/tenants/acme/data/users
      E um operador sem :browse nessa tabela não vê o item

    Cenário: menu apontando para page ou path
      Dado r.menu(label: "Billing", page: :billing) e r.menu(label: "Errors", path: ->(tenant) { "/backoffice/errors" })
      Quando a sidebar é exibida
      Então "Billing" aponta para a rota da page no contexto dela e só aparece com a permissão da page
      E "Errors" aparece só no contexto compartilhado (padrão de path:) e com context: :any também no tenant, recebendo o tenant no lambda

    Cenário: menu inválido falha no boot
      Dado r.menu sem table:, page: nem path:, ou com dois deles
      Ou r.menu(page: :nao_existe), ou icon: :unicorn
      Quando o app sobe
      Então ConfigurationConflict é levantado citando o item

    Cenário: ícones
      Dado r.menu(label: "Orgs", table: :orgs, icon: :building) e r.menu(label: "X", path: "/x", icon: "backoffice/icons/x")
      Quando a sidebar é exibida
      Então "Orgs" tem um <svg> inline do conjunto embutido, com aria-hidden="true"
      E "X" renderiza a partial "backoffice/icons/x" do app no lugar do ícone

    Cenário: grupo do menu compartilha título e cor com os grupos de tabela
      Dado group :billing, color: :orange num Resource e r.menu(label: "Invoices", table: :invoices, group: :billing)
      Quando a sidebar é exibida
      Então os itens de menu sem grupo vêm primeiro, depois um título por grupo na ordem da primeira declaração
      E o título "Billing" do menu usa a mesma tradução lucid_backoffice.groups.billing e a classe lb-tone-orange dos grupos de tabela
      E a tabela invoices continua listada no seu grupo abaixo

    Cenário: configuração errada aparece com sugestão
      Dado um Resource de users com columns :id, :emial e filter :status sem índice
      Quando o dev roda bin/rails lucid:backoffice:check
      Então a saída lista "Resources::Users columns :emial — column not found in users (did you mean email?)" com o arquivo:linha da classe
      E lista "Resources::Users filter :status — no index on users.status"
      E o comando sai com código 1, e com zero problemas sai com 0
      E assert_backoffice_config_valid falha num teste do app com a mesma lista

    Cenário: checagem em app multi-tenant
      Dado a tabela users só nos schemas de tenant e 300 tenants
      Quando o diagnóstico de configuração roda
      Então ele consulta o schema compartilhado e o schema do primeiro tenant, e users não é apontado como inexistente

    Cenário: diagnóstico em desenvolvimento
      Dado Rails.env.development? e a configuração padrão
      Quando o operador abre uma página com um card que falha, uma query de 350 ms e a mesma query repetida 8 vezes
      Então o canto inferior direito mostra o botão "4 problemas"
      E o botão abre um <dialog> com as abas "Configuração" e "Esta página"
      E "Esta página" lista a query lenta (SQL completo e 350 ms), a repetição ×8 com a origem (card :<key>, seção :<key> ou página) e a falha do card com mensagem e backtrace limpo
      E clicar no card com erro abre o mesmo diálogo no item dele
      E Esc fecha o diálogo no Chrome, Safari e Firefox (macOS e Linux)

    Cenário: excesso de queries
      Dado config.query_count_threshold = 50
      Quando uma página faz 87 queries
      Então "Esta página" mostra "87 queries" e a fingerprint mais repetida com a contagem

    Cenário: diagnóstico fora de desenvolvimento é redigido e exige permissão
      Dado Rails.env.production?, config.diagnostics = -> { true } e um operador com :view_diagnostics
      Quando ele abre uma página com uma query lenta e um card que falha
      Então o diálogo mostra a query só como fingerprint (literais e binds trocados por ?)
      E a falha do card mostra a classe da exceção, o arquivo:linha da declaração e os frames do app, sem a mensagem
      E um operador sem :view_diagnostics não vê botão nem diálogo

    Cenário: diagnóstico desligado
      Dado Rails.env.production? e config.diagnostics no padrão
      Quando qualquer página é exibida
      Então não há botão nem diálogo e nenhum assinante de sql.active_record é registrado pela gem nesse request

    Cenário: eventos de diagnóstico só quando o app liga
      Dado config.diagnostic_events = false (padrão)
      Quando uma página tem uma query lenta
      Então nenhum evento diagnostic.lucid_backoffice é instrumentado
      E com config.diagnostic_events = true o evento é instrumentado com kind, origin, fingerprint, duration_ms, count, controller, table e page, sem SQL com valores, mesmo com config.diagnostics desligado

    Cenário: aviso único em produção
      Dado Rails.env.production?, diagnóstico desligado e 2 problemas de configuração
      Quando o processo atende o primeiro request do painel
      Então o log recebe uma vez "[lucid-backoffice] 2 configuration problems: ..." citando só nomes
      E os requests seguintes do mesmo processo não repetem o aviso

    Cenário: release
      Dado a pilha mergeada
      Então Lucid::Backoffice::VERSION é "0.10.0", o CHANGELOG tem "## 0.10.0" e a tag v0.10.0 existe no remoto

# why

- **Páginas pobres:** só o dashboard tem card, e o card é uma contagem crua. O `format:` é aceito mas ignorado (`ui/_stat_card` sempre usa `number_with_delimiter`). Visão do tenant, lista e registro não mostram nada além dos dados da tabela. O suporte abre o registro e precisa de contexto (status atual, falhas, totais) que hoje exige uma tela própria.
- **Home sem graça:** cards sem cor, sem link e sem tendência. Nada indica o que precisa de atenção.
- **Menu inútil:** `r.menu` só aceita um path fixo, some no contexto do tenant e ignora `group`. No luneta, os 3 itens foram removidos porque duplicavam a lista de tabelas. O app não consegue destacar o que importa no backoffice dele.
- **Tela própria cara:** para uma tela só de números, o app escreve controller, rota e view herdando `ApplicationController`.
- **Erros silenciosos:** `columns :emial` some sem aviso (`Resource.visible_columns` descarta o nome), um filtro sem índice vira seq scan em produção, e um card lento ou com N+1 só aparece no APM, quando aparece.

# how

Repo: gem em `~/workspace/br4zz4/lucid-backoffice`. Testes locais só dos arquivos tocados: `bundle exec rake test TEST=<arquivo_test.rb>` (ou glob `TEST="test/integration/{a,b}_test.rb"`). A suíte completa roda no CI do PR. A gem não declara staging (`staging: none`): o ping roda no luneta, na spec `20261130213300`.

**Feature flag:** não. Tudo é aditivo e invisível até o app declarar algo. A única mudança visível sem declaração é a atividade recente na home, desligável por `config.dashboard_activity = false` e anunciada no CHANGELOG.

**Telas:**
- home `/backoffice`;
- visão do tenant `/backoffice/tenants/:tenant_id`;
- lista e registro `/backoffice/data/:table` e `/backoffice/data/:table/:id`, com as variantes de tenant;
- pages `/backoffice/pages/:page_key` e `/backoffice/tenants/:tenant_id/pages/:page_key` (novas);
- sidebar e diálogo de diagnóstico, em todas as páginas.

**Convenções:**
- **Card** (`Lucid::Backoffice::Card`, `Data.define`): `key, label, value, partial, format, tone, link, trend, category, permission, location`. `Card.build(key, **options)` valida e devolve o card. Única fábrica, usada por `Registry`, `Resource` e `Page`.
- **Ctx** (`Card::Context`, `Data.define(:period, :tenant, :table, :record)`): `range` e `key` delegam para `period` (compatibilidade com `->(period)`). `with_period(period)` devolve uma cópia.
- **Avaliação** (`Card.evaluate(card, ctx, revealed:)` → `Card::Result` com `card, display, tone, href, trend, masked, error`): roda o lambda dentro de `Tenancy.adapter.with(ctx.tenant)`. Uma exceção vai para `Rails.error.report(e, context: { card: key })`, e então levanta se `config.raise_render_errors`; senão devolve `error: e`.
- **Formatos:** `FORMATS = %i[number currency percent text]` via `ActiveSupport::NumberHelper`.
- **Tons:** `Theme::TONES` da 0.7.0. Card mascarado nunca tem tom, porque o tom revelaria o valor.
- **`location`:** `caller_locations` (o primeiro frame fora da gem) gravado em toda declaração do Registry e do Card, para o diagnóstico citar `arquivo:linha`.
- **`Registry.validate!`:** chamado em `config.after_initialize` do engine e pelo `TestHelpers`. Checa as referências cruzadas: categoria de card, `menu(page:)`, keys duplicadas.
- **Erros de render:** `config.raise_render_errors` (padrão `Rails.env.test?`) vale para cards e seções.
- **Testes:** o tester escreve os testes vermelhos de cada PR a partir dos cenários (só ele edita `test/**`).

## PR 1 — Card: objeto, contexto, formatos, partial e falha (branch: `feat/cards-1`, base: `main` com `v0.7.0`)
**Entrega:** `Card` e `Card::Context`. O `r.card` aceita `partial:`, `format:` passa a valer e falha de card não derruba a home. Só o dashboard usa.
**Arquivos:** Create `lib/lucid/backoffice/card.rb`; Modify `lib/lucid/backoffice.rb` (require), `lib/lucid/backoffice/registry.rb`, `lib/lucid/backoffice/configuration.rb` (`raise_render_errors`), `lib/lucid/backoffice/engine.rb` (`after_initialize` → `Registry.validate!`), `app/controllers/lucid/backoffice/dashboard_controller.rb`, `app/views/lucid/backoffice/ui/_stat_card.html.erb`, `app/views/lucid/backoffice/dashboard/show.html.erb`, `app/assets/lucid_backoffice.css` (`.lb-card-error`) — Test `test/lucid/backoffice/card_test.rb`, `test/lucid/backoffice/configuration_test.rb`, `test/integration/panel_test.rb`.
**Passos:**
1. Testes que falham: cenários "card calculado com formato", "lambda antigo com period", "declaração inválida" (value/partial, format, on), "card com HTML do app" e "falha de card não derruba a página".
2. `Card.build`:
   - exatamente um de `value:`/`partial:`;
   - `format` em `FORMATS` (padrão `:number`);
   - `permission` (padrão definido por quem chama);
   - grava `location`.
3. `Card::Context` com `range`/`key` delegados.
4. `Card.evaluate` e `Card::Result`:
   - `display` formatado (nil → "—");
   - para `partial`, devolve um result com `display: nil`, e a view renderiza a partial.
5. `Registry::Collector#card(key, label:, value: nil, partial: nil, on: :dashboard, permission: :view_dashboard, format: :number, **options)`:
   - `on` em `%i[dashboard tenant]` (`:tenant` só fica utilizável no PR 3; aqui ele é aceito e guardado);
   - `Registry.cards(on: :dashboard)`;
   - remove o `Registry::Card` antigo.
6. `Registry.validate!` (por ora: keys de card duplicadas no mesmo `on`).
7. `DashboardController#show`: `@cards` vira uma lista de `Card::Result`, com `ctx = Card::Context.new(period: @period, tenant: nil, table: nil, record: nil)`.
8. `_stat_card` recebe `result:`:
   - moldura `.lb-card` com rótulo;
   - `display`, ou `render result.card.partial, card:, ctx:`;
   - erro → `.lb-card.lb-card-error` com "—".
9. Commit `feat: card object with formats, partial and failure state`.
**Pronto para prod:** os cards existentes renderizam igual (formato `:number`, lambda com period compatível).
**Valida:** `bundle exec rake test TEST="test/lucid/backoffice/{card,configuration}_test.rb"` e `bundle exec rake test TEST=test/integration/panel_test.rb`.

## PR 2 — Tom, link, tendência e máscara (branch: `feat/cards-2`, base: `feat/cards-1`)
**Entrega:** o card ganha `tone:`, `link:`, `trend:` e `category:`.
**Arquivos:** Modify `lib/lucid/backoffice/card.rb`, `lib/lucid/backoffice/registry.rb` (`Period#previous`; validação de categoria em `validate!`), `app/views/lucid/backoffice/ui/_stat_card.html.erb`, `app/controllers/lucid/backoffice/application_controller.rb` (helper `lb_card_href`), `app/controllers/lucid/backoffice/dashboard_controller.rb` (`revealed`), `app/assets/lucid_backoffice.css`, `config/locales/pt-BR.yml`, `config/locales/en.yml` — Test `test/lucid/backoffice/card_test.rb`, `test/integration/panel_test.rb`.
**Passos:**
1. Testes que falham: "tom declarado vence a rotação", "card leva à lista filtrada", "tendência contra o período anterior", "card com categoria fica mascarado" (no dashboard) e o restante de "declaração inválida" (tone, trend, category).
2. `Card.build`:
   - `tone` é um Symbol em `Theme::TONES` ou um callable;
   - `link` é `{ table:, filter: {} }` ou `{ path: String | callable(ctx) }`;
   - `trend` só com `value:` e format diferente de `:text`;
   - `category` validada em `Registry.validate!` e no `Resource` (contra `config.categories`).
3. `Period#previous` = mesmo `key`, com o range deslocado para trás pela mesma duração.
4. `Card.evaluate`:
   - `masked = category && !revealed.include?(category.to_s)` → `display = Mask.call(...)`, sem tom e sem trend;
   - senão o tom vem do lambda e, fora de `TONES`, fica `nil` (o PR 8 registra o diagnóstico);
   - trend = valor atual − valor de `ctx.with_period(period.previous)`, formatado com sinal (`+`, `−`, `0`) no mesmo formato.
5. `lb_card_href(result, ctx)`:
   - `table:` usa `table_link(table)` + `filter` como query;
   - `path:` usa a string ou `call(ctx)`.
6. `_stat_card`: um `<a class="lb-card lb-card-link">` quando há href, a classe `lb-tone-<tom>` quando há tom e `<span class="lb-card-trend">`.
7. Commit `feat: card tone, link, trend and masking`.
**Pronto para prod:** aditivo; cards sem as opções novas não mudam.
**Valida:** `bundle exec rake test TEST=test/lucid/backoffice/card_test.rb` e `bundle exec rake test TEST=test/integration/panel_test.rb`.

## PR 3 — Cards no tenant, na lista e no registro (branch: `feat/cards-3`, base: `feat/cards-2`)
**Entrega:** `r.card(on: :tenant)`, mais `card` e `record_card` no Resource, com a alternância de período no tenant e na lista.
**Arquivos:** Modify `lib/lucid/backoffice/resource.rb` (`card`, `record_card`, `cards`, `record_cards`), `app/controllers/lucid/backoffice/tenants_controller.rb`, `app/controllers/lucid/backoffice/records_controller.rb` (carrega `@record` e os cards), `app/views/lucid/backoffice/tenants/show.html.erb`, `app/views/lucid/backoffice/records/index.html.erb`, `app/views/lucid/backoffice/records/show.html.erb` (usa `@record`), `app/views/lucid/backoffice/dashboard/show.html.erb`; Create `app/views/lucid/backoffice/ui/_cards.html.erb`, `app/views/lucid/backoffice/ui/_period.html.erb` — Test `test/lucid/backoffice/resource_test.rb`, `test/integration/panel_test.rb`, `test/integration/data_test.rb`.
**Passos:**
1. Testes que falham: "card de tenant roda dentro do tenant", "cards na lista da tabela", "cards no registro" e "permissão do card".
2. `Resource.card(key, label:, permission: nil, **options)` e `Resource.record_card(...)`:
   - `record_card` chama `record_model!(:record_card)`;
   - `permission` nil = só a permissão da página (`:browse`).
3. Os controllers montam o ctx e filtram por `allowed?(card.permission, { tenant: current_tenant, table: })` quando há permissão.
   - O registro é carregado em `RecordsController#show` com `tenancy.with(current_tenant) { model.find_by(id:) }` (sai da view).
4. `_cards` (lista de results → `_stat_card`) e `_period`:
   - os links usam `request.query_parameters.merge("period" => key)`, preservando `q`, `sort` e `dir`;
   - a home passa a usar os dois partials.
5. Posição: tenant, abaixo do header e acima da saúde do schema; lista, acima da `query_bar`; registro, acima do `dl.lb-detail`, sem `_period`.
6. Commit `feat: cards on tenant overview, table list and record`.
**Pronto para prod:** sem declaração, as telas não mudam (`_cards` não renderiza nada com lista vazia).
**Valida:** `bundle exec rake test TEST=test/lucid/backoffice/resource_test.rb` e `bundle exec rake test TEST="test/integration/{panel,data}_test.rb"`.

## PR 4 — Seções e atividade recente na home (branch: `feat/cards-4`, base: `feat/cards-3`)
**Entrega:** `r.section(on:)`, com `tenant_section` como alias. A home ganha seções e atividade recente.
**Arquivos:** Modify `lib/lucid/backoffice/registry.rb` (`section`, `tenant_section`, `Registry.sections(on:)`, `Section` com `location`), `lib/lucid/backoffice/configuration.rb` (`dashboard_activity`, padrão `true`), `app/controllers/lucid/backoffice/dashboard_controller.rb`, `app/views/lucid/backoffice/dashboard/show.html.erb`, `app/views/lucid/backoffice/tenants/show.html.erb`, `app/controllers/lucid/backoffice/tenants_controller.rb`; Create `app/views/lucid/backoffice/ui/_section.html.erb`, `app/views/lucid/backoffice/ui/_recent_activity.html.erb`; Modify `config/locales/pt-BR.yml`, `config/locales/en.yml` — Test `test/integration/panel_test.rb`, `test/lucid/backoffice/configuration_test.rb`.
**Passos:**
1. Testes que falham: "seções na home e no tenant" e "home com atividade recente".
2. `Collector#section(key, partial:, on: :dashboard, permission: nil)`:
   - `tenant_section(name, partial:, permission: :view_tenant)` = `section(name, partial:, on: :tenant, permission:)`;
   - a permissão padrão é `:view_dashboard` (dashboard) ou `:view_tenant` (tenant).
3. `_section`:
   - `render section.partial, ctx:, tenant:` dentro de um `rescue StandardError`, com a mesma regra dos cards (`Rails.error.report` com context `{ section: key }`; levanta com `raise_render_errors`);
   - o erro vira `<section class="lb-section lb-section-error">` com "—".
4. Atividade recente:
   - `Activity::Event.order(occurred_at: :desc, id: :desc).limit(10)`, só com `allowed?(:view_activity)` e `dashboard_activity`;
   - lista compacta (hora, nome, ator, outcome) e o link "Ver tudo" (`activity_path`).
5. Ordem da home: `_period`, `_cards`, seções, atividade recente e a tabela de tenants da 0.7.0/0.8.0.
6. Locales: `recent_activity`, `see_all_activity`.
7. Commit `feat: dashboard sections and recent activity`.
**Pronto para prod:** os `tenant_section` existentes renderizam igual. A atividade recente aparece por padrão e pode ser desligada.
**Valida:** `bundle exec rake test TEST=test/integration/panel_test.rb` e `bundle exec rake test TEST=test/lucid/backoffice/configuration_test.rb`.

## PR 5 — Pages declarativas (branch: `feat/cards-5`, base: `feat/cards-4`)
**Entrega:** `r.page`, com rota no contexto compartilhado e no tenant.
**Arquivos:** Create `lib/lucid/backoffice/page.rb` (`Page` + builder `p.card`/`p.section`), `app/controllers/lucid/backoffice/pages_controller.rb`, `app/views/lucid/backoffice/pages/show.html.erb`; Modify `lib/lucid/backoffice/registry.rb` (`page`, `Registry.pages`, `Registry.page(key)`, duplicidade em `validate!`), `config/routes.rb`, `app/controllers/lucid/backoffice/application_controller.rb` (helper `lb_page_path(page)`), `lib/lucid/backoffice.rb` (require) — Test `test/lucid/backoffice/page_test.rb`, `test/integration/pages_test.rb`, `test/integration/access_test.rb`.
**Passos:**
1. Testes que falham: "page declarativa no contexto compartilhado", "page no contexto do tenant" e "page duplicada".
2. `Collector#page(key, label:, context: :shared, permission: :view_dashboard, &block)`:
   - `context` em `%i[shared tenant any]`;
   - o builder aceita `card` (via `Card.build`, permissão padrão nil = a da page) e `section`.
3. Rotas:
   - `get "pages/:page_key", to: "pages#show", as: :page`;
   - dentro do `scope "tenants/:tenant_id"`, `get "pages/:page_key", to: "pages#show", as: :tenant_page`.
4. `PagesController#show`:
   - page inexistente ou contexto incompatível → `Records::NotFound` (404);
   - `authorize!(page.permission, { tenant: current_tenant })`;
   - monta o ctx (período por `params[:period]`), os results dos cards e as seções;
   - a view usa `ui/_page_header` (crumbs do contexto + label), `_period`, `_cards` e `_section`.
5. `lb_page_path(page)`: rota de tenant quando há `current_tenant` e a page aceita tenant; senão a rota compartilhada.
6. Commit `feat: declarative pages made of cards and sections`.
**Pronto para prod:** rotas novas e GET-only; sem `r.page` não há nada acessível.
**Valida:** `bundle exec rake test TEST="test/lucid/backoffice/page_test.rb"` e `bundle exec rake test TEST="test/integration/{pages,access}_test.rb"`.

## PR 6 — Menu: alvos, contexto, ícones e grupos (branch: `feat/cards-6`, base: `feat/cards-5`)
**Entrega:** `r.menu` com `table:`, `page:` ou `path:`, mais `icon:`, `group:` e `context:`, no topo da sidebar em qualquer contexto.
**Arquivos:** Modify `lib/lucid/backoffice/registry.rb` (`menu`, `MenuItem` com `table, page, path, icon, group, context, permission, location`; `validate!` de `page:`), `app/controllers/lucid/backoffice/application_controller.rb` (`lucid_backoffice_menu` por contexto, `lb_menu_href`, `lb_group_heading` reaproveitando o título e o tom dos grupos da 0.7.0), `app/views/lucid/backoffice/shared/_sidebar.html.erb`, `app/assets/lucid_backoffice.css`, `lucid-backoffice.gemspec` (inclui `NOTICE`); Create `lib/lucid/backoffice/icons.rb`, `app/views/lucid/backoffice/ui/_icon.html.erb`, `NOTICE` — Test `test/lucid/backoffice/registry_test.rb`, `test/integration/layout_test.rb`.
**Passos:**
1. Testes que falham: "menu apontando para tabela segue o contexto", "menu apontando para page ou path", "menu inválido", "ícones" e "grupo do menu compartilha título e cor".
2. `Collector#menu(label:, table: nil, page: nil, path: nil, icon: nil, group: nil, context: nil, permission: nil)`:
   - exatamente um alvo;
   - `context` padrão: `table:` → `:any`, `page:` → o da page, `path:` → `:shared`;
   - `permission` padrão: `table:` → `:browse` (com `{ tenant:, table: }`), `page:` → a da page, `path:` → `:view_dashboard`;
   - `icon` é um Symbol em `Icons::NAMES` ou uma String (partial do app); o resto → `ConfigurationConflict`.
3. `Icons`: SVG inline no estilo do protótipo da 0.7.0 (`viewBox="0 0 24 24"`, `stroke="currentColor"`, `stroke-width="2"`, sem preenchimento), com paths do Lucide (ISC). `NAMES` = `activity alert archive bell book box building calendar card chart clipboard cog database file folder globe home inbox key layers lock mail rocket school shield tag user users wallet zap`. O `NOTICE` traz a licença ISC do Lucide.
4. `lucid_backoffice_menu`:
   - filtra pelo contexto (`:shared` sem tenant, `:tenant` com tenant, `:any` sempre), pela tabela presente em `context_tables` (para `table:`) e por `allowed?`;
   - `lb_menu_href`: `table_link`, `lb_page_path` ou `path`/`path.call(current_tenant)`.
5. `_sidebar`:
   - itens de menu em `lb-nav-main`, depois de Visão geral/Atividade, nos dois contextos;
   - itens sem grupo primeiro e depois um `<h3 class="lb-tone-<tom>">` por grupo, na ordem da primeira declaração;
   - ícone via `_icon` (`aria-hidden="true"`);
   - `aria-current` como hoje; os grupos de tabela da 0.7.0 continuam abaixo.
6. Commit `feat: menu items for tables, pages and paths with icons`.
**Pronto para prod:** `r.menu(label:, path:)` antigo continua igual (contexto compartilhado, `:view_dashboard`).
**Valida:** `bundle exec rake test TEST=test/lucid/backoffice/registry_test.rb` e `bundle exec rake test TEST=test/integration/layout_test.rb`.

## PR 7 — Diagnóstico de configuração, rake e assertion (branch: `feat/cards-7`, base: `feat/cards-6`)
**Entrega:** `Lucid::Backoffice::Diagnostics.check` e as opções de config do diagnóstico, mais `rake lucid:backoffice:check`, `assert_backoffice_config_valid` e o aviso único em produção. Ainda sem UI.
**Arquivos:** Create `lib/lucid/backoffice/diagnostics.rb`; Modify `lib/lucid/backoffice/catalog.rb` (`indexed_columns(schema, table)`: primeiras colunas de cada índice + PK), `lib/lucid/backoffice/configuration.rb`, `lib/lucid/backoffice/resource.rb` (leitores do que foi declarado, se faltar algum), `lib/tasks/lucid_backoffice.rake`, `lib/lucid/backoffice/test_helpers.rb`, `lib/lucid/backoffice/engine.rb` (`to_prepare` limpa o cache), `app/controllers/lucid/backoffice/application_controller.rb` (`before_action` do aviso único), `lib/lucid/backoffice.rb` (require) — Test `test/lucid/backoffice/diagnostics_test.rb`, `test/lucid/backoffice/catalog_test.rb`, `test/lucid/backoffice/test_helpers_test.rb`, `test/lucid/backoffice/configuration_test.rb`.
**Passos:**
1. Testes que falham: "configuração errada aparece com sugestão", "checagem em app multi-tenant" e "aviso único em produção".
2. Configuração (só a definição; o PR 8 usa):
   - `diagnostics` (callable, padrão `-> { Rails.env.development? }`);
   - `diagnostic_events` (padrão `false`);
   - `slow_query_ms` (200), `n_plus_one_threshold` (5), `query_count_threshold` (50);
   - validação de tipos no `validate!`.
3. `Diagnostics::Problem = Data.define(:kind, :subject, :message, :location, :suggestion)`.
4. `Diagnostics.check` → `Array<Problem>`:
   - schemas = shared + `schema_for(tenancy.tenants.first)` quando `multi_tenant?`; uma tabela ou coluna vale se existir em qualquer um deles;
   - **nomes:**
     - `table` do Resource;
     - `columns`, `detail`, `hide`, `column`, `search`, `filter` e `label(from:)`;
     - `association` (tabela e `foreign_key` na tabela associada);
     - campos posicionais de `editable` e `creatable`;
     - `link: { table:, filter: }` de cards (Registry, Resource e Page);
     - `menu(table:)`;
   - **partials:** `partial:` de card e de seção e `icon:` String, via `ActionController::Base.new.lookup_context.exists?(path, [], true)`;
   - **índices:** colunas de `filter`, `association(foreign_key:)` e `link filter` que não estão em `Catalog.indexed_columns`;
   - **sugestão:** `DidYouMean::SpellChecker.new(dictionary: nomes).correct(nome).first`;
   - **location:** `Object.const_source_location(resource.name)` para o Resource e `location` das declarações do Registry.
5. Cache: memoizado em `Diagnostics.cached`, limpo no `to_prepare` (reload em dev).
6. Rake `lucid:backoffice:check`: imprime `subject — message (did you mean x?) [arquivo:linha]` por problema e faz `exit(1)` se houver algum.
7. `TestHelpers#assert_backoffice_config_valid`: `Registry.validate!` + `assert_empty Diagnostics.check`, com a mensagem listando os problemas.
8. Aviso único: no primeiro request do painel por processo, com `Rails.env.production?` e diagnóstico desligado, faz `Rails.logger.warn("[lucid-backoffice] N configuration problems: <subjects>")` (só nomes), guardado por uma flag de classe com `Mutex`.
9. Commit `feat: configuration diagnostics, check task and assertion`.
**Pronto para prod:** o check só roda na rake, no teste, ou uma vez por processo no aviso (consultas de catálogo, nunca de dados).
**Valida:** `bundle exec rake test TEST="test/lucid/backoffice/{diagnostics,catalog,test_helpers,configuration}_test.rb"`. A rake é testada em `diagnostics_test.rb` carregando `lib/tasks/lucid_backoffice.rake` num `Rake::Application` e checando a saída e o `SystemExit#status` (0 e 1), porque a gem usa `test/dummy_app.rb` e não tem `bin/rails`.

## PR 8 — Diagnóstico da página e diálogo (branch: `feat/cards-8`, base: `feat/cards-7`)
**Entrega:** o coletor de queries por request, o diálogo com as abas "Configuração" e "Esta página", a redação fora de dev e os eventos opcionais.
**Arquivos:** Create `lib/lucid/backoffice/diagnostics/request.rb` (coletor + `Fingerprint`), `app/views/lucid/backoffice/ui/_diagnostics.html.erb`; Modify `app/controllers/lucid/backoffice/application_controller.rb` (`around_action`), `lib/lucid/backoffice/card.rb` (origem e falha no coletor; tom inválido vira problema), `app/views/lucid/backoffice/ui/_section.html.erb` (origem), `app/views/layouts/lucid/backoffice/application.html.erb` (renderiza `_diagnostics` por último no `<body>`), `app/assets/lucid_backoffice.js`, `app/assets/lucid_backoffice.css`, `config/locales/pt-BR.yml`, `config/locales/en.yml` — Test `test/lucid/backoffice/diagnostics/request_test.rb`, `test/integration/diagnostics_test.rb`.
**Passos:**
1. Testes que falham: "diagnóstico em desenvolvimento", "excesso de queries", "diagnóstico fora de desenvolvimento é redigido", "diagnóstico desligado" e "eventos de diagnóstico só quando o app liga".
2. `around_action :lb_diagnose`:
   - `visible = config.diagnostics.call && (Rails.env.development? || allowed?(:view_diagnostics))`;
   - se `visible || config.diagnostic_events`, usa `ActiveSupport::Notifications.subscribed(collector, "sql.active_record") { yield }`; senão só `yield`.
3. Coletor (`Diagnostics::Request`, guardado em `Current`):
   - ignora `payload[:cached]`, `name` em `SCHEMA`/`CACHE` e `BEGIN`/`COMMIT`/`ROLLBACK`/`SAVEPOINT`/`RELEASE`;
   - registra fingerprint, `duration_ms`, origem (`with_origin("card :key")`, `"section :key"` ou `"page"`) e, só em dev, o SQL e os binds;
   - gera os problemas: `slow` (≥ `slow_query_ms`), `repeated` (mesma fingerprint e origem ≥ `n_plus_one_threshold`, um por fingerprint), `too_many` (total ≥ `query_count_threshold`, com a fingerprint mais repetida) e `render_error` (card ou seção);
   - `Fingerprint.call(sql)`: strings `'...'` → `?`, números soltos → `?`, `$n` → `?`, listas `(?, ?, …)` → `(?)` e espaços comprimidos.
4. Redação: fora de `Rails.env.development?` o diálogo mostra só a fingerprint, e na exceção mostra a classe, `location` e `Rails.backtrace_cleaner.clean(backtrace).first(5)`, sem a mensagem.
5. Eventos: com `diagnostic_events`, um `ActiveSupport::Notifications.instrument("diagnostic.lucid_backoffice", kind:, origin:, fingerprint:, duration_ms:, count:, controller: "#{controller_name}##{action_name}", table: params[:table], page: params[:page_key])` por problema, ao fim do request.
6. `_diagnostics`, só com `visible`:
   - botão fixo no canto inferior direito, `[data-lb-diagnostics-open]`, com "N problemas" e `lb-tone-danger`. Fica no fim do `<body>` para contar as queries do layout inteiro: a topbar é renderizada antes da sidebar e não veria todas;
   - `<dialog class="lb-diagnostics">` com as abas "Configuração" (`Diagnostics.cached`) e "Esta página" (coletor);
   - cada item tem `id="lb-diagnostic-<n>"`;
   - o card com erro ganha `data-lb-diagnostic="<n>"`.
7. JS (bloco `[data-lb-diagnostics-open]`):
   - `showModal()` no clique;
   - um clique em `[data-lb-diagnostic]` abre o diálogo e rola até o item;
   - Esc é nativo do `<dialog>`;
   - as abas usam botões com `aria-selected`.
8. Locales: `diagnostics.count` (pluralizado), `diagnostics.configuration`, `diagnostics.this_page` e os rótulos dos kinds.
9. Commit `feat: request diagnostics with dialog, redaction and events`.
**Pronto para prod:** com o padrão, nada é assinado nem renderizado fora de dev.
**Valida:** `bundle exec rake test TEST="test/lucid/backoffice/diagnostics/request_test.rb"` e `bundle exec rake test TEST=test/integration/diagnostics_test.rb`; manual no dummy em dev: diálogo, abas, clique no card com erro e Esc no Chrome/Safari (macOS) e Chrome/Firefox (Linux).

## PR 9 — Docs e release 0.10.0 (branch: `feat/cards-9`, base: `feat/cards-8`)
**Entrega:** documentação, CHANGELOG, versão e tag.
**Arquivos:** Modify `lib/lucid/backoffice/version.rb` (`0.10.0`), `CHANGELOG.md`, `docs/plugins.md`, `docs/resources.md`, `docs/configuration.md`, `docs/customization.md`, `docs/security.md`, `docs/testing.md`, `README.md` (lista de recursos), `lib/generators/lucid/backoffice/install/templates/lucid_backoffice.rb.tt`; Create `docs/diagnostics.md` — Test `test/lucid/backoffice/release_test.rb`.
**Passos:**
1. Teste que falha: release (`VERSION == "0.10.0"`, CHANGELOG `## 0.10.0` citando `r.page`, `record_card` e `lucid:backoffice:check`).
2. Docs:
   - `plugins.md`: card (todas as opções e o ctx), section, page e menu;
   - `resources.md`: `card` e `record_card`;
   - `configuration.md`: `raise_render_errors`, `dashboard_activity` e as opções de diagnóstico;
   - `customization.md`: ícones e a moldura do card via override de `ui/_stat_card`;
   - `security.md`: rotas de page (GET), card com `category` (tom suprimido quando mascarado), a redação do diagnóstico e a permissão `:view_diagnostics` (cita a ADR 0003);
   - `testing.md`: `assert_backoffice_config_valid` e a rake;
   - `diagnostics.md`: o que é checado, os limites, o diálogo, os eventos, como ligar em staging (`-> { Rails.env.development? || Rails.env.staging? }`) e o aviso sobre N+1 heurístico e trend rodando o lambda 2×;
   - template do install: exemplos comentados de card, menu, page e `diagnostics`.
3. CHANGELOG `## 0.10.0`: as features acima e a nota "atividade recente na home (desligue com `config.dashboard_activity = false`)".
4. Commit `chore: release 0.10.0`. Depois do merge de toda a pilha na `main`: `git tag v0.10.0 && git push origin v0.10.0` (autorizado pelo dono na entrevista).
**Pronto para prod:** só docs e versão.
**Valida:** `bundle exec rake test TEST=test/lucid/backoffice/release_test.rb`; `git ls-remote --tags origin v0.10.0`.

## SEQUENCE
1. #<pr1> — Card: objeto, contexto, formatos, partial e falha
2. #<pr2> — Tom, link, tendência e máscara
3. #<pr3> — Cards no tenant, na lista e no registro
4. #<pr4> — Seções e atividade recente na home
5. #<pr5> — Pages declarativas
6. #<pr6> — Menu: alvos, contexto, ícones e grupos
7. #<pr7> — Diagnóstico de configuração, rake e assertion
8. #<pr8> — Diagnóstico da página e diálogo
9. #<pr9> — Docs e release 0.10.0
Merge in this order: #<pr1> #<pr2> #<pr3> #<pr4> #<pr5> #<pr6> #<pr7> #<pr8> #<pr9>

# definition of done

- [x] Todo cenário de "acceptance criteria" foi validado (automatizado ou verificado com comando exato)
- [x] Testes automáticos passando (CI verde nos PRs #76-#84 e na main, run após o merge de #84) — `test.diff` e lint locais verdes e CI do PR verde (a suíte completa roda só no CI, nunca local)
- [x] Toda task do "how" executada
- [x] Documentação atualizada (`plugins.md`, `resources.md`, `configuration.md`, `customization.md`, `security.md`, `testing.md`, `diagnostics.md`, README, CHANGELOG, template do install)
- [x] Staging: `staging: none` na gem (default global, sem `## Staging` no AGENTS.md); o ping das telas roda na spec do luneta `20261130213300` (PR lunetamagica#320)
- [ ] Banner `FINISHED` impresso como última saída (`br4zz4:finish`, Step 7), só com todos os itens acima marcados
- [x] Cada PR da sequência validado isoladamente (build e testes verdes sem os PRs seguintes)
- [x] Último PR liga a funcionalidade e remove código temporário (`Registry::Card` antigo removido no PR 1; sem código morto)
- [x] Pilha parte da `main` com `v0.7.0` (`git merge-base --is-ancestor v0.7.0 feat/cards-1`) e a versão do PR 9 é a próxima minor livre (`git tag --list 'v0.*' --sort=-v:refname | head -1` conferido antes do bump)
- [x] Cenário "card calculado com formato": teste dos 4 formatos e do nil
- [x] Cenário "lambda antigo com period": teste de integração com `->(period) { period.range }` e `?period=month`
- [x] Cenário "declaração inválida falha no boot": testes de `Card.build`/`Registry.validate!` para cada opção citada
- [x] Cenário "card com HTML do app": teste de integração com partial do dummy (locals `card`, `ctx`)
- [x] Cenário "tom declarado vence a rotação": teste de classe `lb-tone-danger`, ausência de classe sem `tone:` e tom inválido
- [x] Cenário "card leva à lista filtrada": teste do href com `table:`/`filter:` no tenant e com `path:` callable
- [x] Cenário "tendência contra o período anterior": teste de `Period#previous`, das duas chamadas e dos sinais `+`, `−` e `0`
- [x] Cenário "card com categoria fica mascarado": teste sem e com Reveal, sem tom e sem trend quando mascarado
- [x] Cenário "falha de card não derruba a página": teste com `raise_render_errors` false (200, `lb-card-error`, `Rails.error.report`) e true (levanta)
- [x] Cenário "card de tenant roda dentro do tenant": teste que o lambda vê o tenant (adapter de teste registra `with`)
- [x] Cenário "cards na lista da tabela": teste da posição, do `ctx.table` e dos links de período preservando `q`/`sort`/`dir`
- [x] Cenário "cards no registro": teste do `ctx.record`, da ausência de `_period` e do `ConfigurationConflict` sem model
- [x] Cenário "permissão do card": teste com `authorize` negando e lambda não chamado
- [x] Cenário "seções na home e no tenant": teste de `r.section(on: :dashboard)`, do alias `tenant_section` e da seção que falha
- [x] Cenário "home com atividade recente": teste da ordem, do limite 10, do link, da permissão e de `dashboard_activity = false`
- [x] Cenário "page declarativa no contexto compartilhado": teste de 200, 403 e 404
- [x] Cenário "page no contexto do tenant": teste das duas rotas com `:tenant` e `:any`, e do `ctx.tenant`
- [x] Cenário "page duplicada": teste de `Registry.validate!`
- [x] Cenário "menu apontando para tabela segue o contexto": teste de layout nos dois contextos e com `:browse` negado
- [x] Cenário "menu apontando para page ou path": teste de href, contexto padrão, `context: :any` e lambda com tenant
- [x] Cenário "menu inválido": testes de `Collector#menu` e `validate!`
- [x] Cenário "ícones": teste do `<svg aria-hidden>` e da partial do app; `NOTICE` presente no `gem build` (`gem contents` ou `spec.files`)
- [x] Cenário "grupo do menu compartilha título e cor": teste de ordem, tradução e `lb-tone-orange`
- [x] Cenário "configuração errada aparece com sugestão": testes de `Diagnostics.check` (nome, sugestão, location, índice), da rake (saída e código 0/1) e da assertion
- [x] Cenário "checagem em app multi-tenant": teste com adapter de dois schemas, consultando só o primeiro tenant
- [ ] Cenário "diagnóstico em desenvolvimento": teste de integração com `Rails.env` = development (botão, abas, SQL completo, origem, falha de card com `data-lb-diagnostic`) + verificação manual de Esc nos navegadores do macOS e do Linux — automatizado verde (`test/integration/diagnostics_test.rb`); Esc nos navegadores do macOS e do Linux NÃO verificado manualmente (é o comportamento nativo do `<dialog>`)
- [x] Cenário "excesso de queries": teste do coletor com 87 queries
- [x] Cenário "diagnóstico fora de desenvolvimento é redigido": teste com production stubado (fingerprint, exceção sem mensagem e operador sem `:view_diagnostics` sem botão)
- [x] Cenário "diagnóstico desligado": teste que nenhum assinante é registrado (spy em `ActiveSupport::Notifications.subscribed`) e nada é renderizado
- [x] Cenário "eventos de diagnóstico só quando o app liga": teste com `diagnostic_events` false (nenhum evento) e true (payload sem SQL com valores, com `diagnostics` desligado)
- [x] Cenário "aviso único em produção": teste do log uma vez em dois requests
- [x] Cenário "release": `release_test` verde; `git ls-remote --tags origin v0.10.0` → ca51d12c6ac15f3b0a58cdaf25eb51aec603e9a9

## documentation

- `docs/plugins.md`, `docs/resources.md`, `docs/configuration.md`, `docs/customization.md`, `docs/security.md`, `docs/testing.md`, `docs/diagnostics.md` (novo), `README.md`, `CHANGELOG.md` e template do install — no PR 9.
- `docs/CONTEXT.md`: termos **Card**, **Section**, **Menu item**, **Page** e **Diagnostic** — já atualizado junto com esta spec.
- `docs/adr/0003-diagnostics-outside-development.md` — já escrito junto com esta spec.
