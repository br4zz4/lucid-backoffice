---
title: lucid-backoffice — categorias legíveis sem revelação e máscara de tamanho só em text
status: done
created: 2026-12-07
updated: 2026-12-07
owner: "@oporpino"
certainty: high
---

# lucid-backoffice — categorias legíveis e máscara consistente

> **TLDR**: a permissão nova `:read` deixa o app liberar uma categoria sensível para um operador ler sem revelação (a **readable category**), e a máscara de texto passa a mostrar `[texto, N caracteres]` só em colunas `text`; `string` mostra sempre `•••••`.

Repo: `br4zz4/lucid-backoffice`. Consumidor que motiva: `brazza.tech/lunetamagica` (spec `docs/specs/20261207213100_sysadmin_staff_category.md`: o e-mail dos sysadmins aparece mascarado para a própria equipe).

# what

Como app que usa o painel, quero liberar a leitura de uma categoria de dado para certos operadores sem que eles precisem revelar, para mostrar dados que não são sensíveis para quem opera (ex.: a identidade da própria equipe) sem torná-los `public` para todos.

Como operador, quero que todo valor mascarado de uma coluna curta tenha a mesma aparência, para não deduzir nada pelo tamanho e não ver a mesma coluna com máscaras diferentes.

## out of scope

- Campos de formulário de Action: um **locked field** continua travado sobre qualquer coluna que não seja `public`, inclusive de categoria legível; o desbloqueio continua pedindo a permissão `:reveal` da categoria (`Action#unlock_category`, `docs/actions.md`).
- O olho e a revelação: `Reveal.grant_all`, `Reveal.categories_for`, a contagem regressiva e o blur de expiração não mudam; categoria legível não vira `Reveal`, não pede motivo e não gera evento de atividade.
- `unclassified` e `secret` nunca são legíveis, mesmo que o app responda `true` (coluna não classificada nasce mascarada por definição; `secret` é oculta).
- A máscara de impersonação (`ImpersonationMask`) já usa `•••••` para `string` e `text`; só passa a respeitar categorias legíveis.
- Máscara de datas (`••/••/••••`), números (`•••`) e `nil` (`—`) não mudam.

## acceptance criteria

    Cenário: operador lê categoria legível sem revelar
      Dado que config.authorize responde true a :read com { tenant: nil, category: "staff" } para o operador
      E a coluna sysadmins.email é da categoria "staff"
      Quando o operador abre /backoffice/data/sysadmins sem revelação ativa
      Então o e-mail aparece em claro na lista e no registro
      E a célula não é marcada como revelada (sem data-lb-revealed)
      E o olho continua sem revelação ativa

    Cenário: categoria legível é buscável, filtrável e ordenável
      Dado o mesmo operador
      Quando ele busca por parte de um e-mail com search :email declarado, filtra e ordena por email
      Então a busca encontra o registro, o filtro e a ordenação são aplicados e nenhum critério é ignorado

    Cenário alternativo: operador sem :read vê mascarado
      Dado que config.authorize responde false a :read para "staff"
      Quando o operador abre /backoffice/data/sysadmins
      Então o e-mail aparece como "•••••", a coluna fica fora do filtro e a busca por ela não encontra nada

    Cenário alternativo: leitura é por contexto
      Dado que config.authorize libera :read de "staff" só com tenant nil
      Quando o operador abre uma tabela com coluna "staff" dentro de uma escola
      Então a coluna aparece mascarada

    Cenário alternativo: unclassified e secret nunca são legíveis
      Dado que config.authorize responde true a :read para qualquer categoria
      Quando o operador abre uma tabela com coluna não classificada
      Então ela aparece como "•••••", e colunas secret continuam ocultas

    Cenário: categoria legível vale fora da lista
      Dado o operador com :read de "staff"
      Quando ele vê o preview de uma Action que muda uma coluna "staff", um card com category: "staff", um App link que depende de coluna "staff" ou impersona com registros que têm coluna "staff"
      Então o valor aparece em claro no preview e no card, o App link é oferecido e a impersonação não mascara a coluna
      E o campo do formulário da Action sobre essa coluna continua travado

    Cenário: string longa mascarada como as curtas
      Dado uma coluna string de categoria "contact" com valor de 43 caracteres
      Quando o operador sem revelação abre a lista
      Então aparece "•••••", nunca "[texto, 43 caracteres]"

    Cenário: text longo mantém o tamanho
      Dado uma coluna text de categoria "free_text" com valor de 120 caracteres
      Quando o operador sem revelação abre a lista
      Então aparece "[texto, 120 caracteres]"; com até 40 caracteres, "•••••"

    Cenário alternativo: valor sem tipo de coluna
      Dado um preview de Action ou um card mascarado com texto longo
      Quando é exibido sem revelação
      Então aparece "•••••" (esses pontos não conhecem o tipo da coluna e tratam o valor como string)

