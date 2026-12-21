# frozen_string_literal: true

module PermissionForge
  module Services
    class RuleMatchCount
      # The statement timeout of a count's statements, never longer than
      # the one the database already holds: PostgreSQL's statement_timeout
      # set with SET LOCAL in a savepoint that is always rolled back (the
      # previous value comes back, an open transaction is never aborted);
      # MySQL's MAX_EXECUTION_TIME hint on each statement (it overrides the
      # session's max_execution_time for that statement, so it is never
      # given a longer one). MariaDB answers to the MySQL adapters but
      # ignores the hint: there, as on other databases, no timeout of the
      # count's own, and the database's own limits stay as they are.
      #
      # @api private
      class StatementTimeout
        # What PostgreSQL holds for statement_timeout, in milliseconds (0: none).
        POSTGRESQL_SETTING = "SELECT setting FROM pg_settings WHERE name = 'statement_timeout'"
        # What MySQL holds for max_execution_time in this session, in milliseconds (0: none).
        MYSQL_SETTING = 'SELECT @@SESSION.max_execution_time'

        # @param model [Class] the counted model (its connection)
        # @param seconds [Numeric, nil] the count's timeout; nil: none of its own
        def initialize(model, seconds)
          @model = model
          @seconds = seconds
        end

        # Runs the block (the counts) under PostgreSQL's timeout; elsewhere
        # as it is.
        #
        # @return the value of the block
        def around
          return yield unless @seconds && adapter == :postgresql

          value = nil
          @model.transaction(requires_new: true) do
            @model.connection_pool.with_connection do |connection|
              connection.execute("SET LOCAL statement_timeout = #{lowered(held(connection, POSTGRESQL_SETTING))}")
            end
            value = yield
            raise ActiveRecord::Rollback
          end
          value
        end

        # The statement with MySQL's hint; elsewhere as it is.
        #
        # @param relation [ActiveRecord::Relation]
        # @return [ActiveRecord::Relation]
        def hinted(relation)
          return relation unless @seconds && adapter == :mysql

          @hint ||= @model.connection_pool.with_connection { |connection| lowered(held(connection, MYSQL_SETTING)) }
          relation.optimizer_hints("MAX_EXECUTION_TIME(#{@hint})")
        end

        # :postgresql, :mysql or nil. MariaDB answers to the MySQL adapters
        # but ignores the MAX_EXECUTION_TIME hint: no timeout there.
        #
        # @return [Symbol, nil]
        def adapter
          return @adapter if defined?(@adapter)

          @adapter = @model.connection_pool.with_connection do |connection|
            kind = TIMEOUT_ADAPTERS[connection.adapter_name]
            kind unless kind == :mysql && connection.respond_to?(:mariadb?) && connection.mariadb?
          end
        end

        private

        # The setting as the database holds it now, past the query cache (a
        # SET in between is not seen by a cached answer).
        def held(connection, sql)
          connection.uncached { connection.select_value(sql) }.to_i
        end

        # The count's timeout in milliseconds, or the database's own when
        # that is shorter (0 is none).
        def lowered(held_ms)
          own = [(@seconds * 1000).ceil, 1].max
          held_ms.positive? ? [held_ms, own].min : own
        end
      end
    end
  end
end
