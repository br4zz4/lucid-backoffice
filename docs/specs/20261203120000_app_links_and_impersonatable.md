---
title: App links para o dado real e impersonatable
status: in_progress
created: 2026-12-03
updated: 2026-12-03
owner: "@oporpino"
certainty: high
---

# App links para o dado real e impersonatable

> **TLDR**: a gem 0.11.0 ganha o **App link**, um ícone de quadrado com seta (`external-link`) que leva do painel para a tela equivalente no app. A home do tenant e a linha da tabela de tenants vêm de graça; cada tabela declara o resto com `app_link "/schools/{id}"`. O link tem permissão, auditoria, URL nunca exposta no HTML, bloqueio quando depende de coluna mascarada e allowlist opcional de hosts. A impersonação passa a cair na tela certa (**Landing**), e o Resource ganha `impersonatable` (ícone `log-in`). No fim, o lunetamagica adota a 0.11.0 com dois links: escolas (`organizations`) e users.

Glossário: `docs/CONTEXT.md` (App link, Landing, Impersonation, Reason, Masked column, Diagnostic). Depende de: 0.10.1 lançada (`v0.10.1`), pois a pilha parte da `main` com ela.

# what

Como operador do back office, quero sair de um registro ou de um tenant direto para a tela dele no app (ou entrar como o usuário já nessa tela), para chegar ao dado real e ao que o usuário vê sem montar URL à mão.

## out of scope

- Inferir o link pelas rotas do Rails do app (`recognize_path`, `polymorphic_path`). O link é sempre declarado ou derivado da `tenant_class`.
- Ícone de impersonar fora do Resource que declara `impersonatable`. Ícones em ações de linha de outras Actions também ficam de fora: na linha aparecem só o App link e o impersonatable.
- Página de usuário no lunetamagica. Users não ganham App link lá, porque não existe tela de usuário no app.
- Deploy de produção do lunetamagica. Só staging, via merge na `main`.
- Calcular a URL na renderização da lista. A URL só é resolvida no clique, no endpoint da gem, então a lista não faz query por linha.
- Mudar `Impersonation.start` sem `landing:`. O comportamento continua igual (cai em `/`).