# why

Hoje só `public` e categorias reveladas aparecem em claro (`lib/lucid/backoffice/mask.rb:20`, `records/query.rb:21`). Para mostrar um dado que não é sensível para quem opera, o app tem de classificá-lo `public` (some a máscara para qualquer operador, sem a decisão passar pela permissão) ou obrigar cada operador a revelar com motivo para ver algo trivial, o que treina o operador a revelar por hábito e polui a trilha. O Luneta precisa mostrar a identidade dos próprios sysadmins para toda a equipe sem abrir os dados das escolas.

A máscara `[texto, N caracteres]` vale para qualquer valor com mais de 40 caracteres: numa coluna curta (e-mail, nome) ela revela o tamanho e mostra a mesma coluna com duas aparências na mesma lista (`•••••` e `[texto, 43 caracteres]`). Em colunas `text` (observações, notas) o tamanho ainda ajuda na triagem.

# how

Sem feature flag: release versionada da gem; o comportamento só muda para quem subir a versão, `:read` é negada por padrão (o `authorize` default nega tudo), e a mudança da máscara só troca o texto exibido. Telas afetadas: listas e registros de qualquer tabela (`/backoffice/data/:table`, `/backoffice/data/:table/:id`) e o preview de Actions. A gem não tem staging; a validação de tela fica no consumidor.

Contrato:

- `Authorization::PERMISSIONS` ganha `:read`, perguntada com contexto `{ tenant:, category: }` (mesmo formato de `:reveal`).
- Novo `Lucid::Backoffice::Visibility` (`lib/lucid/backoffice/visibility.rb`):
  - `readable(operator:, tenant: nil)` → `Array<String>`: categorias de `config.categories` menos `public` e `unclassified` para as quais `Authorization.allowed?(operator, :read, { tenant:, category: })`; `[]` sem operador. Memoizado por request em `Current.readable_categories` (atributo novo de `Current`), igual a `revealed_categories`.
  - `visible(operator:, tenant: nil)` → `readable | Reveal.categories_for(...)`.
- Todo ponto que decide **mascarar ou usar** uma coluna passa a usar as categorias visíveis; todo ponto que marca **revelado** (`Cell#revealed`, `Preview::Change#revealed`, que alimentam `data-lb-revealed` e o blur) continua usando só `Reveal.categories_for`.
- `Mask.call`: `[texto, N caracteres]` só quando `column_type` é `:text` e o texto passa de `LONG_TEXT`; qualquer outro tipo textual dá `TEXT`.

### PR 1 — categorias legíveis (branch: `feat/readable-categories`, base: `main`)

**Entrega:** permissão `:read`, `Visibility` e todos os pontos de leitura usando categorias visíveis.
**Arquivos:** Create `lib/lucid/backoffice/visibility.rb`; Modify `lib/lucid/backoffice.rb` (require), `lib/lucid/backoffice/authorization.rb` (`:read` em `PERMISSIONS`), `lib/lucid/backoffice/current.rb` (`readable_categories`), `lib/lucid/backoffice/records.rb` (`list`/`find`/`cells` recebem `revealed:` e `readable:`; `open = (revealed | readable).include?(category)`, `revealed:` da célula só pela revelação; a busca, o filtro e a ordenação usam `revealed | readable`), `app/controllers/lucid/backoffice/records_controller.rb` (`revealed` e novo `readable` via `Visibility`; `Query.usable?` recebe as visíveis), `app/controllers/lucid/backoffice/application_controller.rb` (`lb_revealed_categories` → `lb_visible_categories` para cards e App links), `app/controllers/lucid/backoffice/actions_controller.rb` (`preview.masked(revealed:, readable:)`), `lib/lucid/backoffice/action/preview.rb` (`masked(revealed: [], readable: [])`), `lib/lucid/backoffice/impersonation_mask.rb` (`Visibility.visible` com `Current.actor`/`Current.tenant_identifier`). `Resource#label_for(row, revealed:)` não é chamado pelas telas hoje (só por testes) e fica como está: quem o chamar passa as categorias visíveis. — Test `test/lucid/backoffice/visibility_test.rb`, `test/lucid/backoffice/records_test.rb`, `test/lucid/backoffice/query_test.rb`, `test/lucid/backoffice/impersonation/mask_test.rb`, `test/integration/data_test.rb` (tester)
**Passos:** testes dos cenários "lê categoria legível", "buscável, filtrável e ordenável", "sem :read", "por contexto", "unclassified e secret", "fora da lista" → implementação → testes passam → commit `feat: readable categories via the read permission`
**Pronto para prod:** sem `:read` concedida nada muda; `Reveal`, olho e campos travados intactos.
**Valida:** `bundle exec rake test TEST="test/lucid/backoffice/{visibility,records,query}_test.rb"` e `bundle exec rubocop`

