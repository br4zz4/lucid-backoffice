---
title: Busca de tenants no servidor, com recentes e paginação
status: done
created: 2026-11-30
updated: 2026-12-01
owner: "@oporpino"
certainty: high
---

# Busca de tenants no servidor, com recentes e paginação

> **TLDR**: a gem 0.8.0 deixa de carregar todos os tenants na página. O seletor de contexto mostra os 5 tenants recentes do operador e busca no servidor ao digitar; a tabela de tenants do dashboard busca e pagina no servidor. Tudo isso só quando o adapter implementa o método opcional `search`; os demais adapters mantêm o filtro no navegador da 0.7.0.

Depende de: `docs/specs/20261130213000_ui_refresh_schemes_palette.md` (0.7.0: seletor, avatar, tabela de tenants e filtro no navegador). Protótipo: `docs/prototypes/20261130_ui_refresh.html`.

# what

Como operador de um painel com centenas de escolas, quero achar um tenant digitando parte do nome e voltar rápido aos que usei por último, para não rolar uma lista enorme nem esperar a página carregar todos.

## out of scope

- Mudar o lucid-tenancy: o adapter da gem busca pelo model do tenant via ActiveRecord.
- Busca por outros campos além do nome (`name`, quando existir) e do identifier.
- Recentes persistidos fora da sessão (banco, por operador).
- Busca fuzzy, por acentos ou ranking. É `ILIKE` com `%termo%`.
- Atalho global (Cmd+K).
- Feature flag: não há (ver `# how`).

## acceptance criteria

    Cenário: seletor mostra recentes com a busca vazia
      Dado o adapter lucid_tenancy com 300 tenants e o operador que visitou "acme", "bluebird" e "cafe" nessa ordem
      Quando ele abre o seletor de contexto
      Então a lista mostra "cafe", "bluebird" e "acme", nessa ordem, sob o título "Recentes"
      E o HTML da página não contém os outros 297 tenants

    Cenário: recentes limitados a 5 e sem repetição
      Dado o operador que visitou 7 tenants diferentes e depois voltou a "acme"
      Quando ele abre o seletor
      Então aparecem 5 tenants, com "acme" primeiro e sem duplicata

    Cenário: recente que sumiu ou ficou proibido não aparece
      Dado "acme" nos recentes da sessão, e depois o tenant apagado ou o operador sem :view_tenant nele
      Quando o seletor é exibido
      Então "acme" não aparece e não há erro

    Cenário: digitar busca no servidor
      Dado o seletor aberto
      Quando o operador digita "blue" e para de digitar por 250 ms
      Então o navegador faz GET /backoffice/context/tenants?q=blue
      E a lista mostra até 20 tenants cujo nome ou identifier contém "blue", sem diferenciar maiúsculas, em ordem de identifier
      E sem resultado aparece "Nenhum tenant encontrado"

    Cenário: resposta antiga não sobrescreve a nova
      Dado o operador que digita "b" e logo "bl"
      Quando a resposta de "b" chega depois da de "bl"
      Então a lista continua mostrando o resultado de "bl"

    Cenário: busca respeita permissão
      Dado um operador sem :view_tenant
      Quando ele chama GET /backoffice/context/tenants?q=a
      Então a resposta é 403
      E para um operador com :view_tenant global mas negado no tenant "secreto", "secreto" não aparece no resultado

    Cenário: termo com curinga é literal
      Dado tenants "a_b" e "axb"
      Quando o operador busca "a_b"
      Então só "a_b" aparece

    Cenário: dashboard busca e pagina no servidor
      Dado 300 tenants e page_size 25
      Quando o operador abre o dashboard
      Então a tabela mostra os 25 primeiros por identifier e o pager com 12 páginas
      E enviar a busca "blue" recarrega com ?q=blue, mostrando só os que casam, com o pager recalculado
      E a página 2 com busca mantém o q no link do pager

    Cenário: adapter sem search mantém o comportamento da 0.7.0
      Dado um adapter próprio que não responde a search
      Quando o operador abre o seletor e o dashboard
      Então a lista completa vem no HTML e a busca filtra no navegador, como na 0.7.0
      E GET /backoffice/context/tenants responde 404

    Cenário: sem JavaScript
      Dado o navegador sem JS e o adapter com search
      Quando o operador abre o seletor
      Então ele vê os recentes e um link "Ver todos" para o dashboard, onde a busca é um form GET comum

# why