## acceptance criteria

    Cenário: home do tenant sem configuração nova
      Dado config.tenancy = :lucid_tenancy, config.tenant_app_link ausente e config.impersonation.entry_url = ->(t) { "https://#{t.subdomain}.app.test" }
      E um operador com :open_app_link
      Quando ele abre a visão do tenant "alfa" ou o dashboard
      Então o cabeçalho da visão do tenant e cada linha da tabela de tenants têm o ícone external-link (title "Abrir no app")
      E o href do ícone é GET /backoffice/tenants/alfa/app, com target=_blank e rel="noopener noreferrer"
      E seguir esse href responde 302 para https://alfa.app.test/ com Referrer-Policy: no-referrer e Cache-Control: no-store
      E grava o evento backoffice.app_link.open com payload { target: "tenant" } e o tenant "alfa", sem a URL

    Cenário: tenant_app_link explícito vence o entry_url
      Dado config.tenant_app_link = ->(t) { "https://#{t.subdomain}.outro.test" }
      Quando o operador segue o App link do tenant "alfa"
      Então é redirecionado para https://alfa.outro.test/

    Cenário: linha da tabela da tenant_class leva à home daquele tenant
      Dado o adapter :lucid_tenancy com tenant_class Organization (tabela organizations, identificador subdomain, coluna public)
      E nenhum app_link declarado em organizations
      Quando o operador lista /backoffice/data/organizations no contexto compartilhado
      Então cada linha tem o ícone external-link na última coluna, apontando para /backoffice/data/organizations/<id>/app
      E o show /backoffice/data/organizations/<id> tem o mesmo ícone no cabeçalho
      E seguir o link redireciona para a base do tenant daquela linha (tenant_app_link ou entry_url), seguida de "/"

    Cenário: app_link declarado por template no Resource
      Dado um Resource schools com app_link "/schools/{id}/turmas/{code}" e as colunas id e code public
      Quando o operador, no tenant "alfa", segue o App link do registro 7 com code "a b/c"
      Então é redirecionado para <base do tenant alfa>/schools/7/turmas/a%20b%2Fc
      E o evento backoffice.app_link.open tem subjects [{ type: "Table", name: "schools", id: 7 }] e payload { target: "record" }

    Cenário: app_link com tenant: numa tabela que aponta para o tenant
      Dado um Resource subscriptions (contexto compartilhado) com app_link "/billing", tenant: :org_subdomain
      Quando o operador segue o App link do registro 3 cuja org_subdomain é "beta"
      Então é redirecionado para <base do tenant beta>/billing
      E se org_subdomain não corresponde a nenhum tenant, a resposta é 404 e nada é gravado

    Cenário: tabela compartilhada usa shared_app_link
      Dado config.shared_app_link = "https://app.test" e um Resource plans (compartilhado) com app_link "/plans/{id}"
      Quando o operador segue o App link do plano 2
      Então é redirecionado para https://app.test/plans/2

    Cenário alternativo: sem base configurada, o path é relativo ao host do painel
      Dado shared_app_link ausente e um Resource plans com app_link "/plans/{id}"
      Quando o operador segue o App link do plano 2
      Então é redirecionado para /plans/2 no mesmo host do painel

    Cenário alternativo: sem permissão não há ícone nem acesso
      Dado um operador sem :open_app_link (contexto { tenant:, table: } ou { tenant: } para a home)
      Quando ele abre a lista, o show, a visão do tenant ou o dashboard
      Então nenhum ícone external-link aparece
      E GET direto no endpoint responde 403 e não grava evento

    Cenário alternativo: link que depende de coluna mascarada
      Dado app_link "/members/{email}" com email na categoria contact
      Quando o operador sem Reveal de contact abre a lista ou o show
      Então o ícone não aparece e GET no endpoint responde 404 sem gravar evento
      E depois de revelar contact no contexto, o ícone aparece e o redirect leva o email escapado no path

    Cenário alternativo: placeholder sobre coluna oculta
      Dado app_link "/x/{password_digest}" ou "/x/{coluna listada em hide}"
      Quando a classe do Resource é carregada
      Então levanta Lucid::Backoffice::Error::ConfigurationConflict nomeando a coluna

    Cenário alternativo: template inválido
      Dado app_link "schools/{id}" (sem / inicial), "javascript:alert(1)" ou "//evil.test/{id}"
      Quando a classe do Resource é carregada
      Então levanta ConfigurationConflict: o template é um path começando com "/" (não "//") ou uma URL http(s) absoluta

    Cenário alternativo: coluna do placeholder não existe
      Dado app_link "/schools/{codee}" numa tabela sem codee
      Quando roda bin/rails lucid:backoffice:check (ou assert_backoffice_config_valid)
      Então o Diagnostic aponta "codee" com a sugestão "code" e o arquivo e a linha da declaração

    Cenário alternativo: valor vazio no placeholder
      Dado app_link "/schools/{code}" e o registro 9 com code nulo ou vazio
      Quando o operador segue o App link do registro 9
      Então a resposta é 404 "Not found" e nenhum evento é gravado

    Cenário alternativo: host fora da allowlist (fail closed)
      Dado config.app_link_hosts = [/\A[a-z0-9-]+\.app\.test\z/] e uma base que resolve para https://alfa.evil.test
      Quando o operador segue o App link
      Então a resposta é 422 "App link unavailable", sem redirect e sem evento
      E o erro vai para Rails.error.report e para os Diagnostics da página (kind :app_link_host, sem a URL quando redigido)

    Cenário alternativo: base com esquema inválido
      Dado tenant_app_link que devolve "ftp://alfa.app.test" ou "javascript:x"
      Quando o operador segue o App link
      Então a resposta é 422 "App link unavailable", com o mesmo registro em Rails.error.report e Diagnostics

    Cenário alternativo: evento não gravado bloqueia o redirect
      Dado que Activity.record levanta ao gravar backoffice.app_link.open
      Quando o operador segue o App link
      Então o erro propaga e não há redirect (fail closed, como as leituras)

    Cenário alternativo: app_link callable
      Dado app_link(from: %i[slug]) { |row, tenant| "/s/#{row["slug"]}" }
      Quando slug está mascarada e não revelada
      Então o link não é oferecido, igual ao template
      E app_link com bloco sem from: levanta ConfigurationConflict ("app_link with a block needs from:")

    Cenário: impersonação cai no Landing escolhido
      Dado Impersonation.start(operator:, tenant: "alfa", user_id: 7, reason:, landing: "/settings/users?x=1")
      Quando o operador abre a entry URL no host do tenant
      Então o usuário é logado e redirecionado para /settings/users?x=1
      E o landing viaja assinado dentro do token, não como parâmetro solto

    Cenário alternativo: landing inválido vira a raiz
      Dado landing: "https://evil.test/x", "//evil.test", "/\\evil" ou "javascript:x"
      Quando o operador entra
      Então é redirecionado para "/"

    Cenário alternativo: sem landing nada muda
      Dado Impersonation.start sem landing:
      Quando o operador entra
      Então é redirecionado para "/", como na 0.10

    Cenário: app_link_path dentro de uma Action
      Dado o Resource schools com app_link "/schools/{id}" e uma Action on :schools
      Quando o bloco perform chama app_link_path
      Então recebe "/schools/<record.id>" (só path e query, sem host)
      E recebe nil quando a tabela não tem App link ou quando algum placeholder é de coluna que não é public

    Cenário: impersonatable no Resource de users
      Dado config.impersonation com find_user e sign_in configurados
      E class Users < Lucid::Backoffice::Resource; table :users; impersonatable; end
      Quando um operador com :impersonate abre a lista ou o show de users no tenant "alfa"
      Então cada linha tem o ícone log-in (title "Ver como este usuário") na última coluna e o show tem o botão com ícone e label no cabeçalho (featured)
      E o ícone leva ao formulário da Action impersonate_users (reason conforme config.require_reason[:impersonation], preview com o usuário, o tenant e a duração)
      E executar inicia a impersonação e redireciona para a entry URL, com landing = app_link_path do registro (ou "/" sem App link)

    Cenário alternativo: impersonatable com opções
      Dado impersonatable landing: "/painel", danger: :high
      Quando o operador executa
      Então o landing é "/painel" e a confirmação exige digitar o identifier do tenant (o id do registro fora de tenant), regra do runner igual à do destroyable

    Cenário alternativo: impersonatable sem impersonação configurada
      Dado config.impersonation.find_user ou sign_in ausentes
      Quando a classe do Resource com impersonatable é carregada
      Então levanta ConfigurationConflict ("impersonatable needs config.impersonation.find_user and sign_in")

    Cenário alternativo: sem :impersonate não há ícone de impersonar
      Dado um operador sem :impersonate
      Quando abre a lista ou o show de users
      Então nem o ícone log-in nem o botão aparecem, e GET /backoffice/actions/impersonate_users/new responde 403

    Cenário: ícone em qualquer Action
      Dado uma Action com icon :mail
      Quando ela aparece no cabeçalho ou no menu de ações
      Então o botão mostra o SVG mail antes do label
      E icon :inexistente levanta ConfigurationConflict listando os nomes válidos

    Cenário: clique nos ícones da linha não navega pela linha
      Dado uma linha com data-lb-href e os ícones external-link e log-in na última coluna
      Quando o operador clica num ícone
      Então segue o destino do ícone (nova aba para o App link) e não abre o show do registro

    Cenário: lunetamagica com escolas e users
      Dado o lunetamagica na gem v0.11.0
      Quando um sysadmin support lista Escolas (organizations) no back office
      Então cada linha e o show têm o App link para https://<subdomain>.<TENANT_BASE_DOMAIN>/ (sem config nova, via entry_url)
      E o support não vê o ícone log-in em users (só o superadmin, que tem :impersonate)
      E o superadmin, na lista de users de uma escola, impersona pelo ícone log-in e cai em "/" da escola
      E Actions::ImpersonateUser não existe mais

    Cenário: macOS e Linux
      Dado o painel aberto no Chrome em macOS e em Linux
      Quando o operador usa Cmd+clique (macOS) ou Ctrl+clique (Linux) no ícone external-link
      Então o link abre em nova aba, como qualquer <a target="_blank">, sem código específico de sistema

