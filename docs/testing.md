# Testing

`require "lucid/backoffice/test_helpers"` and `include Lucid::Backoffice::TestHelpers`: `with_operator(operator, permissions: [...])`, `grant_reveal(operator:, category:, tenant:)`, `assert_masked(value)`.

`assert_backoffice_config_valid` checks that Resources, cards, menu items and pages point to names that exist (tables, columns, partials) and that filters and foreign keys have an index; put it in one test of your suite. The same list prints with `bin/rails lucid:backoffice:check` (exit code 1 when there is a problem), for CI.
