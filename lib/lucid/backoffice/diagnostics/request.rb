module Lucid
  module Backoffice
    module Diagnostics
      # Turns SQL into its shape: literals, binds and lists collapse, so equal queries compare equal and carry no data.
      module Fingerprint
        STRING = /'(?:[^']|'')*'/
        BIND = /\$\d+/
        NUMBER = /(?<![\w.])-?\d+(?:\.\d+)?(?![\w.])/
        LIST = /\((?:\s*\?\s*,)+\s*\?\s*\)/

        module_function

        def call(sql)
          sql.to_s.gsub(STRING, "?").gsub(BIND, "?").gsub(NUMBER, "?").gsub(LIST, "(?)").squish
        end
      end

      # Collects the queries and failures of one request and turns them into problems. Subscribe it to
      # +sql.active_record+; +redact+ drops SQL text and exception messages.
      class Request
        Issue = Data.define(:kind, :origin, :fingerprint, :duration_ms, :count, :sql, :error_class, :location, :backtrace, :message)
        Entry = Data.define(:fingerprint, :origin, :duration_ms, :sql)

        IGNORED_NAMES = %w[SCHEMA CACHE].freeze
        TRANSACTION = /\A\s*(BEGIN|COMMIT|ROLLBACK|SAVEPOINT|RELEASE)/i
        PAGE = "page".freeze
        BACKTRACE_FRAMES = 5

        attr_reader :entries

        def initialize(redact: true)
          @redact = redact
          @entries = []
          @others = []
          @origins = [PAGE]
        end

        def call(first, *rest)
          if rest.empty? && first.respond_to?(:payload)
            observe(first.payload, first.duration)
          else
            _start, _finish = rest[0], rest[1]
            observe(rest[3], (rest[1] - rest[0]) * 1000.0)
          end
        end

        def with_origin(label)
          @origins.push(label)
          yield
        ensure
          @origins.pop
        end

        def origin = @origins.last

        def record_error(origin, error, location: nil)
          @others << Issue.new(kind: :render_error, origin: origin, fingerprint: nil, duration_ms: nil, count: 1, sql: nil,
                               error_class: error.class.name, location: location,
                               backtrace: Rails.backtrace_cleaner.clean(Array(error.backtrace)).first(BACKTRACE_FRAMES),
                               message: @redact ? nil : error.message)
        end

        def record_problem(kind, origin, detail: nil)
          @others << Issue.new(kind: kind, origin: origin, fingerprint: nil, duration_ms: nil, count: 1, sql: nil, error_class: nil,
                               location: nil, backtrace: [], message: detail)
        end

        # @return [Array<Issue>] failures first, then slow, repeated and too many queries
        def problems
          errors, rest = @others.partition { |issue| issue.kind == :render_error }
          errors + rest + slow + repeated + too_many
        end

        # @return [Array(String, Integer), nil] the most repeated fingerprint and its count
        def top_repeat
          entries.group_by(&:fingerprint).map { |fingerprint, found| [fingerprint, found.size] }.max_by(&:last)
        end

        private

        def observe(payload, duration)
          sql = payload[:sql].to_s
          return if payload[:cached] || IGNORED_NAMES.include?(payload[:name].to_s) || sql.match?(TRANSACTION)

          @entries << Entry.new(fingerprint: Fingerprint.call(sql), origin: origin, duration_ms: duration, sql: @redact ? nil : sql)
        end

        def configuration = Lucid::Backoffice.configuration

        def slow
          entries.select { |entry| entry.duration_ms >= configuration.slow_query_ms }.map do |entry|
            issue(:slow, entry.origin, entry.fingerprint, duration: entry.duration_ms, count: 1, sql: entry.sql)
          end
        end

        def repeated
          entries.group_by { |entry| [entry.fingerprint, entry.origin] }.select { |_key, found| found.size >= configuration.n_plus_one_threshold }
                 .map { |(fingerprint, origin), found| issue(:repeated, origin, fingerprint, count: found.size, sql: found.first.sql) }
        end

        def too_many
          return [] if entries.size < configuration.query_count_threshold

          fingerprint, = top_repeat
          [issue(:too_many, PAGE, fingerprint, count: entries.size)]
        end

        def issue(kind, origin, fingerprint, count:, duration: nil, sql: nil)
          Issue.new(kind: kind, origin: origin, fingerprint: fingerprint, duration_ms: duration, count: count, sql: sql, error_class: nil,
                    location: nil, backtrace: [], message: nil)
        end
      end
    end
  end
end