# why

- **Dado real a um clique:** hoje, para ver a escola "alfa" no app, o operador copia o subdomínio da tabela de escolas e monta a URL à mão. O painel mostra o dado mascarado e auditado, mas não leva à tela onde ele vive.
- **Impersonar cai em `/`:** `ImpersonationsController#enter` sempre redireciona para `/` (`app/controllers/lucid/backoffice/impersonations_controller.rb:17`). O operador entra como o usuário e ainda precisa navegar até o problema.
- **Cada app reescreve a impersonação:** o lunetamagica tem `Actions::ImpersonateUser` + `User::Impersonate` escritos à mão para algo que a gem já sabe fazer (`Impersonation.start`). A gem já tem `creatable`/`editable`/`destroyable`, e falta o equivalente para impersonar.
- **Controle na gem:** como o link sai do painel para outro host com dados do registro, a gem precisa garantir o que já garante no resto: permissão negada por padrão, trilha de auditoria, nenhum valor mascarado em URL (`docs/security.md`) e nenhum open redirect.

# how

Contrato comum a todas as tasks:

- **Base do contexto** (`AppLink.base(tenant)`):
  - tenant: `config.tenant_app_link&.call(tenant)`, senão `config.impersonation.entry_url&.call(tenant)`;
  - compartilhado: `config.shared_app_link` (String ou callable sem argumentos);
  - sem nenhum dos dois, a base é `""` (path relativo ao host do painel).
- **Declaração:** `Resource.app_link(template = nil, tenant: nil, from: nil, &block)`.
  - O template é String: path começando com `/` (não `//`) ou URL `http(s)://` absoluta.
  - Os placeholders `{coluna}` seguem `/\{([a-z_][a-z0-9_]*)\}/`.
  - Com bloco, `from:` é obrigatório (lista de colunas, pode ser `[]`) e o bloco recebe `(row, tenant)`.
  - `tenant:` é a coluna cujo valor é o identifier do tenant cuja base se usa.
- **Automático:** o adapter pode responder `tenant_table` → `Lucid::Backoffice::Tenancy::TenantTable = Data.define(:table, :identifier_column)`. A tabela devolvida, sem `app_link` declarado, se comporta como `app_link "/", tenant: <identifier_column>`. O adapter `:lucid_tenancy` responde `TenantTable.new(table: tenant_class.table_name, identifier_column: tenant_class.tenant_identifier.to_s)`.
- **Oferecido (`AppLink.offered?(table:, tenant:, operator:, revealed:)`)**, verificado por tabela e nunca por linha. Só é true quando:
  - existe declaração ou tabela de tenant;
  - o operador tem `:open_app_link` com `{ tenant:, table: }`;
  - toda coluna dependente (placeholders, `from:`, `tenant:`) é visível: `public` ou revelada no contexto.
- **Resolução (`AppLink.resolve(table:, id:, tenant:, revealed:)`)**, só no endpoint:
  1. lê a linha por `Records.find` no schema do contexto (valores crus das colunas dependentes);
  2. valor nulo ou vazio → `nil` (404);
  3. interpola com `ERB::Util.url_encode`, que escapa `/ ? # %` e espaço;
  4. junta base + path; com template absoluto, o template é a URL inteira;
  5. valida: esquema `http`/`https`, ou path relativo começando com `/` e não `//`;
  6. com `config.app_link_hosts` definido (Array de String exata ou Regexp), o host de URL absoluta precisa casar;
  7. falha de validação levanta `AppLink::Unsafe`.