### PR 2 — máscara de tamanho só em text (branch: `feat/text-only-length-mask`, base: `feat/readable-categories`)

**Entrega:** `Mask.call` com a regra por tipo, docs, CHANGELOG e versão.
**Arquivos:** Modify `lib/lucid/backoffice/mask.rb`, `lib/lucid/backoffice/test_helpers.rb` (`assert_masked` continua aceitando os dois formatos), `docs/masking-and-reveals.md` (máscaras por tipo; seção "Readable categories": `:read`, contexto, não entra no olho, não abre campos travados, `unclassified` fora), `docs/configuration.md` (permissão `:read` na lista de permissões), `lib/generators/lucid/backoffice/install/templates/lucid_backoffice.rb.tt` (comentário das permissões inclui `:read`), `CHANGELOG.md` (entrada da versão: Feature `:read`/readable categories; Note: strings longas mascaradas agora mostram `•••••`), `lib/lucid/backoffice/version.rb` (próxima minor depois de `git tag --sort=-v:refname | head -1`) — Test `test/lucid/backoffice/mask_test.rb`, `test/lucid/backoffice/records_test.rb`, `test/integration/data_test.rb` (tester; os testes atuais que esperam `[texto, 41 caracteres]` em string passam a usar coluna text ou esperar `•••••`)
**Passos:** testes dos cenários "string longa", "text longo", "sem tipo de coluna" → implementação → docs → commit `feat: length mask only on text columns` → após merge da pilha com CI verde, tag `v<versão>` na `main` e push da tag (release de biblioteca autorizada pelo usuário; não é deploy de produção)
**Pronto para prod:** só muda o texto exibido de valores mascarados.
**Valida:** `bundle exec rake test TEST=test/lucid/backoffice/mask_test.rb` e `bundle exec rubocop`

### SEQUENCE

1. #<pr1> — categorias legíveis
2. #<pr2> — máscara de tamanho só em text
Merge in this order: #<pr1> #<pr2>

# definition of done

- [x] Todo cenário de "acceptance criteria" foi validado (automatizado ou verificado com comando exato)
- [x] Testes automáticos passando — `test.diff` e lint locais verdes e CI do PR verde (a suíte completa roda só no CI, nunca local)
- [x] Toda task do "how" executada
- [x] Documentação atualizada (`docs/masking-and-reveals.md`, `docs/configuration.md`, template do install, `CHANGELOG.md`, `docs/CONTEXT.md` já atualizado)
- [x] Staging: `staging: none` (gem sem staging; a tela é validada no consumidor) (sem staging declarado)
- [x] Banner `FINISHED` impresso como última saída (`br4zz4:finish`, Step 7), só com todos os itens acima marcados
- [x] Cada PR da sequência validado isoladamente (build e testes verdes sem os PRs seguintes)
- [x] Último PR liga a funcionalidade e remove código temporário (não há código temporário: a release publica as duas mudanças)
- [x] Cenário "lê categoria legível sem revelar": teste de integração com `:read` concedida, valor em claro na lista e no registro, sem `data-lb-revealed`, olho sem revelação
- [x] Cenário "buscável, filtrável e ordenável": teste com busca, filtro e ordenação por coluna legível sem critério ignorado
- [x] Cenário "sem :read": teste com valor `•••••`, coluna fora do filtro e busca sem resultado
- [x] Cenário "por contexto": teste com `:read` só em `tenant: nil` e coluna mascarada dentro de uma escola
- [x] Cenário "unclassified e secret": teste de `Visibility.readable` nunca devolvendo `unclassified`/`public` e coluna secret oculta
- [x] Cenário "fora da lista": testes de preview, card, App link e `ImpersonationMask` com categoria legível; campo de Action continua travado
- [x] Cenário "string longa": teste de `Mask.call` com `:string` de 43 caracteres devolvendo `•••••`
- [x] Cenário "text longo": teste de `Mask.call` com `:text` de 120 caracteres devolvendo `[texto, 120 caracteres]` e de 40 devolvendo `•••••`
- [x] Cenário "sem tipo de coluna": teste de preview e card com texto longo devolvendo `•••••`
- [x] `:read` em `Authorization::PERMISSIONS`
- [x] Tag `v<versão>` publicada no remoto (v0.12.0, evidência: git ls-remote --tags origin v0.12.0)

## documentation

- `docs/CONTEXT.md`: **Readable category** novo; **Masked column** e **Visible column** atualizados (feito na entrevista).
- `docs/masking-and-reveals.md`, `docs/configuration.md`, `CHANGELOG.md`, template `lucid_backoffice.rb.tt`.
