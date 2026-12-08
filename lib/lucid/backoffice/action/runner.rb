module Lucid
  module Backoffice
    class Action
      # Runs an action: authorizes, checks availability, validates, compares the state with the preview,
      # then performs inside a tracked transaction with the reason.
      module Runner
        module_function

        # @param action_class [Class<Action>]
        # @param snapshot [String] the digest shown with the preview
        # @param confirmation [String] what the operator typed for a `danger :high` action
        def call(action_class, operator:, reason:, snapshot:, record: nil, tenant: nil, params: {}, confirmation: nil, unlocked: [], submit: nil)
          context = { tenant: tenant, record: record, action: action_class.key }
          return failed(:forbidden, "not allowed") unless Authorization.allowed?(operator, action_class.permission, context)

          config = Lucid::Backoffice.configuration
          reason_required = action_class.reason_required?
          reason = config.resolve_reason(action_class.reason_kind, reason, required: reason_required)
          action = action_class.new(record: record, tenant: tenant, params: params, reason: reason, submit: submit)
          action = action_class.new(record: record, tenant: tenant, reason: reason, submit: submit,
                                    params: action.with_locked_current(params, unlocked: unlocked, operator: operator))
          minimum = config.reveal_reason_min
          if reason_required && reason.length < minimum
            return failed(:invalid, "reason must have at least #{minimum} characters")
          end
          return failed(:unavailable, action.unavailable_reason) if action.unavailable_reason
          return failed(:invalid, "submit option not available") unless submit_allowed?(action_class, action, submit)

          begin
            action.prepare!
          rescue ArgumentError => e
            return failed(:invalid, e.message)
          end
          return failed(:invalid, "confirmation does not match") unless confirmed?(action_class, record, tenant, confirmation)
          return failed(:stale, "the state changed, review the preview") unless action.build_preview.snapshot == snapshot

          perform(action, action_class, reason)
        end

        def submit_allowed?(action_class, action, submit)
          return true if action_class.submits.empty?

          action.available_submits.any? { |option| option[:key].to_s == submit.to_s }
        end

        def perform(action, action_class, reason)
          name = "backoffice.action.#{action_class.key}"
          value = nil
          if action_class.transaction
            value = Activity.track(name, reason: reason, undo_on_failure: !action_class.perform_with) do |tracker|
              result = action.execute
              tracker.subject(action.record) if action.record.is_a?(ActiveRecord::Base)
              result
            end
          else
            value = action.execute
            Activity.record(name: name, outcome: failure_of(value) || "ok", reason: reason)
          end
          type = failure_of(value)
          type ? Action::Result.new(status: :failed, message: failure_message(action_class, value, type), value: value) : Action::Result.new(status: :ok, message: action.result_message(value), value: value, redirect: action.redirect_url(value), secret: action.secret_for(value))
        end

        def failure_message(action_class, value, type)
          messages = result_messages(value)
          return messages.first.to_s if messages.any?

          errors = begin
            value[:errors]
          rescue NameError, KeyError, NoMethodError, TypeError
            nil
          end
          return Array(errors).first.to_s if errors.present?

          I18n.t("lucid_backoffice.actions.#{action_class.key}.failures.#{type}", default: type.humanize)
        end

        def result_messages(value)
          return [] unless defined?(Lucid::Case::Result::Error) && value.is_a?(Lucid::Case::Result)

          Lucid::Case::Result::Error.messages(value)
        end

        def failure_of(value)
          value.respond_to?(:failure?) && value.failure? ? value.type.to_s : nil
        end

        def confirmed?(action_class, record, tenant, confirmation)
          return true unless action_class.danger == :high

          expected = action_class.expected_confirmation(record, tenant)
          expected.to_s != "" && confirmation.to_s == expected.to_s
        end

        def failed(status, message)
          Action::Result.new(status: status, message: message, value: nil)
        end
      end
    end
  end
end