- O seletor e o dashboard da 0.7.0 recebem `tenancy.tenants` inteiro. Com centenas de escolas, a página pesa, e cada request chama `authorize` uma vez por tenant (`context_switch_tenants`).
- Operadores de suporte voltam sempre às mesmas poucas escolas. Os recentes resolvem o caso comum sem digitar.
- O contrato opcional preserva os adapters de terceiros.

# how

Repo: gem em `~/workspace/br4zz4/lucid-backoffice`. Testes locais só dos arquivos tocados (`bundle exec rake test TEST=<arquivo>`); a suíte completa roda no CI. A gem não declara staging; o ping roda no luneta (spec `lunetamagica/docs/specs/20261130213300_luneta_backoffice_best.md`).

**Feature flag:** não. A mudança é ligada pela capacidade do adapter (`respond_to?(:search)`), não por flag. Adapter sem `search` não muda de comportamento.

**Telas:** dashboard `/backoffice` (tabela de tenants) e o seletor em todas as páginas; nova rota `GET /backoffice/context/tenants` (fragmento HTML).

**Contrato do adapter (opcional):**
- `search(query, limit:, offset:)` → `Array` de tenants, em ordem estável. `query` vazio lista todos.
- `count(query)` → `Integer` com o total que `search` percorreria.
- Implementar só um dos dois é erro de boot (`ConfigurationConflict`, "adapter must implement both search and count").

## PR 1 — Contrato `search`/`count` e recentes na sessão (branch: `feat/tenant-search-1`, base: `main`)
**Entrega:** o adapter lucid_tenancy busca e conta; a sessão guarda os recentes. Nenhuma tela muda.
**Arquivos:** Modify `lib/lucid/backoffice/adapters/lucid_tenancy.rb`, `lib/lucid/backoffice/tenancy.rb` (doc do contrato + `searchable?` + checagem de par), `app/controllers/lucid/backoffice/application_controller.rb` (`remember_tenant`, `recent_tenants`) — Test `test/lucid/backoffice/adapters/lucid_tenancy_test.rb`, `test/lucid/backoffice/tenancy_test.rb`, `test/integration/layout_test.rb`.
**Passos:**
1. Testes que falham: "termo com curinga é literal", busca por nome/identifier sem diferenciar maiúsculas, ordem, `limit`/`offset`, `count`, adapter com só um dos métodos falha, recentes (ordem, limite 5, sem repetição).
2. `LucidTenancy#search(query, limit:, offset:)` e `#count(query)`:
   - `klass = Lucid::Tenancy.tenant_class`, `column = klass.tenant_identifier`, `table = klass.arel_table`;
   - com `query` não vazio: `pattern = "%#{klass.sanitize_sql_like(query.to_s.strip)}%"`, `condition = table[column].matches(pattern)` e `.or(table[:name].matches(pattern))` se `klass.column_names.include?("name")`;
   - `search` → `klass.where(condition).order(column).limit(limit).offset(offset).to_a`; `count` → `klass.where(condition).count`.
3. `Tenancy.searchable?(adapter)` = `respond_to?(:search) && respond_to?(:count)`; a checagem de par roda onde `config.validate!` é chamado no boot.
4. `remember_tenant`: `before_action` no `ApplicationController`. Quando `current_tenant` existe, `session[:lb_recent_tenants] = ([identifier] + (session[:lb_recent_tenants] || [])).uniq.first(5)`. Atribui um array novo, nunca altera no lugar (learning da 0.5.5 com `activerecord-session_store`).
5. `recent_tenants` (helper): `session[:lb_recent_tenants]` mapeado por `tenancy.find`, sem `nil`, filtrado por `allowed?(:view_tenant, { tenant: })`.
6. Commit `feat: tenant search contract and recent tenants`.
**Pronto para prod:** código novo sem uso na tela; a sessão ganha uma chave pequena (5 identifiers).
**Valida:** `bundle exec rake test TEST="test/lucid/backoffice/{tenancy,adapters/lucid_tenancy}_test.rb"`.