- **Endpoint:** `AppLinksController`.
  - Rotas: `GET data/:table/:id/app` (`record_app_link`), `GET tenants/:tenant_id/data/:table/:id/app` (`tenant_record_app_link`) e `GET tenants/:tenant_id/app` (`tenant_app_link`).
  - Ordem:
    1. `authorize!(:open_app_link, ...)` (403);
    2. `offered?` (404);
    3. resolve (404 ou 422 em `Unsafe`);
    4. grava `backoffice.app_link.open` via `PanelActivity` com subjects `Table` e payload `{ target: "record" | "tenant" }`, nunca com a URL;
    5. `redirect_to url, allow_other_host: true` com `Referrer-Policy: no-referrer` e `Cache-Control: no-store`.
  - `Unsafe` → `Rails.error.report`, `Current.diagnostics_request&.record_problem(:app_link_host, "app_link", detail: redigido ? nil : host)` e `render plain: "App link unavailable", status: 422`.
- **Landing:**
  - o token passa a assinar `{ "id" => id, "landing" => landing }`;
  - `enter` devolve `[impersonation, landing]`;
  - o landing é válido só se casar com `\A/(?![/\\])[^\s\\]*\z`, e fora disso é `"/"`.
- **Ícones:** `Icons::SVG` ganha
  - `external_link: '<path d="M15 3h6v6M10 14 21 3"/><path d="M18 13v6a2 2 0 0 1-2 2H5a2 2 0 0 1-2-2V8a2 2 0 0 1 2-2h6"/>'`
  - `log_in: '<path d="M15 3h4a2 2 0 0 1 2 2v14a2 2 0 0 1-2 2h-4M10 17l5-5-5-5M15 12H3"/>'` (Lucide, ISC, já no `NOTICE`).
- **Feature flag:** não. A mudança é aditiva e invisível até o app declarar `app_link`/`impersonatable`, configurar a base ou dar `:open_app_link`. Sem a permissão, que é negada por padrão, nenhum ícone aparece. Isso vale inclusive para a home do tenant que "vem de graça": ela só surge quando o app concede `:open_app_link`.
- **Telas criadas ou editadas (gem):** `/backoffice` (dashboard), `/backoffice/tenants/:tenant_id` (visão do tenant), `/backoffice/data/:table` e `/backoffice/tenants/:tenant_id/data/:table` (lista), `/backoffice/data/:table/:id` e `/backoffice/tenants/:tenant_id/data/:table/:id` (show), `/backoffice/actions/:action_key/new` (botão com ícone). Rotas novas: `.../app`. A gem não tem staging (sem `AGENTS.md`, `staging: none`); o ping é feito no staging do lunetamagica (PR 7).
- **TDD:** em cada PR, o tester escreve primeiro os testes que falham, a partir dos cenários citados (só ele edita `test/**`); depois vem a implementação mínima; por fim, `test.diff` e lint verdes. A suíte completa roda só no CI do PR.

## PR 1 — Núcleo do App link, sem uso (branch: `feat/app-links-1`, base: `main`)
**Entrega:** `AppLink` (base, `offered?`, `resolve`, `Unsafe`), DSL `Resource.app_link`, `config.tenant_app_link`/`shared_app_link`/`app_link_hosts`, permissão `:open_app_link`, `tenant_table` no adapter, ícones novos e checagem de Diagnostics.
**Arquivos:** Create `lib/lucid/backoffice/app_link.rb`; Modify `lib/lucid/backoffice.rb` (require), `lib/lucid/backoffice/configuration.rb` (attrs + `validate!` de `app_link_hosts`: Array de String/Regexp, senão `ConfigurationConflict`; `shared_app_link` aceita String `http(s)://` absoluta ou callable, e outra coisa levanta `ConfigurationConflict`; `tenant_app_link` aceita só callable), `lib/lucid/backoffice/resource.rb` (`app_link`, `app_link_declaration`, validação do template, rejeição de coluna oculta via `reject_hidden!`), `lib/lucid/backoffice/authorization.rb` (`:open_app_link` em `PERMISSIONS`), `lib/lucid/backoffice/tenancy.rb` (`TenantTable`, `tenant_table(adapter)` que devolve nil quando o adapter não responde), `lib/lucid/backoffice/adapters/lucid_tenancy.rb` (`tenant_table`), `lib/lucid/backoffice/icons.rb`, `lib/lucid/backoffice/diagnostics.rb` (`check_resource`: placeholders, `from:` e `tenant:` via `check_column`) — Test `test/lucid/backoffice/app_link_test.rb` (novo), `test/lucid/backoffice/resource_test.rb`, `test/lucid/backoffice/configuration_test.rb`, `test/lucid/backoffice/adapters/lucid_tenancy_test.rb`, `test/lucid/backoffice/diagnostics_test.rb`, `test/lucid/backoffice/authorization_test.rb`.
**Cenários:** template inválido, placeholder sobre coluna oculta, coluna inexistente, callable sem `from:`, resolução (escape, base tenant/compartilhada/relativa, `tenant:`, tenant_class automática, tenant_app_link vence entry_url), valor vazio → nil, allowlist e esquema → `Unsafe`, `offered?` com máscara e permissão.
**Pronto para prod:** nada chama `AppLink` ainda, e as declarações novas são opcionais.
**Valida:** `bin/rails test test/lucid/backoffice/app_link_test.rb test/lucid/backoffice/resource_test.rb test/lucid/backoffice/configuration_test.rb test/lucid/backoffice/adapters/lucid_tenancy_test.rb test/lucid/backoffice/diagnostics_test.rb test/lucid/backoffice/authorization_test.rb` + lint (`bundle exec rubocop`) + commit `feat: app link core, config and resource dsl`.

