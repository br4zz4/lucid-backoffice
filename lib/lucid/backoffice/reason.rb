module Lucid
  module Backoffice
    # What is recorded in place of a reason the app waived with +config.require_reason+.
    REASON_DISABLED = "reason disabled".freeze

    # The kinds of reason: a Reveal, an Action and an Impersonation.
    REASON_KINDS = %i[reveal action impersonation].freeze
  end
end
