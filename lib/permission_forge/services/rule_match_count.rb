# frozen_string_literal: true

module PermissionForge
  module Services
    # How many records a record rule lets through, counted under the viewer's
    # own access: "N of M records you can read". M is the rows of `scope`
    # the viewer's own rules let through (ResourceChain.rules, compiled by
    # PermissionRuleApplier); N is those the rule also lets through, compiled
    # by the applier too. Both are built here, never through
    # `permission_scoped` or a default scope of the gem (the admin runs with
    # the permission scope suspended), inside the gem's own suspension.
    #
    # The count is stricter than the read paths: whatever nil_user_strategy
    # and no_read_access_strategy say, it gives a number only when a count
    # tells the viewer nothing their own reads would not. Otherwise the
    # Result is :unavailable with a reason:
    #
    # - `no_viewer` — nobody, or an object without permissions_hash;
    # - `no_model` — the rule's Resource names no model with a table;
    # - `no_key` — the model has no single-column primary key;
    # - `tenant_missing` — tenancy is on (tenant_model) and no `scope:` was
    #   given or no tenant is current: a model's own rows are not scoped by
    #   tenant unless the host scopes them;
    # - `scope_not_plain` — the `scope:` has a limit, an offset, a group, a
    #   having or a distinct: its rows are not one set both counts can share;
    # - `not_readable` — the viewer's entries along the model's Resource
    #   chain (and that of each loaded single-table subclass) do not grant
    #   Read (ResourceChain.readable?);
    # - `custom_operator` — the operator is none of the built-in ones
    #   (Operators::Constants::OPERATORS): what a host strategy compares
    #   cannot be told;
    # - `secret_column` — the rule compares a secret column (SecretColumns);
    # - `path_not_readable` — a join rule whose path the viewer cannot read
    #   whole: a model on it (a :through model included) the viewer cannot
    #   read, or reads only through rules of their own; a key or type column
    #   the join compares that the viewer does not read as stored; an
    #   association with a scope of its own; a default scope of a joined
    #   model that does more than match such columns to values; or a link
    #   that cannot be judged (a composite key, a polymorphic one);
    # - `field_not_readable` — the compared column is one the gem's own read
    #   would not hand the viewer as stored (hidden, masked, unconfigured and
    #   blocked: AttributeAccessGuard), on its model or a loaded single-table
    #   subclass of it, or a name the rule's query gives a table that cannot
    #   be told (RuleColumn::UNKNOWN).
    #
    # A rule that compares the current user differs per person: it is counted
    # only for the person named with `as:`, else :per_person. A rule whose
    # path cannot be followed gives no number (`field_not_readable`: there
    # is no column to compare). Any other rule the applier cannot read (an
    # unknown join type, a value the column cannot hold) matches nothing and
    # counts 0, without an error.
    #
    # Each count stops at `limit + 1` counted rows (:over_limit when one of
    # them does): the limit bounds what is counted, not what the database
    # reads to find it. On PostgreSQL and MySQL each also stops at a
    # statement timeout (:timeout): PostgreSQL inside a savepoint that is
    # rolled back (the previous statement_timeout comes back, the
    # connection stays usable), MySQL with a MAX_EXECUTION_TIME hint on the
    # statement. MariaDB (which ignores that hint) and other databases have
    # the limit only. Two count queries at most, on the model's own
    # connection.
    #
    # @example
    #   result = PermissionForge::Services::RuleMatchCount.call(rule: rule, viewer: current_user,
    #                                                          scope: Customer.where(account_id: account.id))
    #   result.status    # => :counted
    #   result.matching  # => 12
    #   result.total     # => 340
    #
    # @api public
    class RuleMatchCount
      # The default row limit of each count.
      DEFAULT_LIMIT = 10_000
      # The default statement timeout of each count, in seconds.
      DEFAULT_TIMEOUT = 2.0
      # Every status a Result has.
      STATUSES = %i[counted over_limit per_person timeout unavailable].freeze
      # Every reason an :unavailable Result of this service has.
      REASONS = %i[no_viewer no_model no_key tenant_missing scope_not_plain not_readable custom_operator secret_column
                   path_not_readable field_not_readable].freeze
      # The adapters a statement timeout is set on.
      TIMEOUT_ADAPTERS = { 'PostgreSQL' => :postgresql, 'PostGIS' => :postgresql, 'Mysql2' => :mysql,
                           'Trilogy' => :mysql }.freeze
      # The errors a statement stopped by its timeout raises.
      TIMEOUT_ERRORS = [ActiveRecord::QueryCanceled, ActiveRecord::StatementTimeout].freeze

      # The answer. `matching` and `total` are Integers for :counted and
      # :over_limit (a number above `limit` means "more than `limit`"), nil
      # otherwise; `reason` is a Symbol for :unavailable, nil otherwise.
      #
      # @api public
      Result = Data.define(:status, :matching, :total, :reason, :limit) do
        # @return [Boolean] whether the Result carries numbers
        def counted? = %i[counted over_limit].include?(status)

        # @return [Boolean] whether the rule lets none of the counted records through
        def none? = counted? && matching.zero?

        # @return [Boolean] whether the rule lets every record the viewer can read through (both numbers exact)
        def all? = status == :counted && total.positive? && matching == total

        # @param number [Integer] matching or total
        # @return [Boolean] whether the number stands for "more than limit"
        def over_limit?(number) = counted? && number > limit
      end

      # @param rule [PermissionSetRule] stored or built in memory, with its resource
      # @param viewer [#permissions_hash, nil] whose access the count is made under
      # @param as [#id, nil] the person a rule that compares the current user is counted for
      # @param scope [ActiveRecord::Relation, nil] the rows to count in (default: the model's all,
      #   default scopes kept); required while tenancy is on
      # @param limit [Integer] rows each count stops at (plus one)
      # @param timeout [Numeric, nil] seconds per count statement where the database has a timeout; nil: none
      # @return [Result]
      # @raise [ArgumentError] for a limit, timeout or scope that is not one
      def self.call(rule:, viewer:, as: nil, scope: nil, limit: DEFAULT_LIMIT, timeout: DEFAULT_TIMEOUT) # rubocop:disable Metrics/ParameterLists -- the public keywords
        new(rule:, viewer:, as:, scope:, limit:, timeout:).call
      end

      # A Result for a status without numbers.
      #
      # @param status [Symbol] :per_person, :timeout or :unavailable
      # @param reason [Symbol, nil]
      # @param limit [Integer]
      # @return [Result]
      def self.result(status, reason: nil, limit: DEFAULT_LIMIT)
        Result.new(status: status, matching: nil, total: nil, reason: reason, limit: limit)
      end

      # @see .call
      def initialize(rule:, viewer:, as: nil, scope: nil, limit: DEFAULT_LIMIT, timeout: DEFAULT_TIMEOUT) # rubocop:disable Metrics/ParameterLists -- the public keywords of .call
        self.class.check_bounds!(limit, timeout)
        raise ArgumentError, "scope must be an ActiveRecord::Relation (got #{scope.class})" unless scope.nil? || scope.is_a?(ActiveRecord::Relation)

        @rule = rule
        @viewer = viewer
        @as = as
        @scope = scope
        @limit = limit
        @timeout = timeout
      end

      # @param limit [Object] the limit given
      # @param timeout [Object] the timeout given
      # @raise [ArgumentError] unless a positive Integer and a positive number or nil
      # @return [void]
      def self.check_bounds!(limit, timeout)
        raise ArgumentError, "limit must be a positive Integer (got #{limit.inspect})" unless limit.is_a?(Integer) && limit.positive?
        return if timeout.nil? || (timeout.is_a?(Numeric) && timeout.positive?)

        raise ArgumentError, "timeout must be a positive number or nil (got #{timeout.inspect})"
      end

      # @return [Result]
      def call
        PermissionForge::Concerns::AutoPermissionScoping.internally_suspended do
          reason = refusal
          next self.class.result(:unavailable, reason: reason, limit: @limit) if reason
          next self.class.result(:per_person, limit: @limit) if per_person?

          count
        end
      end

      private

      def model
        return @model if defined?(@model)

        @model = PermissionForge::Operators::RuleColumn.rule_model(@rule)
      end

      # The first reason the viewer gets no number, or nil.
      def refusal
        subject_refusal || access_refusal || rule_refusal
      end

      # Whom and what is counted: a viewer, a model with one key, the rows to count in.
      def subject_refusal
        return :no_viewer unless @viewer.respond_to?(:permissions_hash)
        return :no_model unless model
        return :no_key unless model.primary_key.is_a?(String)

        scope_refusal
      end

      # The rows to count in: of the model, one set, and the tenant's.
      def scope_refusal
        raise ArgumentError, "scope must be a relation of #{model.name} (got #{@scope.model.name})" if @scope && @scope.model != model
        return :scope_not_plain if shaped_scope?

        :tenant_missing if tenant_missing?
      end

      def shaped_scope?
        @scope && (@scope.limit_value || @scope.offset_value || @scope.group_values.any? || !@scope.having_clause.empty? ||
                   @scope.distinct_value)
      end

      def tenant_missing?
        return false unless PermissionForge.configuration.tenant_enabled?

        @scope.nil? || PermissionForge.ambient_tenant_id.nil?
      end

      def access_refusal
        :not_readable unless family(model).all? { |klass| readable?(klass) }
      end

      def rule_refusal
        return :custom_operator unless PermissionForge::Operators::Constants::OPERATORS.include?(@rule.operator.to_s)
        return :secret_column if PermissionForge::SecretColumns.new.rule?(@rule)
        return :path_not_readable unless path_open?

        :field_not_readable unless field_clear?
      end

      # The class and its loaded single-table subclasses: a row of the
      # class's table may be read as any of them, with its own entries.
      def family(klass)
        [klass, *klass.descendants.select { |descendant| descendant.table_name == klass.table_name }]
      end

      def readable?(klass)
        PermissionForge::ResourceChain.readable?(@viewer, PermissionForge::ResourceChain.names(klass))
      end

      # Readable, and read without rules of the viewer's own: a join compares
      # rows of every model on the path, which the viewer then reads whole.
      def unrestricted?(klass)
        readable?(klass) && PermissionForge::ResourceChain.rules(@viewer, PermissionForge::ResourceChain.names(klass)).first.empty?
      end

      # Every link of a join rule's path, as ActiveRecord joins it (the
      # reflection chain: a :through and its source both), is one the viewer
      # reads whole. A path that cannot be followed is left to the field
      # check: it has no column to compare.
      def path_open?
        return true unless @rule.join_rule?

        segments = PermissionForge::Operators::RuleColumn.path_segments(@rule.field_accessor_path)
        return true if PermissionForge::Operators::RulePath.follow(model, segments).broken?

        owner = model
        segments.all? do |name|
          reflection = owner._reflect_on_association(name.to_s)
          owner = reflection.klass
          reflection_open?(reflection)
        end
      end

      # Each link of the chain joins its model to the next one's (the last
      # to the association's owner), as ActiveRecord builds the join. A
      # chain that cannot be walked is refused.
      def reflection_open?(reflection)
        chain = reflection.chain
        chain.each_with_index.all? do |link, index|
          link_open?(link, chain[index + 1]&.klass || reflection.active_record)
        end
      rescue StandardError
        false
      end

      # The joined model is read whole, the columns the join compares on
      # both sides are read as stored, and nothing else is compared.
      def link_open?(link, foreign)
        keys = link_keys(link)
        return false unless keys

        klass = link.klass
        family(klass).all? { |member| unrestricted?(member) } &&
          columns_clear?(klass, [keys.first, link.type].compact) &&
          columns_clear?(foreign, [keys.last]) && default_scope_clear?(klass)
      end

      # The single column on each side a link joins on ([its model's, the
      # other side's]), or nil for a link that cannot be judged: polymorphic,
      # scoped, or on a composite key.
      def link_keys(link)
        return if link.polymorphic? || own_scope?(link)

        keys = [link.join_primary_key, link.join_foreign_key]
        keys if keys.all?(String)
      end

      def own_scope?(link)
        !link.scope.nil? || (link.through_reflection? && link.has_scope?)
      end

      def columns_clear?(klass, columns)
        family(klass).all? { |member| columns.all? { |column| clear?(member, column) } }
      end

      # A joined model's default scope is part of the join: it may only
      # match its own columns to values (`where(column: value)`, or a list),
      # each column read as stored, and join nothing. Anything else (a
      # condition in SQL, `or`, `not`) cannot be judged.
      def default_scope_clear?(klass)
        scoped = klass.default_scoped
        return false unless scoped.joins_values.empty? && scoped.left_outer_joins_values.empty?

        clause = scoped.where_clause
        equalities = clause.to_h(klass.table_name)
        klass.unscoped.where(equalities).where_clause == clause && columns_clear?(klass, equalities.keys.map(&:to_s))
      end

      # The compared column is read in the clear by the viewer, on its model
      # and on every loaded single-table subclass. A name the applier
      # compares nothing for (malformed, foreign, unresolvable, missing)
      # matches nothing; one it cannot tell is refused.
      def field_clear?
        target = PermissionForge::Operators::RuleColumn.for_rule(@rule)
        return false if target.nil? || target.equal?(PermissionForge::Operators::RuleColumn::UNKNOWN)
        return true if target.model.nil? || target.column.nil?

        columns_clear?(target.model, [target.column.name])
      end

      # Whether the gem's own read hands the viewer the stored value, by the
      # attribute guard's own decision: :passed is; an unconfigured field
      # is when the unconfigured strategy gives back the very object it was
      # handed; :masked, :hidden and :bypassed never are, whatever value a
      # mask strategy gives back.
      def clear?(klass, attribute)
        probe = +'probe'
        decision = Decision.new
        included, value = PermissionForge::Services::AttributeAccessGuard.call(
          resource_name: PermissionForge::ResourceChain.names(klass), attribute: attribute, raw_value: probe,
          user: @viewer, observer: decision, model: klass
        )
        decision.clear?(included, value, probe)
      end

      def per_person?
        @as.nil? && PermissionForge::Operators::ValueTyping.current_user?(@rule.operator, @rule.field_value)
      end

      def count
        key = model.primary_key
        readable = viewer_rows(key)
        matching = readable.where(key => rule_rows.select(key))
        numbers = bounded { [bounded_count(matching, key), bounded_count(readable, key)] }
        status = numbers.any? { |number| number > @limit } ? :over_limit : :counted
        Result.new(status: status, matching: numbers.first, total: numbers.last, reason: nil, limit: @limit)
      rescue *TIMEOUT_ERRORS
        self.class.result(:timeout, limit: @limit)
      end

      # The rows of the scope the viewer's own rules let through.
      def viewer_rows(key)
        base = @scope || model.all
        rules, = PermissionForge::ResourceChain.rules(@viewer, PermissionForge::ResourceChain.names(model))
        return base if rules.empty?

        base.where(key => PermissionRuleApplier.scope(model_class: model, rules: rules, current_user: @viewer).select(key))
      end

      def rule_rows
        PermissionRuleApplier.scope(model_class: model, rules: [PermissionHashBuilder.rule_entry(@rule)],
                                    current_user: @as || @viewer)
      end

      # The distinct rows of a relation, up to limit + 1, counted in one statement.
      def bounded_count(relation, key)
        inner = relation.unscope(:order).reselect(model.arel_table[key]).distinct.limit(@limit + 1)
        outer = model.base_class.unscoped.from(inner, 'pf_counted_rows')
        outer = outer.optimizer_hints("MAX_EXECUTION_TIME(#{timeout_ms})") if @timeout && adapter == :mysql
        outer.count
      end

      # Runs the counts under PostgreSQL's statement timeout: SET LOCAL in a
      # savepoint that is always rolled back, so the previous value comes
      # back and an open transaction is never aborted.
      def bounded
        return yield unless @timeout && adapter == :postgresql

        numbers = nil
        model.transaction(requires_new: true) do
          model.connection_pool.with_connection { |connection| connection.execute("SET LOCAL statement_timeout = #{timeout_ms}") }
          numbers = yield
          raise ActiveRecord::Rollback
        end
        numbers
      end

      def timeout_ms
        [(@timeout * 1000).ceil, 1].max
      end

      # :postgresql, :mysql or nil. MariaDB answers to the MySQL adapters
      # but ignores the MAX_EXECUTION_TIME hint: no timeout there.
      def adapter
        return @adapter if defined?(@adapter)

        @adapter = model.connection_pool.with_connection do |connection|
          kind = TIMEOUT_ADAPTERS[connection.adapter_name]
          kind unless kind == :mysql && connection.respond_to?(:mariadb?) && connection.mariadb?
        end
      end
    end

    # The attribute guard's decision, read by RuleMatchCount#clear?.
    class RuleMatchCount
      # Takes the attribute guard's decision for one read (its observer:
      # AttributeAccessGuard#notify calls add).
      #
      # @api private
      class Decision
        # @return [Symbol, nil] one of AttributeAccessGuard::ACTIONS
        attr_reader :action

        # @return [void]
        def add(_resource_name, _attribute, action, _user)
          @action = action
        end

        # @param included [Boolean] the guard's include?
        # @param value [Object] the value the guard gave back
        # @param probe [Object] the value it was handed
        # @return [Boolean] whether the read hands over the stored value
        def clear?(included, value, probe)
          case @action
          when :passed then true
          when :unconfigured then included && value.equal?(probe)
          else false
          end
        end
      end
    end
  end
end
