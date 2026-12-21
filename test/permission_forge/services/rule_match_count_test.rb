require 'test_helper'
require_relative '../sti_models'

module PermissionForge
  module Services
    # Services::RuleMatchCount: how many of the records the viewer can read
    # a rule lets through ("N of M records you can read").
    class RuleMatchCountTest < ActiveSupport::TestCase
      setup do
        @viewer = create_user
        @other = create_user
        @set = create_permission_set
        create_permission_set_user(user: @viewer, permission_set: @set)
        @resource = create_resource(permission_set: @set, name: 'PfStiTicket', read_access: true)
        create_resource_field(resource: @resource, name: 'title', label: 'Title', read_access: true)
        create_resource_field(resource: @resource, name: 'status', label: 'Status', read_access: true)
        create_resource_field(resource: @resource, name: 'owner_id', label: 'Owner', read_access: true)
        %w[open open closed].each_with_index do |status, index|
          PfStiTicket.create!(title: "T#{index}", status: status, owner_id: index.zero? ? @viewer.id : @other.id)
        end
        @viewer.regenerate_permissions
      end

      def rule(**attrs)
        PermissionForge::PermissionSetRule.new({ resource: @resource, permission_set: @set, name: 'Probe', field_name: 'status',
                                                 operator: 'equal', field_value: 'open', include_nulls: false }.merge(attrs))
      end

      def count(rule, **)
        RuleMatchCount.call(rule: rule, viewer: @viewer, scope: PfStiTicket.all, **)
      end

      def numbers(result)
        [result.status, result.matching, result.total]
      end

      test 'a rule with matches, with none, with every readable record, and a refused rule' do
        some = count(rule)
        assert_equal [:counted, 2, 3], numbers(some)
        assert_not some.none?
        assert_not some.all?

        none = count(rule(field_value: 'archived'))
        assert_equal [:counted, 0, 3], numbers(none)
        assert none.none?

        every = count(rule(operator: 'is_not_null', field_value: ''))
        assert_equal [:counted, 3, 3], numbers(every)
        assert every.all?

        refused = count(rule(field_name: 'secret', field_value: 's1'))
        assert_equal [:unavailable, nil, nil], numbers(refused)
        assert_equal :secret_column, refused.reason
      end

      test 'the count stops at the limit and says more than' do
        result = count(rule, limit: 1)
        assert_equal :over_limit, result.status
        assert_equal [2, 2], [result.matching, result.total], 'each count stops at limit + 1'
        assert result.over_limit?(result.matching)
        assert result.over_limit?(result.total)

        exact_matching = count(rule(field_value: 'closed'), limit: 2)
        assert_equal [:over_limit, 1, 3], numbers(exact_matching)
        assert_not exact_matching.over_limit?(exact_matching.matching)
        assert exact_matching.over_limit?(exact_matching.total)
        assert_not exact_matching.all?, 'a number above the limit is never "every record"'
      end

      test 'a rule that compares the current user is counted only for a named person' do
        mine = rule(field_name: 'owner_id', field_value: 'current_user')
        per_person = count(mine)
        assert_equal [:per_person, nil, nil], numbers(per_person)

        assert_equal [:counted, 1, 3], numbers(count(mine, as: @viewer))
        assert_equal [:counted, 2, 3], numbers(count(mine, as: @other))
      end

      test 'a rule the applier cannot read counts nothing and runs no error' do
        unknown_join = rule(join_type: 'cross_join')
        assert_equal [:counted, 0, 3], numbers(count(unknown_join))

        broken_path = rule(join_type: 'joins', field_accessor_path: 'no_such_association', field_name: 'name')
        assert_equal :unavailable, count(broken_path).status, 'a path that cannot be told gives no number'

        unusable_value = rule(field_name: 'owner_id', field_value: 'not a number')
        assert_equal [:counted, 0, 3], numbers(count(unusable_value))
      end

      test 'two count queries at most' do
        count(rule) # schema and permissions read once
        queries = []
        callback = ->(*, payload) { queries << payload[:sql] unless payload[:name] == 'SCHEMA' }
        ActiveSupport::Notifications.subscribed(callback, 'sql.active_record') { count(rule) }

        counts = queries.grep(/\bCOUNT\(/i)
        assert_equal 2, counts.size, queries.join("\n")
        assert(counts.all? { |sql| sql.include?('LIMIT') }, 'both counts are bounded')
      end

      # Database-specific: PostgreSQL sets statement_timeout in a savepoint it
      # rolls back, MySQL puts MAX_EXECUTION_TIME on the statement.
      test 'the statement timeout stops a slow count, leaves the connection usable and restores the previous timeout' do
        adapter = PfStiTicket.connection_pool.with_connection(&:adapter_name)
        kind = RuleMatchCount::TIMEOUT_ADAPTERS[adapter]
        skip "#{adapter} has no statement timeout: the row limit bounds a count there" unless kind

        slow = PfStiTicket.where(Arel.sql(kind == :mysql ? 'SLEEP(0.2) = 0' : 'pg_sleep(0.2) IS NOT NULL'))
        setting = kind == :mysql ? 'max_execution_time' : 'statement_timeout'
        PfStiTicket.connection_pool.with_connection do |c|
          c.execute(kind == :mysql ? 'SET SESSION max_execution_time = 7000' : "SET statement_timeout = '7s'")
        end
        read_setting = lambda do
          PfStiTicket.connection_pool.with_connection do |c|
            c.select_value(kind == :mysql ? 'SELECT @@SESSION.max_execution_time' : 'SHOW statement_timeout').to_s
          end
        end
        previous = read_setting.call

        assert_equal :timeout, RuleMatchCount.call(rule: rule, viewer: @viewer, scope: slow, timeout: 0.05).status
        assert_equal previous, read_setting.call, "the previous #{setting} is back"
        assert_equal 3, PfStiTicket.count, 'the connection is usable after'
        assert_equal [:counted, 2, 3], numbers(count(rule)), 'and counts again'
      ensure
        if kind
          PfStiTicket.connection_pool.with_connection do |c|
            c.execute(kind == :mysql ? 'SET SESSION max_execution_time = 0' : 'SET statement_timeout = 0')
          end
        end
      end

      test 'the arguments are checked' do
        assert_raises(ArgumentError) { count(rule, limit: 0) }
        assert_raises(ArgumentError) { count(rule, timeout: -1) }
        assert_raises(ArgumentError) { RuleMatchCount.call(rule: rule, viewer: @viewer, scope: [1]) }
        assert_raises(ArgumentError) { RuleMatchCount.call(rule: rule, viewer: @viewer, scope: Customer.all) }
      end
    end
  end
end