## PR 2 — Seletor com recentes e busca remota (branch: `feat/tenant-search-2`, base: `feat/tenant-search-1`)
**Entrega:** com adapter pesquisável, o seletor mostra recentes e busca no servidor.
**Arquivos:** Modify `config/routes.rb`, `app/controllers/lucid/backoffice/tenants_controller.rb` (ação `search`), `app/views/lucid/backoffice/shared/_context.html.erb`, `app/assets/lucid_backoffice.js`, `config/locales/pt-BR.yml`, `config/locales/en.yml`; Create `app/views/lucid/backoffice/tenants/_switcher_items.html.erb` — Test `test/integration/panel_test.rb`, `test/integration/access_test.rb` (lista de rotas, se ela enumerar GETs).
**Passos:**
1. Testes que falham: "seletor mostra recentes", "recentes limitados", "recente que sumiu", "busca respeita permissão", rota 404 sem `search`, fragmento com até 20 itens e "sem JavaScript" (link "Ver todos").
2. Rota `get "context/tenants", to: "tenants#search", as: :context_tenants` (fora do `scope "tenants/:tenant_id"`, para não colidir com um tenant chamado "search").
3. `TenantsController#search`:
   - 404 se `!Tenancy.searchable?`; `authorize!(:view_tenant)` (global);
   - `tenancy.search(params[:q].to_s.first(100), limit: 20, offset: 0)` filtrado por `allowed?(:view_tenant, { tenant: })`;
   - `render partial: "lucid/backoffice/tenants/switcher_items", locals: { tenants:, current: current_tenant_identifier }` com `layout: false` e `Cache-Control: no-store`.
4. `_switcher_items`: os `<li>` do seletor (mesmo markup da 0.7.0) ou o `<p data-lb-switcher-empty>`.
5. `_context`, com adapter pesquisável:
   - a lista inicial é `recent_tenants`, sob `<small>` "Recentes";
   - a busca ganha `data-lb-switcher-url="<context_tenants_path>"`;
   - no rodapé do popover, um link "Ver todos" para `lb_root_path` (dashboard).
   - Sem adapter pesquisável: o markup da 0.7.0, intacto.
6. JS (bloco `[data-lb-switcher]`), quando há `data-lb-switcher-url`:
   - a cada `input`, `clearTimeout` e um timer de 250 ms;
   - com termo vazio, restaura o HTML dos recentes guardado na abertura;
   - senão, `fetch(url + "?q=" + encodeURIComponent(term), { credentials: "same-origin", headers: { Accept: "text/html" } })` com um contador de sequência; a resposta só é aplicada se `seq === latest`;
   - erro de rede mostra `search_failed` no lugar da lista;
   - Enter e Esc como na 0.7.0. Sem a URL, o filtro local da 0.7.0 continua.
   - O timer de 250 ms é debounce de UI, não espera de trabalho assíncrono.
7. Locales: `recent_tenants` ("Recentes"/"Recent"), `all_tenants` ("Ver todos"/"See all"), `search_failed` ("Não foi possível buscar"/"Search failed").
8. Commit `feat: context switcher with recent tenants and server search`.
**Pronto para prod:** adapters sem `search` não mudam; com `search`, o destino dos links é o mesmo.
**Valida:** `bundle exec rake test TEST=test/integration/panel_test.rb` e `bundle exec rake test TEST=test/integration/access_test.rb`; manual no dummy com 300 tenants (seed), digitando rápido "b", "bl", "blu".

## PR 3 — Dashboard paginado no servidor e release 0.8.0 (branch: `feat/tenant-search-3`, base: `feat/tenant-search-2`)
**Entrega:** a tabela de tenants do dashboard busca e pagina no servidor; versão, CHANGELOG e docs.
**Arquivos:** Modify `app/controllers/lucid/backoffice/dashboard_controller.rb`, `app/views/lucid/backoffice/dashboard/show.html.erb`, `app/views/lucid/backoffice/ui/_pager.html.erb` (preservar `q`), `lib/lucid/backoffice/version.rb` (`0.8.0`), `CHANGELOG.md`, `docs/tenancy.md` — Test `test/integration/panel_test.rb`, `test/lucid/backoffice/release_test.rb`.
**Passos:**
1. Testes que falham: "dashboard busca e pagina no servidor", "adapter sem search mantém" e o release (`0.8.0`, CHANGELOG cita `search(query, limit:, offset:)`).
2. `DashboardController#show`, com adapter pesquisável:
   - `@query = params[:q].to_s.strip.first(100)`;
   - `@total = tenancy.count(@query)`, `@pages = (@total / page_size.to_f).ceil`;
   - `@page` limitado a `1..@pages`;
   - `@tenants = tenancy.search(@query, limit: page_size, offset: (@page - 1) * page_size)` filtrado por `allowed?(:view_tenant, { tenant: })`.
   - Sem adapter pesquisável: como na 0.7.0.
