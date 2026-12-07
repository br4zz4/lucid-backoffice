---
title: Confirmação de danger em modal com o identificador em vermelho
status: proposed
created: 2026-12-07
updated: 2026-12-07
owner: "@oporpino"
certainty: high
---

# Confirmação de danger em modal com o identificador em vermelho

> **TLDR**: numa Action `danger :high`, o motivo e o "Digite X para confirmar" saem da página e passam para um modal (`<dialog>`), e o identificador a digitar aparece destacado na cor `danger` do tema, para o passo destrutivo ficar isolado e impossível de passar despercebido.

# what

    Como operador do backoffice, quero que a confirmação de uma Action perigosa aconteça num modal com o identificador destacado em vermelho, para ter certeza do que estou prestes a afetar antes de executar.

Termo de domínio: **Danger confirmation** (`docs/CONTEXT.md`).

## out of scope

- Bloquear colar no campo de confirmação. Colar continua permitido. A opção configurável de bloquear (default liberado) fica para uma versão futura, registrada como issue de follow-up.
- Actions sem `danger :high`: continuam com motivo inline e botão executando direto, sem modal.
- Validação no servidor: `Action::Runner` (`lib/lucid/backoffice/action/runner.rb`) continua conferindo `confirmation` e motivo, sem mudança.
- Fallback sem JavaScript: os botões já dependem de JS para habilitar e o modal também.
- Reabrir o modal ou preservar o motivo depois de uma falha no servidor.
- Duplicar a prévia dentro do modal.
- Mudanças no olho de revelar ou no modal de diagnostics.

## acceptance criteria

    Cenário: prévia de Action danger high abre a confirmação em modal
      Dado uma Action com danger :high e motivo obrigatório
      Quando o operador abre a prévia
      Então a página mostra a prévia e um botão danger "Executar" habilitado, do tipo button
      E não há campo de motivo nem de confirmação fora do modal
      E dentro do form existe um dialog de confirmação, fechado
      E o dialog tem o título com o label da Action, o campo de motivo e, abaixo dele, o campo de confirmação
      E o botão danger de envio do dialog nasce desabilitado e aponta para a rota de execução

    Cenário: identificador destacado na cor danger do tema
      Dado uma Action com danger :high sobre o registro 42 fora de um tenant
      Quando o operador abre a prévia
      Então o texto do dialog é "Digite 42 para confirmar", com o 42 dentro de strong.lb-confirm-word
      E .lb-confirm-word usa var(--lb-danger), fonte mono, negrito e text-transform none
      E dentro de um tenant o destacado é o identificador do tenant

    Cenário: identificador nunca vira HTML
      Dado um identificador esperado "<i>x</i>"
      Quando a tradução type_to_confirm_html é renderizada
      Então o identificador aparece escapado (&lt;i&gt;) dentro do strong

    Cenário: o envio só é habilitado com motivo válido e confirmação idêntica
      Dado o dialog aberto
      Quando o motivo tem menos que o mínimo ou a confirmação difere do esperado
      Então o botão de envio do dialog fica desabilitado
      E com os dois válidos ele é habilitado

    Cenário alternativo: motivo desligado
      Dado require_reason desligado para o tipo da Action e danger :high
      Quando o operador abre a prévia
      Então o dialog mostra só a confirmação, sem campo de motivo
      E o envio continua desabilitado até a confirmação bater

    Cenário alternativo: Action danger high com opções de submit
      Dado uma Action danger :high com duas opções de submit disponíveis
      Quando o operador abre a prévia
      Então a página tem um botão danger por opção, cada um com data-lb-submit-value igual à chave da opção
      E o botão de envio do dialog tem name="submit"
      E ao abrir o modal por uma opção, o botão de envio recebe o value e o label dessa opção

    Cenário alternativo: cancelar, Esc ou clique no fundo
      Dado o dialog aberto com motivo e confirmação preenchidos
      Quando o operador clica em Cancelar, aperta Esc ou clica no backdrop
      Então o dialog fecha sem enviar nada
      E os campos de motivo e confirmação são limpos e o envio volta a ficar desabilitado

    Cenário alternativo: falha no servidor
      Dado uma confirmação errada enviada por fora da UI
      Quando o servidor recusa a execução
      Então a página re-renderiza com o flash de erro e o dialog fechado
      E nada é executado

    Cenário alternativo: Action sem danger high
      Dado uma Action sem danger :high com motivo obrigatório
      Quando o operador abre a prévia
      Então não existe dialog de confirmação
      E o motivo e o botão "Executar" continuam inline como hoje

