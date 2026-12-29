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
    # Result is :unavailable with a reason, decided in this order and
    # before any row is read:
    #
    # - `no_viewer` — nobody, or an object without permissions_hash, or
    #   whose permissions_hash is no Hash;
    # - `no_model` — the rule's Resource names no model with a table;
    # - `no_key` — the model has no single-column primary key;
    # - `tenant_missing` — tenancy is on (tenant_model) and no `scope:` was
    #   given or no tenant is current: a model's own rows are not scoped by
    #   tenant unless the host scopes them;
    # - `not_readable` — the viewer's entries along the model's Resource
    #   chain (and that of each loaded single-table subclass) do not grant
    #   Read (ResourceChain.readable?);
    # - `custom_operator` — the operator is none of the built-in ones
    #   (Operators::Constants::OPERATORS), or one whose strategy is no longer
    #   the one the gem ships (Operators::Registry::SHIPPED_STRATEGIES): what
    #   a host strategy compares cannot be told;
    # - `secret_column` — the rule compares a secret column (SecretColumns);
    # - `path_outside_scope` — a join rule counted in a `scope:`: the scope
    #   bounds the rows of the rule's model, not the rows the join reads on
    #   the models along the path (those of another tenant, for one), which
    #   would tell the count apart;
    # - `path_not_readable` — a join rule whose path the viewer cannot read
    #   whole: a model on it (a :through model included) the viewer cannot
    #   read, or reads only through rules of their own; a key or type column
    #   the join compares that the viewer does not read as stored, judged on
    #   the model the path is followed from; an association with a scope of
    #   its own; a default scope of a joined model that does more than match
    #   such columns to values; or a link that cannot be judged (a composite
    #   key, a polymorphic one, a has_and_belongs_to_many, whose join model
    #   is no Resource a set holds) (ViewerAccess);
    # - `field_not_readable` — the compared column is one the gem's own read
    #   would not hand the viewer as stored (hidden, masked, unconfigured and
    #   blocked, a column the model ignores: AttributeAccessGuard), on its
    #   model or a loaded single-table subclass of it, a name the rule's
    #   query gives a table that cannot be told (RuleColumn::UNKNOWN), or a
    #   name qualified with a schema (or a database) its model's table is not
    #   named with (`table_name`): the database compares the name as
    #   written, so it could be another table's column, or none.
    #
    # Then, still before any row is read: a rule that compares the current
    # user differs per person, and is counted only for the person named with
    # `as:`, else :per_person. Only then is a callable `scope:` called (once):
    # it returns the relation to count in, or nil for none
    # (`not_counted_here`). A `scope:` with a limit, an offset, a group, a
    # having, a distinct, a lock, a FROM or a WITH of its own (or a model
    # whose default scope has one, or a select written in SQL) is
    # `scope_not_plain`: its rows are not one set both counts can share. A
    # rule whose path cannot be followed gives no number
    # (`field_not_readable`: there is no column to compare).
    # Any other rule the applier cannot read (an unknown join type, a value
    # the column cannot hold) matches nothing and counts 0, without an error.
    #
    # Each count stops at `limit + 1` counted rows (:over_limit when one of
    # them does): the limit bounds what is counted, not what the database
    # reads to find it (the rule is compared over the model's whole table,
    # so how long a count takes can depend on rows outside the scope). On
    # PostgreSQL and MySQL each also stops at a statement timeout (:timeout),
    # never longer than one the database already holds (StatementTimeout):
    # PostgreSQL inside a savepoint that is rolled back (the previous
    # statement_timeout comes back, the connection stays usable), MySQL with
    # a MAX_EXECUTION_TIME hint on the statement. MariaDB (which ignores that
    # hint) and other databases have the limit only. Two count queries at
    # most, on the model's own connection.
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
      # The largest limit: limit + 1 rows is a LIMIT the databases take (a signed 64-bit integer).
      MAX_LIMIT = (2**63) - 2
      # The default statement timeout of each count, in seconds.
      DEFAULT_TIMEOUT = 2.0
      # The longest timeout, in seconds: PostgreSQL's statement_timeout holds at most 2,147,483,647 ms.
      MAX_TIMEOUT = 2_147_483
      # Every status a Result has.
      STATUSES = %i[counted over_limit per_person timeout unavailable].freeze
      # Every reason an :unavailable Result of this service has.
      REASONS = %i[no_viewer no_model no_key tenant_missing scope_not_plain not_readable custom_operator secret_column
                   path_outside_scope path_not_readable field_not_readable not_counted_here].freeze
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
      # @param scope [ActiveRecord::Relation, #call, nil] the rows to count in (default: the model's all,
      #   default scopes kept); required while tenancy is on. A callable is called once, only when a
      #   count will run, and returns such a relation, or nil for no count (`not_counted_here`)
      # @param limit [Integer] rows each count stops at (plus one), 1 to MAX_LIMIT
      # @param timeout [Numeric, nil] seconds per count statement where the database has a timeout, above 0
      #   and at most MAX_TIMEOUT; nil: none of the count's own
      # @return [Result]
      # @raise [ArgumentError] for an `as:` without an id, a `scope:` that is neither a relation nor a
      #   callable, a relation (given or returned) of another model, a limit or a timeout out of its range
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
        @rule = rule
        @viewer = viewer
        @as = as
        @scope = scope
        @limit = limit
        @timeout = timeout
        check_arguments!
      end

      # @return [Result]
      def call
        decided = suspended { refused || per_person }
        return decided if decided

        rows = scope_rows
        return unavailable(:not_counted_here) if rows == :not_counted_here

        suspended { shaped?(rows || model.all) ? unavailable(:scope_not_plain) : count(rows || model.all) }
      end

      private

      # The class names the arguments' classes, never their values.
      def check_arguments!
        raise ArgumentError, "as must be nil or a person with an id (got #{@as.class})" unless @as.nil? || !@as.try(:id).nil?
        raise ArgumentError, "scope must be an ActiveRecord::Relation, a callable or nil (got #{@scope.class})" unless scope_argument?(@scope)
        raise ArgumentError, "limit must be an Integer from 1 to #{MAX_LIMIT} (got #{@limit.class})" unless limit_argument?(@limit)
        raise ArgumentError, "timeout must be nil or a number of seconds above 0 and at most #{MAX_TIMEOUT}" unless timeout_argument?(@timeout)
      end

      def scope_argument?(scope)
        scope.nil? || scope.is_a?(ActiveRecord::Relation) || scope.respond_to?(:call)
      end

      def limit_argument?(limit) = limit.is_a?(Integer) && limit.between?(1, MAX_LIMIT)

      def timeout_argument?(timeout)
        timeout.nil? || (timeout.is_a?(Numeric) && timeout.real? && timeout.finite? && timeout.positive? && timeout <= MAX_TIMEOUT)
      end

      def suspended(&) = PermissionForge::Concerns::AutoPermissionScoping.internally_suspended(&)

      def unavailable(reason) = self.class.result(:unavailable, reason: reason, limit: @limit)

      def model
        return @model if defined?(@model)

        @model = PermissionForge::Operators::RuleColumn.rule_model(@rule)
      end

      def access = @access ||= ViewerAccess.new(@viewer)

      def statement_timeout = @statement_timeout ||= StatementTimeout.new(model, @timeout)

      # The Result of a refusal, or nil.
      def refused
        reason = subject_refusal || access_refusal || rule_refusal
        unavailable(reason) if reason
      end

      def per_person
        self.class.result(:per_person, limit: @limit) if per_person?
      end

      # Whom and what is counted: a viewer, a model with one key, the rows of the tenant.
      def subject_refusal
        return :no_viewer unless @viewer.respond_to?(:permissions_hash) && @viewer.permissions_hash.is_a?(Hash)
        return :no_model unless model
        return :no_key unless model.primary_key.is_a?(String)

        check_relation!(@scope)
        :tenant_missing if tenant_missing?
      end

      def check_relation!(relation)
        return unless relation.is_a?(ActiveRecord::Relation) && relation.model != model

        raise ArgumentError, "scope must be a relation of #{model.name} (got #{relation.model.name})"
      end

      def tenant_missing?
        return false unless PermissionForge.configuration.tenant_enabled?

        @scope.nil? || PermissionForge.ambient_tenant_id.nil?
      end

      def access_refusal
        :not_readable unless access.readable?(model)
      end

      def rule_refusal
        return :custom_operator unless builtin_operator?
        return :secret_column if PermissionForge::SecretColumns.new.rule?(@rule)
        return :path_outside_scope if @rule.join_rule? && !@scope.nil?
        return :path_not_readable unless access.path_open?(model, @rule)

        :field_not_readable unless field_clear?
      end

      # A built-in operator, compared with the strategy the gem ships for it.
      def builtin_operator?
        name = @rule.operator.to_s
        shipped = PermissionForge::Operators::Registry::SHIPPED_STRATEGIES[name]
        !shipped.nil? && PermissionForge::Operators::Registry.strategies[name] == shipped
      end

      # The compared column is read in the clear by the viewer, on its model
      # and on every loaded single-table subclass. A name the applier
      # compares nothing for (malformed, foreign, unresolvable, missing)
      # matches nothing; one it cannot tell is refused.
      def field_clear?
        target = PermissionForge::Operators::RuleColumn.for_rule(@rule)
        return false if target.nil? || target.equal?(PermissionForge::Operators::RuleColumn::UNKNOWN)
        return true if target.model.nil? || target.column.nil?

        named_as_stored?(target.model) && access.columns_clear?(target.model, [target.column.name])
      end

      # A schema (or a database) before the table of a name is not looked
      # at by RuleColumn, and the database compares the name as written: a
      # table of that name elsewhere, or none (an error). So the name counts
      # only with the schema its model's table is named with (`table_name`),
      # told from the names alone.
      def named_as_stored?(klass)
        *qualifier, _name = @rule.field_name.to_s.split('.')
        qualifier.size < 2 || qualifier.join('.') == klass.table_name.to_s
      end

      def per_person?
        @as.nil? && PermissionForge::Operators::ValueTyping.current_user?(@rule.operator, @rule.field_value)
      end

      # The rows to count in: the relation given; the one a callable
      # returns (called here, after every refusal, outside the gem's
      # suspension like a relation the caller builds), :not_counted_here
      # for nil; nil for no scope.
      def scope_rows
        return @scope if @scope.nil? || @scope.is_a?(ActiveRecord::Relation)

        rows = @scope.call
        return :not_counted_here if rows.nil?
        raise ArgumentError, "scope must return an ActiveRecord::Relation or nil (got #{rows.class})" unless rows.is_a?(ActiveRecord::Relation)

        check_relation!(rows)
        rows
      end

      # Rows that are not one plain set of the model's rows, or a model whose
      # default scope selects in SQL (it may fold the rows the model reads;
      # a scope's own select only bounds, the count selects the key alone).
      def shaped?(rows)
        rows.limit_value || rows.offset_value || rows.distinct_value || rows.lock_value || grouped?(rows) || own_source?(rows) ||
          !ViewerAccess.plain_select?(model, model.default_scoped)
      end

      def grouped?(rows) = rows.group_values.any? || !rows.having_clause.empty?

      # A FROM or a WITH of the relation's own.
      def own_source?(rows) = !rows.from_clause.empty? || (rows.respond_to?(:with_values) && rows.with_values.any?)

      def count(rows)
        key = model.primary_key
        readable = viewer_rows(rows, key)
        matching = readable.where(key => rule_rows.reselect(key))
        counted(*statement_timeout.around { [bounded_count(matching, key), bounded_count(readable, key)] })
      rescue *TIMEOUT_ERRORS
        self.class.result(:timeout, limit: @limit)
      end

      def counted(matching, total)
        status = [matching, total].any? { |number| number > @limit } ? :over_limit : :counted
        Result.new(status: status, matching: matching, total: total, reason: nil, limit: @limit)
      end

      # The rows the viewer's own rules let through.
      def viewer_rows(base, key)
        rules, = PermissionForge::ResourceChain.rules(@viewer, PermissionForge::ResourceChain.names(model))
        return base if rules.empty?

        base.where(key => PermissionRuleApplier.scope(model_class: model, rules: rules, current_user: @viewer).reselect(key))
      end

      def rule_rows
        PermissionRuleApplier.scope(model_class: model, rules: [PermissionHashBuilder.rule_entry(@rule)],
                                    current_user: @as || @viewer)
      end

      # The distinct rows of a relation, up to limit + 1, counted in one
      # statement.
      def bounded_count(relation, key)
        inner = relation.unscope(:order).reselect(model.arel_table[key]).distinct.limit(@limit + 1)
        statement_timeout.hinted(model.base_class.unscoped.from(inner, 'pf_counted_rows')).count
      end
    end
  end
end