3. View: a busca vira `form method=get` com `input name=q` (sem `data-lb-filter-rows` quando pesquisável) e um botão "Buscar"; o pager aparece abaixo da tabela.
4. `_pager`: links preservam `q` quando presente.
5. Docs `tenancy.md`: o contrato opcional, os recentes na sessão e o comportamento sem `search`. CHANGELOG `## 0.8.0`.
6. Commit `chore: release 0.8.0`. Depois do merge da pilha: `git tag v0.8.0 && git push origin v0.8.0`.
**Pronto para prod:** os adapters sem `search` não mudam; com `search`, a primeira página é a mesma ordem da 0.7.0.
**Valida:** `bundle exec rake test TEST="test/integration/panel_test.rb"` e `bundle exec rake test TEST=test/lucid/backoffice/release_test.rb`; `git ls-remote --tags origin v0.8.0`.

## SEQUENCE
1. #<pr1> — Contrato `search`/`count` e recentes na sessão
2. #<pr2> — Seletor com recentes e busca remota
3. #<pr3> — Dashboard paginado no servidor e release 0.8.0
Merge in this order: #<pr1> #<pr2> #<pr3>

# definition of done

- [x] Todo cenário de "acceptance criteria" foi validado (automatizado ou verificado com comando exato)
- [x] Testes automáticos passando — `test.diff` e lint locais verdes e CI do PR verde (a suíte completa roda só no CI, nunca local)
- [x] Toda task do "how" executada
- [x] Documentação atualizada (`docs/tenancy.md`, CHANGELOG)
- [x] Staging: `staging: none` na gem; ping no luneta (spec `20261130213300`)
- [x] Banner `FINISHED` impresso como última saída (`br4zz4:finish`, Step 7), só com todos os itens acima marcados
- [x] Cada PR da sequência validado isoladamente (build e testes verdes sem os PRs seguintes)
- [x] Último PR liga a funcionalidade e remove código temporário
- [x] Cenário "seletor mostra recentes": teste de integração com 300 tenants (ordem e ausência dos demais no HTML)
- [x] Cenário "recentes limitados a 5": teste de integração navegando 7 tenants
- [x] Cenário "recente que sumiu ou ficou proibido": teste com tenant apagado e com `authorize` negando
- [x] Cenário "digitar busca no servidor": teste do endpoint (limite 20, ordem, case-insensitive, vazio) + tokens no JS (`data-lb-switcher-url`, `250`) + verificação manual
- [x] Cenário "resposta antiga não sobrescreve": token de sequência no JS + verificação manual com rede lenta (DevTools, Slow 3G)
- [x] Cenário "busca respeita permissão": testes 403 e filtro por tenant
- [x] Cenário "termo com curinga é literal": teste do adapter
- [x] Cenário "dashboard busca e pagina no servidor": teste de integração com `q` e `page`
- [x] Cenário "adapter sem search": teste com adapter de teste sem `search` (lista completa + 404 no endpoint)
- [x] Cenário "sem JavaScript": teste do link "Ver todos" e do form GET
- [x] Tag `v0.8.0` publicada

## verification evidence (real browser)

Verificado em 2026-12-01 com Chrome (headless, `puppeteer-core`) contra o app dummy da gem (WEBrick, 40 tenants, adaptador pesquisável com `search` lento para "b"): 26/26 checks — tema (sem cookie segue o sistema, clique troca sem recarregar, cookie `lb_theme=light` SameSite=Lax de 1 ano, o servidor renderiza a escolha salva), cards (1px sólida colorida em volta, fundo do tom, sem `::before`, 5 cores em rotação), linha (`data-lb-href`, cursor pointer, clique navega, texto selecionado não navega, Meta+clique e clique do meio abrem nova aba sem navegar a atual, link interno segue o próprio destino), seletor (busca focada, filtro por nome/identifier, vazio, Esc fecha e devolve o foco, Enter entra no primeiro, atual com `aria-current`, "Shared" sai do tenant) e busca remota sob 400 ms de latência (resposta de "b" em 2 s não sobrescreve a de "bl"; recentes; `?q=` no dashboard). A checagem do screenshot achou o título "DATA" da sidebar grande demais (`.lb h3` vencia `.lb-nav-data h3`), corrigido na 0.10.1. Cmd (macOS) e Ctrl (Linux) usam o mesmo ramo de código (`metaKey || ctrlKey`), coberto pelos testes de tokens; o Chrome foi exercitado no macOS.

## documentation

- `docs/tenancy.md` e `CHANGELOG.md` no PR 3.