# why

O "digite o id para confirmar" de hoje fica no meio do formulário, junto com campos comuns, e o id a digitar aparece como texto corrido. Em ações destrutivas (`destroyable`, `impersonatable danger: :high`, Actions próprias com `danger :high`), o operador pode preencher no automático, sem perceber o que está afetando. Um modal isola o último passo, e o identificador em vermelho mostra o alvo. A segurança no servidor não muda. O ganho é reduzir o erro humano no passo de maior risco do painel.

# how

Sem feature flag: a mudança é de UI e pequena, a validação no servidor fica igual e só as Actions `danger :high` são afetadas.

Telas editadas: o form de Action em `GET <mount>/actions/:action_key/new` e a prévia `POST <mount>/actions/:action_key/preview`. O backoffice é uma gem e não tem staging próprio (sem `AGENTS.md` com `staging_url`): `staging: none`.

## PR 1 — confirmação de danger em modal (branch: `feat/danger-confirmation-modal`, base: `main`)

**Entrega:** o modal de confirmação com o identificador destacado, i18n, CSS, JS, docs e o bump de versão.
**Pronto para prod:** muda só a camada de view/asset das Actions `danger :high`. O servidor e as demais Actions ficam iguais.

### Task 1: testes vermelhos (tester)

**Arquivos:** Modify `test/integration/actions_test.rb`, `test/integration/editable_test.rb`, `test/lucid/backoffice/release_test.rb`.

1. Em `actions_test.rb`, um teste por cenário do Gherkin:
   - prévia danger high: `button[type=button][data-lb-confirm-open].lb-button-danger` sem `disabled`. Nenhum `input[name=reason]` ou `input[name=confirmation]` fora de `dialog`. Um `form[data-lb-action-form] dialog[data-lb-confirm-dialog]` sem o atributo `open`, com `h2` = label da Action, `input[name=reason]` antes de `input[name=confirmation][data-lb-confirmation]` na ordem do documento, e um `[data-lb-submit].lb-button-danger[disabled]` com `formaction` da rota `run_action`;
   - destaque: `dialog strong.lb-confirm-word` com o texto do id do registro;
   - escape: renderizar `t("lucid_backoffice.type_to_confirm_html", expected: "<i>x</i>")` pelo helper de view e afirmar `&lt;i&gt;x&lt;/i&gt;` dentro de `strong.lb-confirm-word`;
   - motivo desligado: dialog sem `input[name=reason]`, com a confirmação e o envio `disabled`;
   - opções de submit com danger high: um `[data-lb-confirm-open][data-lb-submit-value=<chave>]` por opção e o envio do dialog com `name=submit`;
   - falha no servidor: POST com confirmação errada → 422, flash de erro, `dialog[data-lb-confirm-dialog]` sem `open` e nenhum evento `ok`;
   - sem danger high: nenhum `dialog[data-lb-confirm-dialog]`, motivo inline e `execute_button` como hoje;
   - JS (leitura do fonte, como `test_js_asset_tolerates_an_action_form_without_the_reason_field`): `lucid_backoffice.js` contém `data-lb-confirm-dialog`, `data-lb-confirm-open`, `showModal`, `data-lb-submit-value` e um listener `"close"`;
   - CSS (leitura do fonte): a regra `.lb-confirm-word` contém `var(--lb-danger)` e `text-transform: none`.
2. Ajustar os testes que hoje esperam confirmação e motivo inline em danger high (`actions_test.rb:408-422`, `actions_test.rb:~751`, `editable_test.rb:~263`): os campos passam a ser procurados dentro de `dialog[data-lb-confirm-dialog]` e o botão desabilitado é o envio do dialog.
3. `release_test.rb`: `test_version_is_0_12_0` (substitui o de `0.11.0`) e uma seção `## 0.12.0` no CHANGELOG citando `modal` e `type_to_confirm_html`.

**Valida:** `bundle exec ruby -Itest test/integration/actions_test.rb`, que deve falhar nos testes novos.

### Task 2: i18n

**Arquivos:** Modify `config/locales/en.yml`, `config/locales/pt-BR.yml`.