## PR 2 — Endpoint auditado do App link (branch: `feat/app-links-2`, base: `feat/app-links-1`)
**Entrega:** as três rotas `.../app`, o `AppLinksController` com a ordem do contrato (403 → 404 → 422 → evento → redirect) e os helpers de href no `ApplicationController`.
**Arquivos:** Modify `config/routes.rb`; Create `app/controllers/lucid/backoffice/app_links_controller.rb`; Modify `app/controllers/lucid/backoffice/application_controller.rb` (helpers `lb_app_link_offered?(table)`, `lb_record_app_link_path(table, id)`, `lb_tenant_app_link_path(tenant)`, que respeitam o contexto atual), `lib/lucid/backoffice/panel_activity.rb` (`app_link(table:, id:, tenant:, target:)`), `config/locales/en.yml`, `config/locales/pt-BR.yml` (`open_in_app`: "Open in app" / "Abrir no app"; `app_link_unavailable`) — Test `test/integration/app_link_test.rb` (novo).
**Cenários:** home do tenant (redirect, headers, evento), tenant_app_link explícito, tenant_class, template, `tenant:` com tenant inexistente → 404, shared_app_link, base relativa, sem permissão → 403, coluna mascarada → 404 e após Reveal → 302, valor vazio → 404, allowlist/esquema → 422 + `Rails.error` + Diagnostic, evento que falha bloqueia o redirect.
**Pronto para prod:** endpoint aditivo, sem link na UI ainda. Com a permissão negada por padrão, ele responde 403.
**Valida:** `bin/rails test test/integration/app_link_test.rb` + lint + commit `feat: audited app link endpoint`.

## PR 3 — Ícone de App link nas telas (branch: `feat/app-links-3`, base: `feat/app-links-2`)
**Entrega:** ícone `external-link` (`title`/`aria-label` "Abrir no app", `target="_blank" rel="noopener noreferrer"`) no cabeçalho do show, no cabeçalho da visão do tenant, na última coluna da lista e na última coluna da tabela de tenants do dashboard, só quando `lb_app_link_offered?` (ou `:open_app_link` com `{ tenant: }` para a home).
**Arquivos:** Create `app/views/lucid/backoffice/ui/_app_link.html.erb` (o `<a>` com `Icons.svg(:external_link)`), `app/views/lucid/backoffice/ui/_row_links.html.erb` (célula `td.lb-row-links` com os ícones da linha); Modify `app/views/lucid/backoffice/ui/_page_header.html.erb` (local `app_link:` renderizado antes das ações), `app/views/lucid/backoffice/ui/_table.html.erb` (local opcional `row_links: ->(cells) { html | nil }` que acrescenta `<th>` vazio e `<td>` final), `app/views/lucid/backoffice/records/index.html.erb`, `app/views/lucid/backoffice/records/show.html.erb`, `app/views/lucid/backoffice/tenants/show.html.erb`, `app/views/lucid/backoffice/dashboard/show.html.erb`, `app/assets/lucid_backoffice.css` (`.lb-row-links`, `.lb-icon-button`: alvo de clique de 28px, cor `--lb-muted`, hover `--lb-link`) — Test `test/integration/panel_test.rb`, `test/integration/layout_test.rb`.
**Cenários:** home do tenant (presença do ícone e href no cabeçalho e no dashboard), tenant_class na lista e no show, sem permissão sem ícone, coluna mascarada sem ícone, clique no ícone não navega pela linha (o JS atual já ignora `<a>` dentro de `tr[data-lb-href]`: teste de markup, mais verificação manual no Chrome), macOS/Linux (`target=_blank`, sem JS próprio).
**Pronto para prod:** sem declaração e sem permissão a UI fica idêntica, porque a coluna só existe quando algum ícone é oferecido para a tabela.
**Valida:** `bin/rails test test/integration/panel_test.rb test/integration/layout_test.rb` + lint + commit `feat: app link icon on record, list and tenant`.

## PR 4 — Landing da impersonação e app_link_path (branch: `feat/app-links-4`, base: `feat/app-links-3`)
**Entrega:** `Impersonation.start(..., landing: nil)`, landing assinado no token, `enter` redirecionando para ele (validado), e `Action#app_link_path`.
**Arquivos:** Modify `lib/lucid/backoffice/impersonation.rb` (`start` aceita `landing:`; `entry_url(impersonation, tenant, landing)`; `enter` devolve `[impersonation, landing]` e aceita só payload Hash com `"id"`), `app/controllers/lucid/backoffice/impersonations_controller.rb` (`redirect_to landing`), `lib/lucid/backoffice/action.rb` (`app_link_path`: path + query do App link do `record` com `record.attributes` como linha, nil sem declaração ou com dependência não `public`), `lib/lucid/backoffice/app_link.rb` (`path_for(table:, row:, tenant:)` reaproveitado) — Test `test/lucid/backoffice/impersonation/start_test.rb`, `test/lucid/backoffice/impersonation/token_test.rb`, `test/integration/impersonation_entry_test.rb`, `test/lucid/backoffice/action/dsl_test.rb`.
**Cenários:** impersonação cai no Landing, landing inválido vira a raiz, sem landing nada muda, `app_link_path` dentro de uma Action.
**Pronto para prod:** sem `landing:` o comportamento é o da 0.10. Tokens antigos expiram em 60 s, então o formato novo não convive com tokens vivos depois do deploy.
**Valida:** `bin/rails test test/lucid/backoffice/impersonation/start_test.rb test/lucid/backoffice/impersonation/token_test.rb test/integration/impersonation_entry_test.rb test/lucid/backoffice/action/dsl_test.rb` + lint + commit `feat: impersonation landing and app_link_path`.

