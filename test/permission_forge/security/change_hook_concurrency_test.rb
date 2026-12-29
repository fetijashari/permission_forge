# frozen_string_literal: true

require 'test_helper'

module PermissionForge
  module Security
    # Two admin saves at once. A config.admin_change_authorization that
    # declares a fourth parameter is asked inside the save's own transaction,
    # after the save locked the rows it touches in one order (the Permission
    # Set Groups, the Permission Set, its rows): two saves of one set are
    # judged one after the other, and a group deletion beside a set move
    # waits instead of deadlocking. Each request runs on a connection of its
    # own, so the rows are committed (no test transaction) and removed again.
    # SQLite takes no row lock: these tests run on PostgreSQL and MySQL.
    class ChangeHookConcurrencyTest < ActionDispatch::IntegrationTest
      self.use_transactional_tests = false

      ROOT = '/permission_forge'
      # Children first, so the removal never trips a foreign key.
      TABLES = %w[AuditEvent PermissionSetRule ResourceField ResourceAction PermissionSetCustomPermission
                  PermissionSetUser PermissionSetGroupUser Resource PermissionSet PermissionSetGroup].freeze
      # How long the main thread lets the second save run before the first
      # may go on: long enough to finish, unless something holds it.
      HOLD = 1.5
      ROUNDS = 3

      setup do
        skip 'SQLite takes no row lock: run with DB=postgres or DB=mysql' unless locking_database?

        @old_forgery = ActionController::Base.allow_forgery_protection
        ActionController::Base.allow_forgery_protection = false
        @baseline = TABLES.to_h { |name| [name, model(name).unscoped.maximum(:id) || 0] }
        @set = create_permission_set(name: 'Race')
        @resource = create_resource(permission_set: @set, read_access: true)
        @rules = %w[a b].map do |value|
          create_permission_set_rule(permission_set: @set, resource: @resource, field_name: 'name', operator: 'equal',
                                     field_value: value, is_active: false)
        end
      end

      teardown do
        next unless @baseline

        ActionController::Base.allow_forgery_protection = @old_forgery
        TABLES.each { |name| model(name).unscoped.where(model(name).arel_table[:id].gt(@baseline.fetch(name))).delete_all }
      end

      test 'two saves of one set at once are judged one after the other' do
        ROUNDS.times do |round|
          reset_rules
          statuses = race(at_most_one_active_rule(four: true)) { |session, rule| toggle(session, rule) }

          assert_equal 1, active_rules, "round #{round}: the second save was decided after the first was stored"
          assert_equal [302], statuses.uniq, "round #{round}: one saved, one refused, both answered"
        end
      end

      test 'the same race with a three-parameter hook lets both through' do
        reset_rules
        race(at_most_one_active_rule(four: false)) { |session, rule| toggle(session, rule) }

        assert_equal 2, active_rules, 'both were asked about the same stored state, and both were saved'
      end

      test 'a group deletion beside a set move ends without a deadlock error' do
        ROUNDS.times do |round|
          leaving = create_permission_set_group(name: "Leaving #{round}")
          entering = create_permission_set_group(name: "Entering #{round}")
          moved = create_permission_set(name: "Moved #{round}", permission_set_group: leaving)
          hold = Queue.new
          PermissionForge.configuration.admin_change_authorization = lambda { |_controller, action, _record, _change|
            hold.pop if action == :destroy
            true
          }

          deleting = in_thread { |session| session.delete "#{ROOT}/groups/#{leaving.id}" }
          wait_until_asked(hold)
          moving = in_thread { |session| session.post "#{ROOT}/groups/#{entering.id}/add_set", params: { permission_set_id: moved.id } }
          moving.join(HOLD)
          hold << :go

          assert_equal [302, 302], [deleting.value, moving.value], "round #{round}"
          assert_not PermissionForge::PermissionSetGroup.exists?(leaving.id)
          assert_equal entering.id, moved.reload.permission_set_group_id
        end
      end

      test 'with no hook, two Resource page saves at once: the second builds on what the first stored' do
        PermissionForge.configuration.admin_change_authorization = nil
        @resource.update_columns(delete_access: false)
        path = "#{ROOT}/permission_sets/#{@set.id}/resources/#{@resource.name}/apply"
        apply = ->(flags) { ->(session) { session.patch path, params: { pf: { resources: { @resource.id => flags } } } } }

        statuses = race_after_set_lock(apply.call(read_access: '0'), apply.call(delete_access: '1'))

        assert_equal [302, 302], statuses
        assert_equal [false, false], @resource.reload.values_at(:read_access, :delete_access),
                     'Delete was stored without Read: the second save read its rows before the first was stored'
      end

      test 'while such a hook is asked, another connection cannot take the set’s row' do
        taken = []
        PermissionForge.configuration.admin_change_authorization = lambda { |_controller, _action, _record, _change|
          taken << Thread.new { take_now(@set) }.value
          true
        }

        patch "#{ROOT}/permission_sets/#{@set.id}/switch_mode"

        assert_equal [false], taken.uniq, 'held by the save'
        assert @set.reload.is_muting
        assert Thread.new { take_now(@set) }.value, 'free again once the save is stored'
      end

      private

      def locking_database? = %w[PostgreSQL Mysql2 Trilogy].include?(ActiveRecord::Base.connection.adapter_name)

      def model(name) = "PermissionForge::#{name}".constantize

      def reset_rules
        PermissionForge::PermissionSetRule.where(id: @rules.map(&:id)).update_all(is_active: false)
      end

      def active_rules = PermissionForge::PermissionSetRule.where(permission_set_id: @set.id, is_active: true).count

      def toggle(session, rule)
        session.patch "#{ROOT}/permission_sets/#{@set.id}/resources/#{@resource.name}/rules/#{rule.id}/toggle"
      end

      # A host rule judged on the stored state and the change together: at
      # most one active rule in the set. The first question waits for the
      # main thread, so the second save starts while the first is asked.
      def at_most_one_active_rule(four:)
        @hold = Queue.new
        judge = toggle_judge(@hold)
        return ->(_controller, action, record, change) { judge.call(action, record, change) } if four

        ->(_controller, action, record) { judge.call(action, record, nil) }
      end

      # Judges a :toggle (yes to anything else); the first toggle judged
      # waits on `hold` before it answers.
      def toggle_judge(hold)
        # Not a Mutex: a thread that ends unlocks the Mutexes it holds.
        first = Concurrent::AtomicBoolean.new(true)
        lambda do |action, record, change|
          return true unless action == :toggle

          one_active_rule_at_most?(record, change).tap { hold.pop if first.make_false }
        end
      end

      # Whether the set keeps one active rule at most once the toggle of
      # `record` is saved: as the change's pending copy says, or (a hook
      # handed none) as the stored rule switched.
      def one_active_rule_at_most?(record, change)
        active = change ? change.pending.is_active : !record.is_active
        others = PermissionForge::PermissionSetRule.where(permission_set_id: record.permission_set_id, is_active: true)
        others.where.not(id: record.id).count + (active ? 1 : 0) <= 1
      end

      # Runs the block for each rule on a thread of its own: the first
      # until its question waits, then the second for HOLD at most, then the
      # first goes on. Answers both response statuses.
      def race(hook)
        PermissionForge.configuration.admin_change_authorization = hook
        first = in_thread { |session| yield session, @rules.first }
        wait_until_asked(@hold)
        second = in_thread { |session| yield session, @rules.last }
        second.join(HOLD)
        @hold << :go
        [first.value, second.value]
      end

      # The first request is held right after its first FOR UPDATE on the
      # set's row has answered (its transaction holds the lock); the second
      # then runs for HOLD at most; then the first goes on.
      def race_after_set_lock(first_request, second_request)
        hold = Queue.new
        ActiveSupport::Notifications.subscribed(hold_after_set_lock(hold), 'sql.active_record') do
          first = in_thread { |session| (Thread.current[:pf_first_request] = true) && first_request.call(session) }
          wait_until_asked(hold)
          second = in_thread { |session| second_request.call(session) }
          second.join(HOLD)
          hold << :go
          [first.value, second.value]
        end
      end

      # Waits on `hold` once, in the first request's thread, after its
      # first FOR UPDATE on a set's row.
      def hold_after_set_lock(hold)
        held = Concurrent::AtomicBoolean.new(false)
        lambda do |*, payload|
          next unless Thread.current[:pf_first_request] && payload[:sql].match?(/permission_sets.*FOR UPDATE/m)

          hold.pop if held.make_true
        end
      end

      # The request runs in its own session, on its own thread and
      # connection, in the suite's tenant.
      def in_thread
        session = open_session
        tenant = ActsAsTenant.test_tenant
        Thread.new do
          ActsAsTenant.test_tenant = tenant
          yield session
          session.response.status
        end
      end

      def wait_until_asked(hold)
        deadline = Process.clock_gettime(Process::CLOCK_MONOTONIC) + 10
        sleep 0.01 until hold.num_waiting.positive? || Process.clock_gettime(Process::CLOCK_MONOTONIC) > deadline
        assert hold.num_waiting.positive?, 'the first question never came'
      end

      # Whether another connection takes the row at once (NOWAIT).
      def take_now(record)
        record.class.connection_pool.with_connection do |connection|
          connection.transaction do
            connection.select_value("SELECT id FROM #{record.class.quoted_table_name} WHERE id = #{Integer(record.id)} FOR UPDATE NOWAIT")
          end
        end
        true
      rescue ActiveRecord::StatementInvalid
        false
      end
    end
  end
end