- Remover `type_to_confirm` e adicionar `type_to_confirm_html`:
  - en: `'Type <strong class="lb-confirm-word">%{expected}</strong> to confirm'`
  - pt-BR: `'Digite <strong class="lb-confirm-word">%{expected}</strong> para confirmar'`
- `lucid_backoffice.cancel` já existe e é reaproveitado.

**Valida:** o teste de escape da Task 1 passa.

### Task 3: view

**Arquivos:** Modify `app/views/lucid/backoffice/actions/new.html.erb`.

- Com `expected` ausente, o ramo atual (motivo inline + submits) fica intacto.
- Com `expected` presente, dentro do `if @snapshot`, depois dos hidden `snapshot`/`nonce`:
  - na página, um `button_tag type: "button"` por opção (`@action.available_submits`) ou um único com `t("lucid_backoffice.execute")`, com classe `lb-button lb-button-danger`, `data: { lb_confirm_open: true, lb_submit_value: option[:key] }` (o `lb_submit_value` só existe com opções). Sem `disabled` e sem `data-lb-submit`;
  - `<dialog class="lb-reveal-dialog lb-confirm-dialog" data-lb-confirm-dialog>` dentro do form, contendo:
    - `.lb-dialog-body`: `<h2>` com `@action_class.label`; se `reason_needed`, `label` + `text_field_tag :reason` (mesmos `minlength`, `required` e `data-lb-reason` de hoje); `label` com `t("lucid_backoffice.type_to_confirm_html", expected: expected)` + `text_field_tag :confirmation, nil, autocomplete: "off", data: { lb_confirmation: true }`;
    - `.lb-dialog-foot`: `button_tag t("lucid_backoffice.cancel"), type: "button", class: "lb-button lb-button-ghost", data: { lb_confirm_cancel: true }` e o envio `button_tag` com `type: "submit"`, classe `lb-button lb-button-danger`, `formmethod: :post`, `formaction: lb_routes.run_action_path(...)`, `disabled: true` e `data: { lb_submit: true }`. Com opções, `name: "submit"` e `value` da primeira opção (o JS troca). Sem opções, sem `name` e com label `t("lucid_backoffice.execute")`.
- O `required` do motivo dentro do dialog fechado não bloqueia o form, porque o envio só existe dentro do dialog.

**Valida:** `bundle exec ruby -Itest test/integration/actions_test.rb` e `bundle exec ruby -Itest test/integration/editable_test.rb`, com os testes de DOM verdes.

### Task 4: JS

**Arquivos:** Modify `app/assets/lucid_backoffice.js`.

- Novo bloco `DOMContentLoaded` sobre `[data-lb-confirm-dialog]`:
  - cada `[data-lb-confirm-open]` do mesmo form, no `click`: copia `data-lb-submit-value` (se houver) para o `value` do `[data-lb-submit]` do dialog e o texto do botão para o label do envio, chama `dialog.showModal()` e foca o motivo (ou a confirmação, se não houver motivo);
  - `[data-lb-confirm-cancel]` no `click` → `dialog.close()`;
  - `click` com `event.target === dialog` (backdrop) → `dialog.close()`;
  - evento `"close"` (cobre Esc, Cancelar e backdrop): limpa `[data-lb-reason]` e `[data-lb-confirmation]` e dispara `input` neles para o sync existente desabilitar o envio.
- O bloco `[data-lb-action-form]` (linhas 14-31) continua fazendo o sync. Ele já procura motivo, confirmação e `[data-lb-submit]` dentro do form, o dialog incluído, e os botões da página não têm `data-lb-submit`, então ficam habilitados.

**Valida:** o teste de leitura do fonte JS da Task 1 passa.

### Task 5: CSS

**Arquivos:** Modify `app/assets/lucid_backoffice.css`.

- `.lb-confirm-dialog { position: fixed; inset: 0; margin: auto; height: fit-content; }`, para o `<dialog>` nativo centralizar (a base visual vem de `.lb-reveal-dialog`, linha 239, que já tem `::backdrop`).
- `.lb-confirm-word { color: var(--lb-danger); background: color-mix(in srgb, var(--lb-danger) 10%, transparent); font-family: var(--lb-font-mono); font-weight: 700; text-transform: none; letter-spacing: 0; padding: .05rem .35rem; border-radius: 6px; }`. O `text-transform: none` é obrigatório porque `.lb-dialog-body label` deixa o label em maiúsculas, e o id exibido tem que ser idêntico ao que se digita.