## PR 5 — Ícone em Action e impersonatable (branch: `feat/app-links-5`, base: `feat/app-links-4`)
**Entrega:**
- `Action.icon(name)`, validado contra `Icons::NAMES`, renderizado antes do label no cabeçalho e no menu.
- `Resource.impersonatable(landing: nil, danger: nil, &block)`, que gera a Action `impersonate_<table>`:
  - `on(table)`, label I18n `lucid_backoffice.impersonate`, `permission(:impersonate)`, `reason_kind(:impersonation)`, `featured`, `icon(:log_in)` e `danger` só se passado;
  - preview com usuário `#id`, label do tenant e duração em minutos;
  - perform via `Impersonation.start(operator: Current.actor, tenant:, user_id: record.id, reason:, landing: landing || app_link_path)` e `redirect_to { |(_, url)| url }`;
  - falha na declaração sem `find_user`/`sign_in`.
- Ícone `log-in` na última coluna da lista (célula `_row_links`) quando a tabela tem `impersonatable` e o operador tem `:impersonate` com `{ tenant:, action: key }`.

**Arquivos:** Modify `lib/lucid/backoffice/action.rb` (`icon`), `lib/lucid/backoffice/resource.rb` (`impersonatable`, `impersonatable_action`), `app/views/lucid/backoffice/ui/_actions.html.erb`, `app/views/lucid/backoffice/ui/_row_links.html.erb`, `app/views/lucid/backoffice/records/index.html.erb`, `app/assets/lucid_backoffice.css` (ícone dentro de `.lb-button`), `config/locales/en.yml`, `config/locales/pt-BR.yml` (`impersonate`: "View as this user" / "Ver como este usuário"; textos do preview) — Test `test/lucid/backoffice/action/dsl_test.rb`, `test/lucid/backoffice/resource_test.rb`, `test/integration/actions_test.rb`, `test/integration/impersonation_test.rb`.
**Cenários:** impersonatable no Resource de users, impersonatable com opções, impersonatable sem impersonação configurada, sem `:impersonate` não há ícone, ícone em qualquer Action, clique nos ícones da linha.
**Pronto para prod:** aditivo; só aparece em Resources que declaram `impersonatable` ou Actions com `icon`.
**Valida:** `bin/rails test test/lucid/backoffice/action/dsl_test.rb test/lucid/backoffice/resource_test.rb test/integration/actions_test.rb test/integration/impersonation_test.rb` + lint + commit `feat: action icon and impersonatable resource`.

## PR 6 — Docs e release 0.11.0 (branch: `feat/app-links-6`, base: `feat/app-links-5`)
**Entrega:** versão `0.11.0`, CHANGELOG, documentação e tag `v0.11.0` depois do merge.
**Arquivos:** Modify `lib/lucid/backoffice/version.rb` (`0.11.0`), `CHANGELOG.md` (seção `## 0.11.0` com App link, impersonatable, landing e icon), `README.md` (menção a App links); docs: Create `docs/app-links.md`; Modify `docs/impersonation.md` (landing, impersonatable), `docs/resources.md` (`app_link`, `impersonatable`), `docs/actions.md` (`icon`, `app_link_path`), `docs/configuration.md` (`tenant_app_link`, `shared_app_link`, `app_link_hosts`), `docs/security.md` (endpoint, allowlist, máscara, Referrer-Policy), `docs/tenancy.md` (`tenant_table` opcional do adapter) — Test `test/lucid/backoffice/release_test.rb` (versão e CHANGELOG).
**`docs/app-links.md` precisa documentar bem a allowlist (Q13):**
- a base vem de código do app (lambda), por isso é confiável e a gem não deriva o host dela;
- placeholders só preenchem o path e são escapados (`/ ? # %` inclusive), então um dado da linha nunca troca o host;
- `config.app_link_hosts` é a trava opcional: se definida, URL absoluta fora dela não redireciona (422, `Rails.error.report`, Diagnostic `:app_link_host`);
- o template absoluto (`"https://{subdomain}.x.com/"`) põe dado da linha no host, e é exatamente o caso em que a allowlist é recomendada;
- a resolução acontece no clique, então o HTML nunca contém a URL final.

**Pronto para prod:** só docs e versão.
**Valida:** `bin/rails test test/lucid/backoffice/release_test.rb` + lint + commit `chore: release 0.11.0`. Depois do merge de toda a pilha na `main`: `git tag v0.11.0 <merge sha> && git push origin v0.11.0` (tag autorizada nesta spec).

