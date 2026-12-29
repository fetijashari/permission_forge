# frozen_string_literal: true

require_relative 'admin_test_case'
require_relative 'change_authorization_test'

module PermissionForge
  module Html
    # config.admin_change_authorization declaring a fourth parameter: handed a
    # PermissionForge::PendingChange, and, for a request that saves, asked
    # inside the save's own transaction after the save locked its rows. Every
    # route of ChangeAuthorizationTest::CASES is walked: what the hook was
    # shown (the pending copy, the changes) is what was stored.
    class ChangeAuthorizationPendingTest < AdminTestCase
      CASES = ChangeAuthorizationTest::CASES
      MODELS = ChangeAuthorizationTest::MODELS
      SAVE_ASSIGNED = ChangeAuthorizationTest::SAVE_ASSIGNED
      SET = ChangeAuthorizationTest::SET
      RES = ChangeAuthorizationTest::RES

      # The routes that show a change without saving it.
      PAGES = %w[permission_sets#review permission_sets#confirm_destroy permission_sets#confirm_switch_mode
                 resources#review resources#confirm_destroy resource_actions#confirm_destroy
                 permission_set_rules#confirm_destroy permission_set_groups#confirm_destroy].freeze
      # Saves that also write rows of their own making, which a pending
      # change does not list: a copy's rows, the fields Sync or a preset
      # adds.
      GENERATED = %w[permission_sets#duplicate permission_set_groups#duplicate resources#create resources#sync].freeze
      # Creates that touch no stored row: there is nothing to lock.
      NOTHING_STORED = %w[permission_sets#create permission_set_groups#create].freeze
      # The routes that ask about a stored rule.
      STORED_RULE_SITES = %w[permission_set_rules#update permission_set_rules#toggle permission_set_rules#destroy
                             permission_set_rules#confirm_destroy].freeze

      # One question the hook was asked: the PendingChange, whether a
      # transaction was open and how many lock statements had run by then.
      Asked = Struct.new(:action, :record, :change, :in_transaction, :locks, keyword_init: true)
      # What a hook raises when its own policy store is unreachable.
      class PolicyDown < StandardError; end

      setup do
        @action = create_resource_action(resource: @resource)
        @rule = create_permission_set_rule(permission_set: @set, resource: @resource, field_name: 'name', operator: 'equal',
                                           field_value: 'a')
        @group = create_permission_set_group(name: 'Ops')
        @grouped = create_permission_set(name: 'Grouped', permission_set_group: @group)
        @locks = []
        @lock_watch = ActiveSupport::Notifications.subscribe('sql.active_record') do |*, payload|
          @locks << payload[:sql] if payload[:sql].include?(PermissionForge::Admin::ChangeSave::MARKER)
        end
      end

      teardown { ActiveSupport::Notifications.unsubscribe(@lock_watch) }

      CASES.each do |site, (verb, path, params, requests)|
        test "#{site}: what the hook was shown is what was stored" do
          asked = ask_pending
          expected = instance_exec(&requests)
          before = rows

          public_send(verb, pf(instance_exec(&path)), params: instance_exec(&params))

          assert_equal expected.map(&:first), asked.map(&:action), 'asked in the order a three-parameter hook is'
          if PAGES.include?(site)
            assert_asked_on_a_page(asked)
          else
            assert_asked_in_the_save(site, asked)
            assert_stored_as_shown(site, expected.first.first, asked, before, rows)
          end
        end

        test "#{site}: a three-parameter hook is asked as before: before the save, outside any transaction, no lock" do
          seen = []
          PermissionForge.configuration.admin_change_authorization = lambda { |_controller, action, _record|
            seen << [action, !PermissionForge::OpenTransaction.current.nil?]
            true
          }

          public_send(verb, pf(instance_exec(&path)), params: instance_exec(&params))

          assert_equal instance_exec(&requests).map(&:first), seen.map(&:first)
          assert_equal [false], seen.map(&:last).uniq
          assert_empty @locks
        end

        test "#{site}: a three-parameter hook's refusal is recorded from the request's records, as before" do
          reads = reads_after_refusal { public_send(verb, pf(instance_exec(&path)), params: instance_exec(&params)) }

          assert_equal 1, PermissionForge::AuditEvent.unscoped.where(event: 'admin.auth_failed').count
          assert_equal refusal_reads(site), reads
        end
      end

      test 'a hook with four parameters is asked once per save, inside the save’s transaction, after the lock' do
        asked = ask_pending

        patch pf("#{instance_exec(&SET)}/switch_mode")

        assert_equal %i[update switch_mode], asked.map(&:action)
        assert(asked.all?(&:in_transaction))
        assert_equal [1], asked.map(&:locks).uniq, 'the set’s row was locked once, before the first question'
        assert_match(/permission_sets/, @locks.first)
        assert(asked.all? { |question| question.change.locked? })
        assert @set.reload.is_muting
      end

      test 'a confirmation page and the review step ask without a lock, and the change says so' do
        asked = ask_pending

        post pf("#{instance_exec(&SET)}/review"), params: { pf: { set: { name: 'Wider' } } }
        get pf("#{instance_exec(&SET)}/switch_mode")
        get pf("#{instance_exec(&SET)}/delete")

        assert_equal %i[update update switch_mode destroy], asked.map(&:action)
        assert(asked.none? { |question| question.change.locked? || question.in_transaction })
        assert_empty @locks
        review, switch, _, destroy = asked.map(&:change)
        assert_equal 'Wider', review.pending.name
        assert_equal([['name', 'Sales rep', 'Wider']], review.changes.map { |entry| [entry.attribute, entry.from, entry.to] })
        assert switch.pending.is_muting
        assert_nil destroy.pending
        assert_equal 'Sales rep', @set.reload.name
        assert_not @set.is_muting
      end

      test 'a refusal inside the transaction writes nothing, keeps a row the hook wrote and records one refusal event' do
        written = save = nil
        PermissionForge.configuration.admin_change_authorization = lambda { |_controller, action, _record, change|
          save ||= PermissionForge::OpenTransaction.current
          written ||= Supplier.create!(name: 'Written by the hook')
          !(action == :switch_mode && change.pending.is_muting)
        }
        events = []
        watch = ->(*, payload) { events << save&.finished? if payload[:sql].match?(/INSERT INTO .audit_events./i) }
        before = rows

        ActiveSupport::Notifications.subscribed(watch, 'sql.active_record') do
          patch pf("#{instance_exec(&SET)}/switch_mode")
        end

        assert_redirected_to pf(instance_exec(&SET))
        assert_equal I18n.t('permission_forge.flash.change_not_authorized'), flash[:alert]
        assert_equal before, rows, 'the request changed no row'
        assert Supplier.exists?(written.id), 'the hook’s own row stays'
        refusals = PermissionForge::AuditEvent.unscoped.where(event: 'admin.auth_failed')
        assert_equal 1, refusals.count
        assert_equal %w[change_not_authorized switch_mode], refusals.first.data.values_at('reason', 'action')
        assert_equal [true], events, 'one event, written once the save’s transaction had ended'
      end

      test 'a refusal with a reason from a hook asked inside the save: its message is shown and its code recorded' do
        asked_in = []
        PermissionForge.configuration.admin_change_authorization = lambda { |_controller, _action, _record, change|
          asked_in << change.locked?
          PermissionForge.refusal(:frozen_week, message: 'No changes this week.')
        }
        before = rows

        patch pf("#{instance_exec(&SET)}/switch_mode")

        assert_redirected_to pf(instance_exec(&SET))
        assert_equal ['No changes this week.', nil], [flash[:pf_host_alert], flash[:alert]]
        assert_equal [true], asked_in
        assert_equal before, rows
        refusal = PermissionForge::AuditEvent.unscoped.where(event: 'admin.auth_failed').sole
        assert_equal 'frozen_week', refusal.data['refusal_code']
      end

      test 'a row the hook wrote goes when Review and save then fails validation' do
        create_permission_set(name: 'Taken')
        written = []
        PermissionForge.configuration.admin_change_authorization = lambda { |_controller, _action, _record, _change|
          written << Supplier.create!(name: 'Written by the hook')
          true
        }

        patch pf("#{instance_exec(&SET)}/apply"), params: { pf: { set: { name: 'Taken' } } }

        assert_equal 'Sales rep', @set.reload.name
        assert_equal 1, written.size, 'the hook was asked'
        assert_not Supplier.exists?(written.first.id)
      end

      test 'a raising hook rolls back what it wrote and raises' do
        PermissionForge.configuration.admin_change_authorization = lambda { |_controller, _action, _record, _change|
          Supplier.create!(name: 'Rolled back')
          raise PolicyDown, 'policy down'
        }
        before = rows

        assert_raises(PolicyDown) { patch pf("#{instance_exec(&SET)}/switch_mode") }
        assert_equal before, rows
        assert_not Supplier.exists?(name: 'Rolled back')
      end

      test 'the cache note of a save is the same with and without such a hook' do
        notes = [nil, ->(_controller, _action, _record) { true }, ->(_controller, _action, _record, _change) { true }]
                .each_with_index.map do |hook, index|
          set = create_permission_set(name: "Cache note #{index}")
          field = create_resource_field(resource: create_resource(permission_set: set, read_access: true), name: 'email',
                                        read_access: true)
          PermissionForge.configuration.admin_change_authorization = hook
          patch pf("/permission_sets/#{set.id}/apply"), params: { pf: { fields: { field.id => { is_active: '0' } } } }

          assert_not field.reload.is_active
          flash.to_h.slice('notice', 'alert')
        end

        assert_equal 1, notes.uniq.size, notes.inspect
      end

      test 'with no hook, a save opens no transaction and runs no query it did not run before' do
        warm_up
        statements = {}
        [nil, ->(_controller, _action, _record) { true }].each do |hook|
          PermissionForge.configuration.admin_change_authorization = hook
          set = create_permission_set(name: "Plain #{hook ? 'with' : 'without'}")
          sql = []
          watch = ->(*, payload) { sql << payload[:sql] unless payload[:name] == 'SCHEMA' }
          ActiveSupport::Notifications.subscribed(watch, 'sql.active_record') { patch pf("/permission_sets/#{set.id}/switch_mode") }
          statements[hook ? :three : :none] = sql
        end

        assert_empty @locks
        savepoints = statements.transform_values { |sql| sql.count { |statement| statement.match?(/\A(SAVEPOINT|BEGIN)/i) } }
        assert_equal savepoints[:none], savepoints[:three], 'the save’s own transactions, nothing around them'
        assert_equal statements[:none].size, statements[:three].size - 1, 'a three-parameter hook adds only its read of the set'
        controller = PermissionForge::PermissionSetsController.new
        PermissionForge.configuration.admin_change_authorization = nil
        assert_equal(:saved, assert_no_queries_in { controller.send(:pf_change_save) { :saved } })
        assert_nil(assert_no_queries_in { controller.send(:pf_change_ask!, @set) })
      end

      {
        'a group' => [-> { "/groups/#{@group.id}" }, -> { { group: { name: 'Never stored' } } }, -> { @group }],
        'a rule' => [-> { "#{instance_exec(&RES)}/rules/#{@rule.id}" },
                     -> { { rule: { name: 'Never stored', field_name: 'name', operator: 'equal', value: 'y' } } }, -> { @rule }]
      }.each do |what, (path, params, record)|
        test "a refused rename of #{what} is recorded under its stored name, with three parameters and with four" do
          stored = instance_exec(&record).name
          labels = [->(_c, action, _r) { action != :update }, ->(_c, action, _r, _change) { action != :update }].map do |hook|
            PermissionForge.configuration.admin_change_authorization = hook
            patch pf(instance_exec(&path)), params: instance_exec(&params)

            assert_equal stored, instance_exec(&record).reload.name
            PermissionForge::AuditEvent.unscoped.where(event: 'admin.auth_failed').order(:id).last.record_label
          end

          assert_equal [stored, stored], labels
        end
      end

      test 'a refused rename of a set is recorded as asked before the save, and as stored when asked in it' do
        hooks = { three: ->(_c, action, _r) { action != :update }, four: ->(_c, action, _r, _change) { action != :update } }
        labels = hooks.to_h do |arity, hook|
          PermissionForge.configuration.admin_change_authorization = hook
          patch pf("#{instance_exec(&SET)}/apply"), params: { pf: { set: { name: 'Wider' } } }
          post pf("#{instance_exec(&SET)}/review"), params: { pf: { set: { name: 'Wider' } } }

          assert_equal 'Sales rep', @set.reload.name
          [arity, PermissionForge::AuditEvent.unscoped.where(event: 'admin.auth_failed').order(:id).last(2).map(&:record_label)]
        end

        assert_equal({ three: %w[Wider Wider], four: ['Sales rep', 'Wider'] }, labels)
      end

      test 'the documented one-active-rule hook refuses a second active rule, created or switched on' do
        PermissionForge.configuration.admin_change_authorization = lambda { |_controller, action, record, change|
          next true unless %i[create toggle].include?(action) && record.is_a?(PermissionForge::PermissionSetRule)
          next true unless change.pending.is_active

          PermissionForge::PermissionSetRule.where(permission_set_id: change.pending.permission_set_id, is_active: true).none?
        }
        off = create_permission_set_rule(permission_set: @set, resource: @resource, field_name: 'name', operator: 'equal',
                                         field_value: 'b', is_active: false)

        post pf("#{instance_exec(&RES)}/rules"), params: { rule: { name: 'Second', field_name: 'name', operator: 'equal', value: 'x' } }
        patch pf("#{instance_exec(&RES)}/rules/#{off.id}/toggle")

        assert_not PermissionForge::PermissionSetRule.exists?(name: 'Second')
        assert_not off.reload.is_active
        assert_equal 2, PermissionForge::AuditEvent.unscoped.where(event: 'admin.auth_failed').count
        @rule.update!(is_active: false)
        patch pf("#{instance_exec(&RES)}/rules/#{off.id}/toggle")
        assert off.reload.is_active, 'allowed once no other rule is active'
      end

      # --- what another request stored between the first read and the lock

      test 'a set locked between the first read and the lock is refused under the lock, and the hook is not asked' do
        asked = ask_pending
        set_id = @set.id
        between(-> { PermissionForge::PermissionSet.where(id: set_id).update_all(is_editable: false) }) do
          patch pf("#{instance_exec(&SET)}/switch_mode")
        end

        assert_response :redirect
        assert_empty asked
        assert_not @set.reload.is_muting
      end

      test 'a Resource locked between the first read and the lock refuses a rule toggle, and the hook is not asked' do
        asked = ask_pending
        resource_id = @resource.id
        between(-> { PermissionForge::Resource.where(id: resource_id).update_all(is_editable: false) }) do
          patch pf("#{instance_exec(&RES)}/rules/#{@rule.id}/toggle")
        end

        assert_empty asked
        assert @rule.reload.is_active
      end

      test 'a rule switched off meanwhile: the hook is shown, and the save stores, the switch of the stored value' do
        asked = ask_pending
        rule_id = @rule.id
        between(-> { PermissionForge::PermissionSetRule.where(id: rule_id).update_all(is_active: false) }) do
          patch pf("#{instance_exec(&RES)}/rules/#{@rule.id}/toggle")
        end

        toggle = asked.find { |question| question.action == :toggle }
        assert_equal [['is_active', false, true]], listed(toggle.change)
        assert_not toggle.record.is_active, 'the record as read under the lock'
        assert @rule.reload.is_active
      end

      test 'Read switched off meanwhile: a Resource page save keeps Delete off, and the hook is not shown it on' do
        asked = ask_pending
        resource_id = @resource.id
        between(-> { PermissionForge::Resource.where(id: resource_id).update_all(read_access: false) }) do
          patch pf("#{instance_exec(&RES)}/apply"), params: { pf: { resources: { @resource.id => { delete_access: '1' } } } }
        end

        assert_not @resource.reload.delete_access, 'Delete stored without Read'
        assert_not(asked.first.change.changes.any? { |entry| entry.attribute == 'delete_access' && entry.to })
      end

      test 'a group renamed meanwhile: the group page lists the change from the stored name' do
        asked = ask_pending
        group_id = @group.id
        between(-> { PermissionForge::PermissionSetGroup.where(id: group_id).update_all(name: 'Meanwhile') }) do
          patch pf("/groups/#{@group.id}"), params: { group: { name: 'Mine' } }
        end

        assert_equal [%w[name Meanwhile Mine]], listed(asked.first.change)
        assert_equal 'Mine', @group.reload.name
      end

      test 'a set moved to another group meanwhile: adding it asks :remove_set of the group it is in under the lock' do
        asked = ask_pending
        other = create_permission_set_group(name: 'Sales')
        set_id = @set.id
        between(-> { PermissionForge::PermissionSet.where(id: set_id).update_all(permission_set_group_id: other.id) }) do
          post pf("/groups/#{@group.id}/add_set"), params: { permission_set_id: @set.id }
        end

        assert_equal %i[update add_set remove_set], asked.map(&:action)
        assert_equal other.id, asked.last.record.id
        assert_equal [['permission_set_group_id', other.id, @group.id]], listed(asked.first.change)
        assert_equal @group.id, @set.reload.permission_set_group_id
      end

      test 'a new set started from one whose stored IP list was never normalized: pending is what is stored' do
        source = create_permission_set(name: 'Old source')
        source.update_columns(allowed_ips: ' 10.0.0.1 ,  10.0.0.2 ')
        asked = ask_pending

        post pf('/permission_sets'), params: { name: 'From old', type: 'granting', start_from_granting: source.id }

        created = PermissionForge::PermissionSet.find_by!(name: 'From old')
        create = asked.find { |question| question.action == :create }
        assert_equal created.allowed_ips.inspect, create.change.pending.allowed_ips.inspect
        assert_equal created.allowed_ips.inspect, create.change.changes.find { |entry| entry.attribute == 'allowed_ips' }&.to.inspect
        assert(create.change.changes.all? { |entry| entry.record.equal?(create.change.pending) })
      end

      # Review and save, and the field drawer's saves, build their change set
      # inside ChangeSet#apply!, after it locked the set's row: a save beside
      # it then builds on what the other stored. With no hook, and with a
      # three-parameter hook where it asks nothing of the change set, that
      # stays so.
      {
        nil => %w[permission_sets#apply resources#apply resource_fields#update resource_fields#apply_recommendation],
        three: %w[resource_fields#update resource_fields#apply_recommendation]
      }.each do |kind, sites|
        sites.each do |site|
          test "#{site}, #{kind ? 'a three-parameter hook' : 'no hook'}: the change set is built inside its save, after the lock" do
            verb, path, params, = CASES.fetch(site)
            hook = ->(_controller, _action, _record) { true } if kind
            PermissionForge.configuration.admin_change_authorization = hook

            built = built_in_apply { public_send(verb, pf(instance_exec(&path)), params: instance_exec(&params)) }

            assert_response :redirect
            assert_equal [true], built, 'the change set’s rows were read before its save took the lock'
          end
        end
      end

      test 'a value that is not a group id is refused with 422, and a hook with four parameters is not asked' do
        asked = ask_pending

        post pf('/permission_sets'), params: { name: 'Odd', type: 'granting', permission_set_group_id: "#{@group.id}abc" }

        assert_response :unprocessable_entity
        assert_empty asked, 'nothing is saved, so nothing is asked'
        assert_not PermissionForge::PermissionSet.exists?(name: 'Odd')
      end

      test 'a set-editor apply asks a four-parameter hook at a constant query cost' do
        warm_up
        costs = [2, 20].map do |size|
          no_hook = apply_switching_off(size, nil)
          with_hook = apply_switching_off(size, ->(_controller, _action, _record, _change) { true })
          with_hook - no_hook
        end

        assert_equal costs.first, costs.last, "the hook's extra queries with 2 rows and with 20: #{costs.inspect}"
      end

      test 'a hook that writes to the pending copy cannot change the save' do
        PermissionForge.configuration.admin_change_authorization = lambda do |_controller, _action, _record, change|
          change.pending&.name = 'Sneaked'
          true
        rescue FrozenError
          true
        end

        post pf("#{instance_exec(&SET)}/review"), params: { pf: { set: { name: 'Wider' } } }
        patch pf("#{instance_exec(&SET)}/apply"), params: { pf: { set: { name: 'Wider' } } }

        assert_equal 'Wider', @set.reload.name
      end

      private

      # A four-parameter hook that answers yes (no to the actions listed)
      # and records every question.
      def ask_pending(*refused)
        asked = []
        locks = @locks
        PermissionForge.configuration.admin_change_authorization = lambda { |_controller, action, record, change|
          asked << Asked.new(action: action, record: record, change: change, locks: locks.size,
                             in_transaction: !PermissionForge::OpenTransaction.current.nil?)
          !refused.include?(action)
        }
        asked
      end

      def assert_asked_on_a_page(asked)
        assert(asked.none? { |question| question.change.locked? }, 'a page says it was asked without a lock')
        assert(asked.none?(&:in_transaction))
        assert_empty @locks
      end

      def assert_asked_in_the_save(site, asked)
        asked.each { |question| assert_question_in_the_save(site, question) }
        assert_equal 1, asked.map { |question| question.change.changes.object_id }.uniq.size, 'one list for the save'
      end

      def assert_question_in_the_save(site, question)
        change = question.change
        assert_kind_of PermissionForge::PendingChange, change
        assert change.locked?, 'the change says it was asked under the lock'
        assert question.in_transaction, 'asked inside the save’s transaction'
        assert question.locks.positive?, 'after the lock' unless NOTHING_STORED.include?(site)
        assert question.record.equal?(change.record), 'the change holds the record the hook is handed'
      end

      def assert_stored_as_shown(site, base, asked, before, after)
        asked.each { |question| assert_pending_stored(question) }
        changes = asked.first.change.changes
        return assert_empty(changes, 'a deletion lists no change') if base == :destroy

        assert_equal stored_diffs(before, after).sort, listed_stored(changes).sort, 'the values that differ, exactly'
        assert_new_rows_listed(site, changes, before, after)
      end

      def assert_pending_stored(question)
        return assert_deleted(question.record) if question.action == :destroy

        pending = question.change.pending
        assert_equal kept(stored_row_of(pending)), kept(pending), question.action.to_s
      end

      def assert_deleted(record) = assert_not(record.class.exists?(record.id), 'deleted')

      # The row a pending copy became: the newest of its class for a new one.
      def stored_row_of(pending) = pending.new_record? ? pending.class.order(:id).last : pending.class.find(pending.id)

      def kept(record) = record.attributes.except(*SAVE_ASSIGNED)

      # [model, id, attribute, from, to] for every value of a row that was
      # there before and after and changed.
      def stored_diffs(before, after)
        before.flat_map do |name, was|
          now = after.fetch(name).index_by { |attrs| attrs['id'] }
          was.flat_map do |attrs|
            later = now[attrs['id']]
            next [] unless later

            attrs.except(*SAVE_ASSIGNED).filter_map do |attribute, from|
              [name, attrs['id'], attribute, from, later[attribute]] unless later[attribute] == from
            end
          end
        end
      end

      def listed_stored(changes)
        changes.filter_map do |entry|
          next if entry.record.new_record?

          [entry.record.class.name.demodulize, entry.record.id, entry.attribute, entry.from, entry.to]
        end
      end

      # Every new row a save lists is stored with the listed values; a save
      # that makes no rows of its own lists every new row.
      def assert_new_rows_listed(site, changes, before, after)
        made = made_rows(before, after)
        listed = listed_new_rows(changes)

        assert_empty listed - made, 'a listed new row is stored with what was listed'
        assert_empty made - listed, 'every new row is listed' unless GENERATED.include?(site)
      end

      # [model, values] of every row the request made.
      def made_rows(before, after)
        after.flat_map do |name, list|
          known = before.fetch(name).map { |attrs| attrs['id'] }
          list.reject { |attrs| known.include?(attrs['id']) }.map { |attrs| [name, attrs.except(*SAVE_ASSIGNED).compact] }
        end
      end

      # [model, values] of every new row the changes list.
      def listed_new_rows(changes)
        changes.select { |entry| entry.record.new_record? }.group_by(&:record).map do |record, entries|
          [record.class.name.demodulize, entries.to_h { |entry| [entry.attribute, entry.to] }]
        end
      end

      # Runs `change` once, just before the save takes its first lock: what
      # another request stored between this request's first read and its lock.
      def between(change)
        original = PermissionForge::Admin::ChangeSave.instance_method(:lock)
        done = false
        replace_method(PermissionForge::Admin::ChangeSave, :lock) do |requests|
          change.call unless done
          done = true
          original.bind_call(self, requests)
        end
        yield
      ensure
        replace_method(PermissionForge::Admin::ChangeSave, :lock, original) if original
      end

      def listed(change) = change.changes.map { |entry| [entry.attribute, entry.from, entry.to] }

      # For each change set the block builds: whether ChangeSet#apply! was
      # running when it read its rows.
      def built_in_apply
        built = []
        model = PermissionForge::Admin::ChangeSet
        apply = model.instance_method(:apply!)
        changes = model.instance_method(:changes)
        replace_method(model, :apply!) do
          @built_in_apply = true
          apply.bind_call(self)
        ensure
          @built_in_apply = false
        end
        replace_method(model, :changes) do
          built << (@built_in_apply == true) unless @changes
          changes.bind_call(self)
        end
        yield
        built
      ensure
        replace_method(model, :apply!, apply)
        replace_method(model, :changes, changes)
      end

      def apply_switching_off(size, hook)
        PermissionForge.configuration.admin_change_authorization = hook
        set, fields = set_with_fields(size, "Switch #{size} #{hook ? 'with' : 'without'}")
        count = count_queries do
          patch pf("/permission_sets/#{set.id}/apply"), params: { pf: { fields: fields.to_h { |f| [f.id, { is_active: '0' }] } } }
        end

        assert_equal [false], fields.map { |f| f.reload.is_active }.uniq
        count
      end

      # A set with one resource of `size` active field rows.
      def set_with_fields(size, name)
        set = create_permission_set(name: name)
        resource = create_resource(permission_set: set, name: 'Customer', read_access: true)
        [set, Array.new(size) { |i| create_resource_field(resource: resource, name: "column_#{i}", read_access: true) }]
      end

      # The statements the block runs, not counting schema reads and the
      # query cache's answers.
      def count_queries(&)
        count = 0
        counter = ->(*, payload) { count += 1 unless payload[:name] == 'SCHEMA' || payload[:cached] }
        ActiveSupport::Notifications.subscribed(counter, 'sql.active_record', &)
        count
      end

      # The first request after the setup's rows also brings masking up to
      # date (one query): a test that counts queries makes one request first.
      def warm_up
        patch pf("/permission_sets/#{create_permission_set(name: 'Warm-up').id}/switch_mode")
      end

      def assert_no_queries_in
        result = nil
        queries = []
        watch = ->(*, payload) { queries << payload[:sql] unless payload[:name] == 'SCHEMA' }
        ActiveSupport::Notifications.subscribed(watch, 'sql.active_record') { result = yield }

        assert_empty queries
        result
      end

      # The tables a refused request reads after a three-parameter hook that
      # refuses every action answered and before the refusal event is
      # written.
      def reads_after_refusal(&)
        sql = []
        answered = nil
        PermissionForge.configuration.admin_change_authorization = lambda { |_controller, _action, _record|
          answered = sql.size
          false
        }
        watch = ->(*, payload) { sql << payload[:sql] unless payload[:name] == 'SCHEMA' || payload[:cached] }
        ActiveSupport::Notifications.subscribed(watch, 'sql.active_record', &)

        assert answered, 'the hook was asked'
        tables_read(sql[answered...refusal_written_at(sql)])
      end

      # MySQL quotes table names with backticks, PostgreSQL and SQLite with
      # double quotes.
      def refusal_written_at(sql)
        sql.index { |statement| statement.match?(/\AINSERT INTO [`"]?#{PermissionForge::AuditEvent.table_name}\b/) }.tap do |at|
          assert at, 'the refusal was recorded'
        end
      end

      def tables_read(sql) = sql.grep(/\ASELECT/i).map { |statement| statement[/\ASELECT .*? FROM [`"]?(\w+)/, 1] }

      # What a refusal event reads that the request has not loaded: the event
      # of a stored rule names its set.
      def refusal_reads(site)
        STORED_RULE_SITES.include?(site) ? [PermissionForge::PermissionSet.table_name] : []
      end

      def rows
        MODELS.to_h do |name|
          [name, "PermissionForge::#{name}".constantize.unscoped.order(:id).map(&:attributes)]
        end
      end
    end

    # Every test of ChangeAuthorizationTest again, with a hook that declares a
    # fourth parameter: the same questions, in the same order, with the same
    # answers, and a refusal changes nothing.
    class ChangeAuthorizationFourParametersTest < ChangeAuthorizationTest
      # Not run here, each for its reason, and covered above:
      # - a posted value that fails before the save is refused before such a
      #   hook is asked ('… a hook with four parameters is not asked');
      # - such a hook reads its rows again under the lock, so its queries are
      #   its own ('… at a constant query cost').
      undef_method :'test_a_group_value_that_is_not_a_group_id_is_refused_with_422_and_asks_no_:add_set'
      undef_method :'test_a_set-editor_apply_switching_20_field_rows_off_asks_the_hook_at_a_constant_query_cost'

      private

      def refuse(*refused)
        calls = @calls
        PermissionForge.configuration.admin_change_authorization = lambda { |_controller, action, record, change|
          raise ArgumentError, 'no pending change' unless change.is_a?(PermissionForge::PendingChange)

          calls << [action, record]
          !refused.include?(action)
        }
      end
    end
  end
end