**Valida:** o teste de leitura do fonte CSS da Task 1 passa.

### Task 6: versão, docs e CHANGELOG

**Arquivos:** Modify `lib/lucid/backoffice/version.rb` (`"0.12.0"`), `CHANGELOG.md`, `docs/actions.md`.

- CHANGELOG `## 0.12.0` no topo:
  - `**Feature:**` a confirmação de `danger :high` (motivo e identificador digitado) acontece num modal, com o identificador destacado na cor `danger` do tema;
  - `**Note:**` a chave I18n `lucid_backoffice.type_to_confirm` virou `type_to_confirm_html` (o `%{expected}` vai dentro de `<strong class="lb-confirm-word">`). Apps que sobrescreviam a chave antiga precisam renomear.
- `docs/actions.md` linha 20 (**Danger**): `danger :high` abre um modal com o motivo e o pedido para digitar o identificador do tenant (ou o id do registro), destacado na cor `danger`. O envio só é habilitado quando os dois valem, e o servidor confere de novo.

**Valida:** `bundle exec ruby -Itest test/lucid/backoffice/release_test.rb`.

### Task 7: verificação

**Valida:** `bundle exec ruby -Itest test/integration/actions_test.rb`, `bundle exec ruby -Itest test/integration/editable_test.rb` e `bundle exec ruby -Itest test/lucid/backoffice/release_test.rb` verdes localmente, mais `bundle exec rubocop` se configurado. A suíte completa roda no CI do PR.

## SEQUENCE

1. #<pr> — confirmação de danger em modal

Merge in this order: #<pr>

# definition of done

- [ ] Todo cenário de "acceptance criteria" foi validado (automatizado ou verificado com comando exato)
- [ ] Testes automáticos passando — `test.diff` e lint locais verdes e CI do PR verde (a suíte completa roda só no CI, nunca local)
- [ ] Toda task do "how" executada
- [ ] Documentação atualizada (`docs/actions.md`, `CHANGELOG.md`, `docs/CONTEXT.md`)
- [ ] Staging: `staging: none` (gem sem staging próprio), passo pulado e reportado
- [ ] Banner `FINISHED` impresso como última saída (`br4zz4:finish`, Step 7), só com todos os itens acima marcados
- [ ] Cenário "prévia de Action danger high abre a confirmação em modal": teste de DOM do opener, do dialog fechado, da ordem motivo → confirmação e do envio desabilitado com `formaction` de execução
- [ ] Cenário "identificador destacado na cor danger do tema": teste de `strong.lb-confirm-word` com o id e teste do CSS (`var(--lb-danger)`, `text-transform: none`)
- [ ] Cenário "identificador nunca vira HTML": teste de escape de `type_to_confirm_html`
- [ ] Cenário "o envio só é habilitado com motivo válido e confirmação idêntica": envio `disabled` no HTML e o sync do `[data-lb-action-form]` cobrindo o dialog (teste de fonte JS)
- [ ] Cenário "motivo desligado": teste do dialog sem motivo e com a confirmação
- [ ] Cenário "Action danger high com opções de submit": teste de `data-lb-submit-value` por opção e `name=submit` no envio do dialog; teste de fonte JS com `data-lb-submit-value`
- [ ] Cenário "cancelar, Esc ou clique no fundo": teste de fonte JS com o listener `"close"` que limpa os campos e com `data-lb-confirm-cancel`
- [ ] Cenário "falha no servidor": teste de 422 com flash, dialog sem `open` e nada executado
- [ ] Cenário "Action sem danger high": teste sem dialog, com motivo inline e o `execute_button` atual
- [ ] Chave `type_to_confirm` removida de `en.yml` e `pt-BR.yml` e nenhuma referência restante (`grep -rn "type_to_confirm\b" app config` vazio)
- [ ] `VERSION == "0.12.0"` e `## 0.12.0` no CHANGELOG com a Feature e a Note da chave I18n
- [ ] Issue de follow-up aberta: "bloquear colar na danger confirmation (configurável, default liberado)"

## documentation

- `docs/CONTEXT.md`: termo **Danger confirmation** (já adicionado junto com esta spec)
- `docs/actions.md`: item **Danger**
- `CHANGELOG.md`: seção `## 0.12.0`