## PR 7 — lunetamagica adota 0.11.0 com escolas e users (repo `brazza.tech/lunetamagica`, branch: `feat/backoffice-app-links`, base: `main`)
**Repo:** `/Users/gporpino/workspace/brazza.tech/lunetamagica` (paths relativos a `modules/core/code/`).
**Entrega:** gem `v0.11.0`, App link das escolas (automático via `tenant_class` Organization + `entry_url` atual), `impersonatable` em users, remoção da Action manual e `:open_app_link` para o `support`.
**Arquivos:** Modify `Gemfile` (`tag: 'v0.11.0'`), `Gemfile.lock` (`bundle update lucid-backoffice --conservative`), `app/backoffice/resources/users.rb` (`impersonatable`), `app/core/models/sysadmin_ability.rb` (`SUPPORT` += `:open_app_link`); Delete `app/backoffice/actions/impersonate_user.rb`; `app/core/cases/user/impersonate.rb` só sai se `grep -rn "User::Impersonate" app lib` não achar outro uso (senão fica) — Test `test/core/models/sysadmin_ability_test.rb` e os testes que citam `ImpersonateUser`/`User::Impersonate` (tester ajusta ou remove).
**Salto 0.9 → 0.11:** antes do bump, revisar o CHANGELOG 0.10.0/0.10.1/0.11.0 contra o `config/initializers/lucid_backoffice.rb`. Atividade recente no dashboard vem ligada por padrão (manter, ou `config.dashboard_activity = false` se o usuário pedir) e o `_stat_card` recebe `result`/`ctx`. Também conferir que `organizations.subdomain` segue `public` em `config/data_classification.yml` (hoje é, na linha 6) e rodar `bin/rails lucid:backoffice:check` sem problemas novos.
**Pronto para prod:** sem config nova; o `support` passa a ver o ícone de escolas e o superadmin troca a Action manual pela declarativa (mesmo efeito, agora com ícone e landing).
**Valida:** `test.diff` do lunetamagica + lint do repo + `bin/rails lucid:backoffice:check` + commit `feat: adopt lucid-backoffice 0.11 app links`. Integração `pr` (default; o `AGENTS.md` dele não declara `## Integração`). Após o merge na `main` (deploy em staging), ping com retry limitado:
- `https://staging.lunetamagica.com.br/backoffice` (dashboard, ícone por escola);
- `https://staging.lunetamagica.com.br/backoffice/data/organizations` (lista de escolas);
- `https://staging.lunetamagica.com.br/backoffice/tenants/<subdomain de uma escola de staging>/data/users` (lista de users).

  Todos 2xx, ou 3xx para login marcado "exige auth".

## SEQUENCE
1. #<pr1> — Núcleo do App link, sem uso
2. #<pr2> — Endpoint auditado do App link
3. #<pr3> — Ícone de App link nas telas
4. #<pr4> — Landing da impersonação e app_link_path
5. #<pr5> — Ícone em Action e impersonatable
6. #<pr6> — Docs e release 0.11.0 (+ tag `v0.11.0`)
7. lunetamagica#<pr7> — adota 0.11.0 com escolas e users (só depois da tag)
Merge in this order: #<pr1> #<pr2> #<pr3> #<pr4> #<pr5> #<pr6>, tag v0.11.0, lunetamagica#<pr7>

# definition of done

- [x] Todo cenário de "acceptance criteria" foi validado (automatizado ou verificado com comando exato)
- [x] Testes automáticos passando — `test.diff` e lint locais verdes e CI do PR verde (a suíte completa roda só no CI, nunca local)
- [x] Toda task do "how" executada
- [x] Documentação atualizada (ver `## documentation`)
- [x] Staging: gem sem staging (`staging: none`, sem `AGENTS.md`); lunetamagica com merge na `main` feito e as três rotas do PR 7 respondendo no ping (tabela `rota | status | resultado`)
- [ ] Banner `FINISHED` impresso como última saída (`br4zz4:finish`, Step 7), só com todos os itens acima marcados
- [x] Cada PR da sequência validado isoladamente (build e testes verdes sem os PRs seguintes)
- [x] Último PR liga a funcionalidade e remove código temporário (PR 7: `Actions::ImpersonateUser` removida; sem flag a remover)
- [x] Cenário "home do tenant sem configuração nova": teste de integração do ícone no cabeçalho e no dashboard, do href, de `target`/`rel`, do 302, dos headers `Referrer-Policy`/`Cache-Control` e do evento sem URL
- [x] Cenário "tenant_app_link explícito vence o entry_url": teste unitário de `AppLink.base`
- [x] Cenário "linha da tabela da tenant_class": teste com adapter que responde `tenant_table` (lista, show e redirect) e teste do `tenant_table` do adapter `:lucid_tenancy`
- [x] Cenário "app_link declarado por template": teste do escape (`a%20b%2Fc`) e dos subjects do evento
- [x] Cenário "app_link com tenant:": teste do redirect e do 404 sem evento para tenant inexistente
- [x] Cenário "tabela compartilhada usa shared_app_link": teste do redirect absoluto
- [x] Cenário "sem base configurada": teste do redirect relativo
- [x] Cenário "sem permissão": teste de ausência do ícone nas quatro telas e do 403 sem evento
- [x] Cenário "coluna mascarada": teste do 404 sem Reveal e do 302 com Reveal
- [x] Cenário "placeholder sobre coluna oculta": teste de `ConfigurationConflict` (secret_columns, `hide` e categoria `secret`)
- [x] Cenário "template inválido": teste de `ConfigurationConflict` para os três casos
- [x] Cenário "coluna do placeholder não existe": teste do Diagnostic com sugestão e local da declaração
- [x] Cenário "valor vazio no placeholder": teste do 404 sem evento
- [x] Cenário "host fora da allowlist": teste do 422, de `Rails.error.report` e do Diagnostic `:app_link_host` redigido
- [x] Cenário "base com esquema inválido": teste do 422 para `ftp:` e `javascript:`
- [x] Cenário "evento não gravado bloqueia o redirect": teste com `Activity.record` levantando
- [x] Cenário "app_link callable": teste de `from:` obrigatório e da máscara
- [x] Cenário "impersonação cai no Landing": teste de integração do `enter` redirecionando para o path assinado
- [x] Cenário "landing inválido vira a raiz": teste dos quatro casos
- [x] Cenário "sem landing nada muda": teste de regressão do redirect para "/"
- [x] Cenário "app_link_path dentro de uma Action": teste do path e dos dois casos nil
- [x] Cenário "impersonatable no Resource de users": teste do ícone na linha, do botão no show, do formulário, do preview e do redirect com landing
- [x] Cenário "impersonatable com opções": teste de `landing:` e `danger: :high`
- [x] Cenário "impersonatable sem impersonação configurada": teste de `ConfigurationConflict`
- [x] Cenário "sem :impersonate": teste da ausência dos ícones e do 403 no `new`
- [x] Cenário "ícone em qualquer Action": teste do SVG no botão e do `ConfigurationConflict` para nome inválido
- [x] Cenário "clique nos ícones da linha": teste de markup (`<a>` dentro de `tr[data-lb-href]`) + verificação manual no Chrome de que o clique segue o ícone e não abre o show
- [ ] Cenário "lunetamagica com escolas e users": teste do `SysadminAbility` (`support` tem `:open_app_link` e não tem `:impersonate`) + verificação manual no app local: ícone nas escolas leva a `<subdomain>.localhost`, superadmin impersona pelo ícone de users e cai em "/"
- [x] Cenário "macOS e Linux": verificação manual de Cmd+clique (macOS) e do markup `target="_blank"` (mesmo caminho em Linux, sem JS próprio)
- [x] Tag `v0.11.0` criada no merge da pilha e lunetamagica apontando para ela no `Gemfile.lock`
- [x] `bin/rails lucid:backoffice:check` no lunetamagica sem problemas novos

## documentation

- `docs/CONTEXT.md`: termos **App link** e **Landing** (já registrados nesta entrevista).
- Create `docs/app-links.md` (base, template, automático por `tenant_table`, permissão, máscara, endpoint e auditoria, allowlist documentada como no PR 6).
- Update `docs/impersonation.md`, `docs/resources.md`, `docs/actions.md`, `docs/configuration.md`, `docs/security.md`, `docs/tenancy.md`, `README.md`, `CHANGELOG.md`.

## evidência de execução (2026-12-03)

- **Gem:** PRs #93 #94 #95 #96 #97 #99 mergeados em ordem, CI verde em cada um (ubuntu 3.2/3.4 e macOS 3.4) e na `main` (`710cd68`, run success); tag `v0.11.0` em `710cd68`. Suíte local por arquivos tocados: 887 runs, 2628 assertions, 0 falhas; suíte completa só no CI (1954 runs na `main` do CI, success).
- **Review (reviewer, `main...feat/app-links-5`):** sem [CRÍTICO]; 2 [MAJOR] corrigidos no PR #99 (open redirect por bloco de `app_link`, bloco sem escape) com testes; outros achados corrigidos (id estrito `\A\d+\z`, landing validado no `impersonatable`, erro da lambda de base no dashboard) ou registrados em #98.
- **lunetamagica:** PR brazza-tech/lunetamagica#353 (gem `v0.9.0` → `v0.11.0`, `impersonatable` em users, `Actions::ImpersonateUser` e `User::Impersonate` removidos, `:open_app_link` para `support`), CI verde (lint, audit, test), mergeado (`dbdbcb09`); deploy `staging · core.2026-12-03.003` success.
- **Ping staging** (`https://staging.lunetamagica.com.br`):

| rota | status | resultado |
|---|---|---|
| `/up` | 200 | ok |
| `/backoffice` | 302 → `/backoffice/sysadmins/sign_in` | ok, exige auth |
| `/backoffice/data/organizations` | 302 → `/backoffice/sysadmins/sign_in` | ok, exige auth |
| `/backoffice/tenants/demo/data/users` | 302 → `/backoffice/sysadmins/sign_in` | ok, exige auth (subdomínio `demo` ilustrativo) |

- **Verificação em navegador (2026-12-07), app dummy da gem em WEBrick + Chrome headless via `puppeteer-core`:** 14 checks.
  - macOS (Google Chrome): 13/13 aplicáveis. Ícone `external-link` com `target=_blank` e `rel="noopener noreferrer"`; href é a rota `.../app`, nunca a URL final; clique simples abre nova aba e não navega a atual nem abre o show; Cmd+clique abre nova aba; clique numa célula comum abre o show (controle); clique no `log-in` vai ao formulário da Action e não ao show; show tem o ícone no cabeçalho e o botão da Action com ícone; visão do tenant e tabela de tenants do dashboard têm o ícone. Ctrl+clique no macOS é o clique direito (menu de contexto), então não abre aba; é comportamento do sistema.
  - Linux (Chromium 156 em Debian, container): 13/13, com Ctrl+clique abrindo nova aba sem navegar a atual.
- **`lucid:backoffice:check` com escola provisionada** (lunetamagica, `RAILS_ENV=test`, tenant `testorg` com schema, via `Diagnostics.check`, o que a task roda): 5 problemas, nenhum de `app_link` nem de `impersonatable` (`Resources::Users.impersonatable_action` → `impersonate_users`). Os 5 já existiam e só aparecem com o checker da 0.10: 3 índices ausentes (`job_failures.job_class`, `sysadmins.role`, `users.role`) e `creatable :name/:email` como "coluna inexistente" (falso positivo para `with:`, issue aberta na gem).
- **Pendência manual (sem marcar):** fluxo no app local do lunetamagica (ícone das escolas → `<subdomain>.localhost`; impersonação pelo ícone de users caindo em `/`). Coberto por 10 testes de integração do luneta no CI (`backoffice_app_links_test.rb`) e pelo deploy em staging, mas não rodei o app local.
