# frozen_string_literal: true

require 'test_helper'
require_relative 'definitions_fixture'
require_relative '../tenancy/tenancy_test_helper'

module PermissionForge
  module Definitions
    class ImportTest < ActiveSupport::TestCase
      include DefinitionsFixture
      include PermissionForge::Tenancy::TenancyTestHelper

      NEW = {
        group: 'a1000000-0000-4000-8000-000000000001', set: 'b1000000-0000-4000-8000-000000000001',
        resource: 'c1000000-0000-4000-8000-000000000001', field: 'd1000000-0000-4000-8000-000000000001',
        action: 'e1000000-0000-4000-8000-000000000001', rule: 'f1000000-0000-4000-8000-000000000001',
        custom_permission: '91000000-0000-4000-8000-000000000001'
      }.freeze
      MODELS = { group: PermissionSetGroup, set: PermissionSet, resource: Resource, field: ResourceField,
                 action: ResourceAction, rule: PermissionSetRule, custom_permission: PermissionSetCustomPermission }.freeze

      setup do
        build_definitions
        @document = Definitions.export
      end

      test 'export, import into an empty tenant, export again gives the same bytes' do
        file = @document.to_json
        remove_every_definition

        result = Definitions.import(file)

        assert result.applied?
        assert_equal file, Definitions.export.to_json
        assert_equal({ added: 1, changed: 0, removed: 0 }, result.counts[:group])
        assert_equal({ added: 2, changed: 0, removed: 0 }, result.counts[:custom_permission])
      end

      test 'an import applies exactly its dry run' do
        random = Random.new(47_052)
        12.times do |round|
          in_savepoint do
            document = changed_document(@document) { |definitions| mutate(definitions, random, round) }
            plan = Definitions.import(document, dry_run: true).plan
            mark = AuditEvent.unscoped.maximum(:id).to_i

            Definitions.import(document)

            written = AuditEvent.unscoped.where('id > ?', mark).where.not(record_uuid: nil).pluck(:event, :record_uuid)
            expected = plan.entries.filter_map do |entry|
              verb = { added: 'created', changed: 'updated', removed: 'destroyed' }[entry.status]
              ["#{EVENT_PREFIX.fetch(entry.kind)}.#{verb}", entry.uuid] if verb
            end
            assert_equal expected.sort, written.sort, "round #{round}"
            plan.removed.each { |entry| assert_not MODELS.fetch(entry.kind).exists?(uuid: entry.uuid), "round #{round}" }
            plan.absent.each { |entry| assert MODELS.fetch(entry.kind).exists?(uuid: entry.uuid), "round #{round}" }
            again = Definitions.plan(document)
            assert_equal %i[unchanged absent].to_set, again.entries.to_set(&:status) | %i[unchanged absent].to_set, "round #{round}"
            assert_empty again.entries.select { |entry| %i[added changed removed conflict].include?(entry.status) }, "round #{round}"
            assert_equal document.to_json, Definitions.export(sets: document.sets.map { |set| set['uuid'] }).to_json, "round #{round}"
          end
        end
      end

      test 'a second import writes nothing: no row, no event, no cache work' do
        document = changed_document(@document) { |definitions| definitions['sets'] << file_set(NEW[:set], 'Partners') }
        Definitions.import(document)
        before = row_counts
        audit = AuditEvent.unscoped.count
        writes = []
        statements = []
        subscriber = ->(*, payload) { statements << payload[:sql] if payload[:sql].match?(/\A\s*(INSERT|UPDATE|DELETE)\b/i) }

        result = watching_cache_writes(writes) do
          ActiveSupport::Notifications.subscribed(subscriber, 'sql.active_record') { Definitions.import(document) }
        end

        assert_not result.applied?
        assert_empty statements
        assert_empty writes
        assert_equal before, row_counts
        assert_equal audit, AuditEvent.unscoped.count
        assert_equal false, result.cache.work
      end

      test 'the dry run writes nothing' do
        document = changed_document(@document) do |definitions|
          definitions['sets'] << file_set(NEW[:set], 'Partners')
          resource_in(definitions, UUIDS[:customer])['fields'].clear
        end
        before = row_counts
        audit = AuditEvent.unscoped.count
        version = PermissionForge.permissions_cache_version
        writes = []

        result = watching_cache_writes(writes) { Definitions.import(document, dry_run: true) }

        assert_not result.applied?
        assert_equal 1, result.counts[:set][:added]
        assert_equal 2, result.counts[:field][:removed]
        assert_equal false, result.cache.work
        assert_empty writes
        assert_equal before, row_counts
        assert_equal audit, AuditEvent.unscoped.count
        assert_equal version, PermissionForge.permissions_cache_version
      end

      test 'under a set the file holds, a row the file does not hold is removed; a set or group the file does not hold is ' \
           'untouched; no set or group is deleted' do
        document = changed_document(@document) do |definitions|
          definitions['groups'].clear
          definitions['sets'].reject! { |set| set['uuid'] == UUIDS[:lockdown] }
          sales = set_in(definitions, UUIDS[:sales])
          sales['group_uuid'] = nil
          sales['resources'].reject! { |resource| resource['uuid'] == UUIDS[:customer] }
          sales['custom_permissions'].clear
        end
        plan = Definitions.import(document, dry_run: true).plan

        assert_equal([[:group, UUIDS[:group]], [:set, UUIDS[:lockdown]]], plan.absent.map { |entry| [entry.kind, entry.uuid] })
        Definitions.import(document)

        assert PermissionSet.exists?(uuid: UUIDS[:lockdown])
        assert Resource.exists?(uuid: UUIDS[:muted_customer])
        assert PermissionSetCustomPermission.exists?(uuid: UUIDS[:lockdown_key])
        assert PermissionSetGroup.exists?(uuid: UUIDS[:group])
        assert Resource.exists?(uuid: UUIDS[:supplier])
        assert_nil PermissionSet.find_by!(uuid: UUIDS[:sales]).permission_set_group_id
        %i[customer name_field email_field export_action own_rule sales_key].each do |name|
          assert_not [Resource, ResourceField, ResourceAction, PermissionSetRule, PermissionSetCustomPermission]
            .any? { |model| model.exists?(uuid: UUIDS[name]) }, name
        end
      end

      test 'a set or group the file does not hold is never deleted, even when the file holds nothing' do
        document = Document.new('groups' => [], 'sets' => [])

        result = Definitions.import(document)

        assert_not result.applied?
        assert_equal 2, PermissionSet.count
        assert_equal 1, PermissionSetGroup.count
      end

      test 'the dry run names every removal, also the rows under a Resource it removes' do
        document = changed_document(@document) do |definitions|
          set_in(definitions, UUIDS[:sales])['resources'].reject! { |resource| resource['uuid'] == UUIDS[:customer] }
        end

        plan = Definitions.import(document, dry_run: true).plan

        assert_equal UUIDS.values_at(:customer, :name_field, :email_field, :export_action, :own_rule).sort,
                     plan.removed.map(&:uuid).sort
        assert_equal %i[resource field field action rule], plan.removed.map(&:kind)
        assert_equal({ added: 0, changed: 0, unchanged: 7, absent: 0, removed: 5, conflict: 0 }, plan.counts)
      end

      test 'who holds a set and who belongs to a group is never touched' do
        user = create_user
        sales = PermissionSet.find_by!(uuid: UUIDS[:sales])
        group = PermissionSetGroup.find_by!(uuid: UUIDS[:group])
        assignment = create_permission_set_user(user: user, permission_set: sales)
        membership = PermissionSetGroupUser.create!(user: user, permission_set_group: group)
        document = changed_document(@document) do |definitions|
          set_in(definitions, UUIDS[:sales])['description'] = 'Changed'
          definitions['groups'].first['description'] = 'Changed too'
        end

        Definitions.import(document)

        assert_equal assignment.reload.attributes, PermissionSetUser.find(assignment.id).attributes
        assert PermissionSetUser.exists?(assignment.id)
        assert PermissionSetGroupUser.exists?(membership.id)
        assert_empty AuditEvent.unscoped.where(event: %w[assignment.granted assignment.changed assignment.revoked
                                                         group_membership.added group_membership.changed group_membership.removed])
                               .where('id > ?', membership_event_id(membership))
      end

      test 'a row that exists under another parent is refused, never moved' do
        document = changed_document(@document) do |definitions|
          fields = resource_in(definitions, UUIDS[:customer])['fields']
          resource_in(definitions, UUIDS[:supplier])['fields'] << fields.delete(fields.find { |field| field['uuid'] == UUIDS[:email_field] })
          set_in(definitions, UUIDS[:sales])['description'] = 'Changed'
        end
        before = row_counts

        error = assert_raises(ImportRefused) { Definitions.import(document) }

        assert_equal :conflict, error.code
        assert_equal [:field, UUIDS[:email_field]], [error.kind, error.uuid]
        assert_match UUIDS[:email_field], error.message
        assert_equal before, row_counts
        assert_equal 'Sales reps', PermissionSet.find_by!(uuid: UUIDS[:sales]).description
      end

      test 'all or nothing' do
        document = changed_document(@document) do |definitions|
          definitions['groups'].first['description'] = 'Changed'
          set_in(definitions, UUIDS[:sales])['description'] = 'Changed'
          resource_in(definitions, UUIDS[:customer])['description'] = 'Changed'
          resource_in(definitions, UUIDS[:customer])['actions'].clear
          definitions['sets'] << file_set(NEW[:set], 'Partners')
        end
        stored = stored_definitions
        audit = AuditEvent.unscoped.count
        saves = 0
        original = ActiveRecord::Base.instance_method(:save!)
        replace_method(ActiveRecord::Base, :save!) do |*args, **options, &block|
          counted = MODELS.value?(self.class)
          raise ActiveRecord::StatementInvalid, 'the third save fails' if counted && (saves += 1) == 3

          original.bind_call(self, *args, **options, &block)
        end
        calls = recording_invalidations { assert_raises(ActiveRecord::StatementInvalid) { Definitions.import(document) } }

        assert_equal 3, saves
        assert_equal stored, stored_definitions
        assert_equal audit, AuditEvent.unscoped.count
        assert_empty calls
      ensure
        replace_method(ActiveRecord::Base, :save!, original) if original
      end

      test 'an import stores nothing the models refuse' do
        PermissionForge.configuration.rule_secret_column_patterns = [/\Aemail\z/]
        create_permission_set(name: 'Taken')
        cases = {
          'an unknown operator' => [:rule, lambda { |definitions|
            resource_in(definitions, UUIDS[:customer])['rules'] << file_rule(NEW[:rule], operator: 'no_such_operator')
          }],
          'a rule on a secret column' => [:rule, lambda { |definitions|
            resource_in(definitions, UUIDS[:customer])['rules'] << file_rule(NEW[:rule], field_name: 'email', field_value: 'x')
          }],
          'a value its column cannot hold' => [:rule, lambda { |definitions|
            resource_in(definitions, UUIDS[:customer])['rules'] << file_rule(NEW[:rule], field_value: 'not a number')
          }],
          'a set name taken under another uuid' => [:set, ->(definitions) { definitions['sets'] << file_set(NEW[:set], 'taken') }],
          'a custom permission key nobody declares' => [:custom_permission, lambda { |definitions|
            set_in(definitions, UUIDS[:sales])['custom_permissions'] << file_custom_permission(NEW[:custom_permission], 'reports.nobody.view')
          }],
          'an hour no set can hold' => [:set, ->(definitions) { set_in(definitions, UUIDS[:lockdown])['allowed_hours_start'] = 99 }]
        }
        cases.each do |name, (kind, change)|
          document = changed_document(@document) do |definitions|
            set_in(definitions, UUIDS[:sales])['description'] = 'Changed first'
            change.call(definitions)
          end
          before = row_counts
          audit = AuditEvent.unscoped.count

          error = assert_raises(ImportRefused, name) { Definitions.import(document) }

          assert_equal [:invalid, kind], [error.code, error.kind], name
          assert_match error.uuid, error.message, name
          assert_not_empty error.errors, name
          assert_equal before, row_counts, name
          assert_equal audit, AuditEvent.unscoped.count, name
          assert_equal 'Sales reps', PermissionSet.find_by!(uuid: UUIDS[:sales]).description, name
        end
      end

      test 'a name freed by a removal or a rename in the same file can be taken' do
        document = changed_document(@document) do |definitions|
          customer = resource_in(definitions, UUIDS[:customer])
          name, email = customer['fields'].partition { |field| field['uuid'] == UUIDS[:name_field] }.map(&:first)
          name['name'] = 'domain'
          email['name'] = 'name'
          customer['actions'].clear
          customer['actions'] << file_action(NEW[:action], 'export')
        end

        Definitions.import(document)

        assert_equal 'domain', ResourceField.find_by!(uuid: UUIDS[:name_field]).name
        assert_equal 'name', ResourceField.find_by!(uuid: UUIDS[:email_field]).name
        assert_equal NEW[:action], ResourceAction.find_by!(name: 'export').uuid
      end

      test 'a row that takes the name a later row of the file gives up is saved after it' do
        document = changed_document(@document) do |definitions|
          fields = resource_in(definitions, UUIDS[:customer])['fields']
          fields.find { |field| field['uuid'] == UUIDS[:name_field] }['name'] = 'email'  # first by uuid: takes the name
          fields.find { |field| field['uuid'] == UUIDS[:email_field] }['name'] = 'phone' # second by uuid: gives it up
        end

        Definitions.import(document)

        assert_equal 'email', ResourceField.find_by!(uuid: UUIDS[:name_field]).name
        assert_equal 'phone', ResourceField.find_by!(uuid: UUIDS[:email_field]).name
      end

      test 'a chain of renames is saved from its free end, whatever the order of the file' do
        names = %w[a b c d e f]
        actions = names.each_with_index.map { |name, index| file_action(format('e1000000-0000-4000-8000-%012d', index), name) }
        document = Document.new('groups' => [],
                                'sets' => [file_set(NEW[:set], 'Chain', resources: [file_resource(NEW[:resource], 'Supplier', actions: actions)])])
        Definitions.import(document)
        renamed = changed_document(document) do |definitions|
          # each takes the next one's name, the last a free one: a <- b <- ... <- f <- g
          resource_in(definitions, NEW[:resource])['actions'].each_with_index { |action, index| action['name'] = names[index + 1] || 'g' }
        end

        Definitions.import(renamed)

        assert_equal names.drop(1) + ['g'], ResourceAction.where(resource: Resource.find_by!(uuid: NEW[:resource])).order(:uuid).pluck(:name)
      end

      test 'a value the model stores in another form plans as unchanged once stored: the second import writes nothing' do
        file = changed_file(@document) do |hash|
          set = hash['definitions']['sets'].find { |row| row['uuid'] == UUIDS[:lockdown] }
          set['allowed_ips'] = '10.0.0.0/8, 192.168.1.0/24'
          resource = hash['definitions']['sets'].flat_map { |row| row['resources'] }.find { |row| row['uuid'] == UUIDS[:customer] }
          resource['label'] = ''
        end
        create_permission_set_user(user: create_user, permission_set: PermissionSet.find_by!(uuid: UUIDS[:lockdown]))
        assert Definitions.import(file).applied?
        assert_equal '10.0.0.0/8,192.168.1.0/24', PermissionSet.find_by!(uuid: UUIDS[:lockdown]).allowed_ips
        assert_nil Resource.find_by!(uuid: UUIDS[:customer]).label
        mark = AuditEvent.unscoped.maximum(:id).to_i
        writes = []

        second = watching_cache_writes(writes) { Definitions.import(file) }

        assert_not second.applied?
        assert_not second.plan.changes?, second.plan.changed.map { |entry| [entry.kind, entry.changes] }.inspect
        assert_not Definitions.import(file, dry_run: true).plan.changes?
        assert_empty AuditEvent.unscoped.where('id > ?', mark)
        assert_empty writes
      end

      test 'a changed value is planned as the model stores it' do
        file = changed_file(@document) do |hash|
          hash['definitions']['sets'].find { |row| row['uuid'] == UUIDS[:lockdown] }['allowed_ips'] = '10.0.0.0/8, 192.168.1.0/24'
        end

        entry = Definitions.import(file, dry_run: true).plan.changed.find { |candidate| candidate.uuid == UUIDS[:lockdown] }

        assert_equal '10.0.0.0/8,192.168.1.0/24', entry.changes['allowed_ips'].last
      end

      test 'a row removed by another change between the plan and the write refuses the import as concurrent' do
        document = changed_document(@document) do |definitions|
          resource_in(definitions, UUIDS[:customer])['fields'].find { |field| field['uuid'] == UUIDS[:name_field] }['label'] = 'X'
        end
        victim = ResourceField.find_by!(uuid: UUIDS[:name_field])
        records = StoredRows.instance_method(:records)
        replace_method(StoredRows, :records) do |kind, ids, **options|
          victim.destroy! if kind.name == :field && !victim.destroyed?
          records.bind_call(self, kind, ids, **options)
        end

        error = assert_raises(ImportRefused) { in_savepoint { Definitions.import(document) } }

        assert_equal [:concurrent, :field, UUIDS[:name_field]], [error.code, error.kind, error.uuid]
      ensure
        replace_method(StoredRows, :records, records) if records
      end

      test 'with the query cache on, an import after an export in the same request plans from the rows under its locks' do
        PermissionSet.cache do
          Definitions.export
          written_elsewhere("UPDATE #{ResourceField.quoted_table_name} SET label = 'Changed elsewhere' WHERE uuid = '#{UUIDS[:name_field]}'")
          Definitions.import(@document)
        end

        assert_equal('Name', ResourceField.uncached { ResourceField.find_by!(uuid: UUIDS[:name_field]).label })
      end

      test 'with the query cache on, an import after a dry run in the same request plans from the rows under its locks' do
        PermissionSet.cache do
          Definitions.import(@document, dry_run: true)
          written_elsewhere("UPDATE #{ResourceField.quoted_table_name} SET label = 'Changed elsewhere' WHERE uuid = '#{UUIDS[:name_field]}'")
          Definitions.import(@document)
        end

        assert_equal('Name', ResourceField.uncached { ResourceField.find_by!(uuid: UUIDS[:name_field]).label })
      end

      test 'with the query cache on, every import sends its tenant lock' do
        skip 'PostgreSQL takes an advisory lock' unless ActiveRecord::Base.connection.adapter_name == 'PostgreSQL'
        seen = []
        subscriber = ->(*, payload) { seen << (payload[:cached] ? :from_the_cache : :sent) if payload[:sql].include?('pg_advisory_xact_lock') }

        PermissionSet.cache do
          ActiveSupport::Notifications.subscribed(subscriber, 'sql.active_record') { 2.times { Definitions.import(@document) } }
        end

        assert_equal %i[sent sent], seen
      end

      # A connection that sends the named-lock statements as a comment of
      # SELECT 1: what the query cache does with them, without MySQL.
      class NamedLockStandIn < SimpleDelegator
        def select_value(sql, *rest)
          __getobj__.select_value("SELECT 1 /* #{sql.delete('*/')} */", *rest)
        end
      end

      test 'the named lock of two imports inside one host transaction with the query cache on is released as often as taken' do
        seen = Hash.new { |hash, key| hash[key] = [] }
        subscriber = lambda do |*, payload|
          statement = payload[:sql][/GET_LOCK|RELEASE_LOCK/]
          seen[statement] << (payload[:cached] ? :from_the_cache : :sent) if statement
        end
        name = ImportLock.name_for(DEFAULT_TEST_ACCOUNT.id)

        ActiveSupport::Notifications.subscribed(subscriber, 'sql.active_record') do
          PermissionSet.cache do
            PermissionSet.transaction do # the host's
              2.times do # as Importer#call takes it: uncached, in a transaction of its own
                PermissionSet.uncached do
                  PermissionSet.transaction(requires_new: true) do
                    PermissionSet.connection_pool.with_connection { |connection| ImportLock.take_named(NamedLockStandIn.new(connection), name) }
                  end
                end
              end
            end
          end
        end

        assert_equal %i[sent sent], seen['GET_LOCK']
        assert_equal %i[sent sent], seen['RELEASE_LOCK']
      end

      test 'an error raised after the commit is not answered as nothing written' do
        document = changed_document(@document) { |definitions| set_in(definitions, UUIDS[:sales])['description'] = 'Changed' }
        PermissionSet.define_method(:raise_after_commit) { raise ActiveRecord::Deadlocked, 'from a callback after the commit' }
        PermissionSet.set_callback(:commit, :after, :raise_after_commit)

        error = assert_raises(StandardError) { Definitions.import(document) }

        assert_not_kind_of ImportRefused, error
        assert_equal 'Changed', PermissionSet.find_by!(uuid: UUIDS[:sales]).description
      ensure
        PermissionSet.skip_callback(:commit, :after, :raise_after_commit)
        PermissionSet.send(:remove_method, :raise_after_commit)
      end

      test 'a deadlock or a lock wait that runs out refuses the import as concurrent, and nothing is written' do
        document = changed_document(@document) { |definitions| set_in(definitions, UUIDS[:sales])['description'] = 'Changed' }
        call = ImportWriter.instance_method(:call)
        [ActiveRecord::Deadlocked, ActiveRecord::LockWaitTimeout].each do |failure|
          before = row_counts
          replace_method(ImportWriter, :call) do
            call.bind_call(self)
            raise failure, 'from the database'
          end

          error = assert_raises(ImportRefused) { Definitions.import(document) }

          assert_equal [:concurrent, nil, nil], [error.code, error.kind, error.uuid]
          assert_equal before, row_counts
        end
      ensure
        replace_method(ImportWriter, :call, call) if call
      end

      test 'a field the import shows in the clear again is not acknowledged' do
        field = ResourceField.find_by!(uuid: UUIDS[:email_field])
        field.update!(sensitive_acknowledged_at: Time.current)
        document = changed_document(@document) do |definitions|
          email = resource_in(definitions, UUIDS[:customer])['fields'].find { |row| row['uuid'] == UUIDS[:email_field] }
          email['mask_access'] = false
          definitions['sets'] << file_set(NEW[:set], 'Partners', resources: [file_resource(NEW[:resource], 'Customer',
                                                                                           fields: [file_field(NEW[:field], 'email')])])
        end

        Definitions.import(document)

        assert_nil field.reload.sensitive_acknowledged_at
        assert_nil ResourceField.find_by!(uuid: NEW[:field]).sensitive_acknowledged_at
      end

      test 'a changed field that stays masked keeps its acknowledgement' do
        field = ResourceField.find_by!(uuid: UUIDS[:email_field])
        acknowledged = Time.current.floor(6)
        field.update!(sensitive_acknowledged_at: acknowledged)
        document = changed_document(@document) do |definitions|
          resource_in(definitions, UUIDS[:customer])['fields'].find { |row| row['uuid'] == UUIDS[:email_field] }['label'] = 'Mail'
        end

        Definitions.import(document)

        assert_equal acknowledged, field.reload.sensitive_acknowledged_at
      end

      test 'every row change writes the event the admin screens write, under one correlation id, with the actor and the ' \
           'reason; one summary event holds counts and the checksum and no value' do
        document = changed_document(@document) do |definitions|
          set_in(definitions, UUIDS[:sales])['description'] = 'A secret description'
          resource_in(definitions, UUIDS[:customer])['actions'].clear
          definitions['sets'] << file_set(NEW[:set], 'Partners')
        end
        mark = AuditEvent.unscoped.maximum(:id).to_i

        Definitions.import(document, actor: 'deploy pipeline', reason: 'promote the reviewed access model')

        events = AuditEvent.unscoped.where('id > ?', mark).order(:id).to_a
        assert_equal %w[definitions.imported permission_set.created permission_set.updated resource_action.destroyed],
                     events.map(&:event).sort
        assert_equal 1, events.map(&:correlation_id).uniq.size
        assert(events.all? { |event| event.actor_label == 'deploy pipeline' && event.actor_type == 'system' }, events.map(&:attributes).inspect)
        assert(events.all? { |event| event.reason == 'promote the reviewed access model' })
        summary = events.find { |event| event.event == 'definitions.imported' }
        assert_equal document.checksum, summary.data['checksum']
        assert_equal({ 'added' => 1, 'changed' => 1, 'removed' => 0 }, summary.data['counts']['set'])
        assert_equal({ 'added' => 0, 'changed' => 0, 'removed' => 1 }, summary.data['counts']['action'])
        assert_not_includes summary.data.to_json, 'A secret description'
        assert_not_includes summary.data.to_json, 'Partners'
        assert_equal 'system', summary.category
      end

      test 'with audit_change_failure_strategy :raise, an event that cannot be written rolls the import back' do
        PermissionForge.configuration.audit_change_failure_strategy = :raise
        document = changed_document(@document) { |definitions| set_in(definitions, UUIDS[:sales])['description'] = 'Changed' }
        stored = stored_definitions
        original = Audit.method(:record)
        replace_singleton_method(Audit, :record) do |event, **payload|
          raise Audit::EventNotRecordedError, 'the audit table refused the row' if event == 'definitions.imported'

          original.call(event, **payload)
        end

        assert_raises(Audit::EventNotRecordedError) { Definitions.import(document) }

        assert_equal stored, stored_definitions
      ensure
        replace_singleton_method(Audit, :record, original) if original
      end

      test 'the holders of every changed set lose their cached permissions once, after the commit, and the result carries one outcome' do
        sales_holder = create_user(name: 'Sales holder')
        lockdown_holder = create_user(name: 'Lockdown holder')
        bystander = create_user(name: 'Bystander')
        create_permission_set_user(user: sales_holder, permission_set: PermissionSet.find_by!(uuid: UUIDS[:sales]))
        create_permission_set_user(user: lockdown_holder, permission_set: PermissionSet.find_by!(uuid: UUIDS[:lockdown]))
        create_permission_set_user(user: bystander, permission_set: create_permission_set(name: 'Elsewhere'))
        document = changed_document(@document) do |definitions|
          sales = set_in(definitions, UUIDS[:sales])
          sales['description'] = 'Changed'
          resource_in(definitions, UUIDS[:customer])['description'] = 'Changed'
          resource_in(definitions, UUIDS[:customer])['actions'].clear
          resource_in(definitions, UUIDS[:supplier])['fields'] << file_field(NEW[:field], 'name')
        end
        calls = recording_invalidations { @result = Definitions.import(document) }

        assert_equal([[sales_holder.id, false]], calls.map { |call| [call.first, call.last] })
        assert @result.cache.work
        assert_equal true, @result.cache.confirmed
      end

      test 'inside a host transaction the outcome reads as deferred' do
        holder = create_user(name: 'Holder')
        create_permission_set_user(user: holder, permission_set: PermissionSet.find_by!(uuid: UUIDS[:sales]))
        document = changed_document(@document) { |definitions| set_in(definitions, UUIDS[:sales])['description'] = 'Changed' }
        result = nil

        calls = recording_invalidations do
          ActiveRecord::Base.transaction do
            result = Definitions.import(document)
            assert_nil result.cache.confirmed
          end
        end

        assert_equal [holder.id], calls.map(&:first)
        assert result.applied?
      end

      test 'an unknown format_version is refused before anything is read' do
        file = changed_file(@document) { |root| root['format_version'] = 2 }
        statements = []
        subscriber = ->(*, payload) { statements << payload[:sql] }

        error = ActiveSupport::Notifications.subscribed(subscriber, 'sql.active_record') do
          assert_raises(InvalidDocument) { Definitions.import(file) }
        end

        assert_equal :unknown_format_version, error.code
        assert_empty statements
      end

      test 'a file whose checksum does not match is refused, and nothing is written' do
        file = changed_file(@document, checksum: false) { |root| root['definitions']['sets'].first['description'] = 'Changed' }
        before = row_counts

        error = assert_raises(InvalidDocument) { Definitions.import(file) }

        assert_equal :checksum_mismatch, error.code
        assert_equal before, row_counts
      end

      test 'dry_run takes true or false only' do
        [nil, 'true', 1, 'false', :yes].each do |value|
          assert_raises(ArgumentError, value.inspect) { Definitions.import(@document, dry_run: value) }
        end
      end

      test 'import takes a Document or a String' do
        assert_raises(ArgumentError) { Definitions.import(@document.to_h) }
        assert_raises(ArgumentError) { Definitions.import(nil) }
      end

      test 'a reason is a String, and an actor what the other services take: a person, decorated too, an Audit::Actor, a ' \
           'Hash or a label' do
        document = changed_document(@document) { |definitions| set_in(definitions, UUIDS[:sales])['description'] = 'Changed' }
        person = create_user

        assert_raises(ArgumentError) { Definitions.import(document, reason: 7) }
        assert_raises(ArgumentError) { Definitions.import(document, actor: 7) }
        actors = [SimpleDelegator.new(person), { type: 'system', label: 'nightly job' }].map do |actor|
          in_savepoint do
            Definitions.import(document, actor: actor)
            event = AuditEvent.unscoped.where(event: 'definitions.imported').order(:id).last
            [event.actor_type, event.actor_id&.to_s]
          end
        end
        assert_equal [['user', person.id.to_s], ['system', nil]], actors
      end

      test 'on a database without the custom permissions table, the other kinds are imported and the plan says so' do
        document = changed_document(@document) { |definitions| set_in(definitions, UUIDS[:sales])['description'] = 'Changed' }
        original = PermissionSetCustomPermission.method(:table?)
        replace_singleton_method(PermissionSetCustomPermission, :table?) { false }

        result = Definitions.import(document)

        assert_equal [:custom_permission], result.plan.skipped
        assert_equal 'Changed', PermissionSet.find_by!(uuid: UUIDS[:sales]).description
        assert_equal({ added: 0, changed: 0, removed: 0 }, result.counts[:custom_permission])
      ensure
        replace_singleton_method(PermissionSetCustomPermission, :table?, original) if original
      end

      EVENT_PREFIX = { group: 'permission_set_group', set: 'permission_set', resource: 'resource', field: 'resource_field',
                       action: 'resource_action', rule: 'permission_set_rule',
                       custom_permission: 'permission_set_custom_permission' }.freeze

      private

      # A write the connection's query cache does not see, as one another
      # connection committed.
      def written_elsewhere(sql)
        raw = ActiveRecord::Base.connection.raw_connection
        raw.public_send(%i[exec execute query].find { |name| raw.respond_to?(name) }, sql) # pg, sqlite3, trilogy and mysql2
      end

      # Every set and group of the tenant, removed through the models.
      def remove_every_definition
        PermissionSet.find_each(&:destroy!)
        PermissionSetGroup.find_each(&:destroy!)
      end

      # Every stored row of the seven kinds, as plain values.
      def stored_definitions
        MODELS.transform_values { |model| model.unscoped.order(:id).map { |row| row.attributes.except('updated_at') } }
      end

      def membership_event_id(membership)
        AuditEvent.unscoped.where(event: 'group_membership.added', record_id: membership.id.to_s).maximum(:id).to_i
      end

      def recording_invalidations
        calls = []
        User.define_method(:invalidate_permissions) do |tenant_id: nil|
          calls << [id, tenant_id, !PermissionForge::OpenTransaction.current.nil?]
          super(tenant_id: tenant_id)
        end
        yield
        calls
      ensure
        User.send(:remove_method, :invalidate_permissions)
      end

      # One random change of the definitions per call: a column changed, a
      # row dropped or added.
      def mutate(definitions, random, round) # rubocop:disable Metrics/AbcSize -- one line per kind of change, nothing to share
        sales = set_in(definitions, UUIDS[:sales])
        customer = resource_in(definitions, UUIDS[:customer])
        changes = [
          -> { sales['description'] = "Round #{round}" },
          -> { customer['label'] = "Clients #{round}" },
          -> { customer['fields'].delete_at(random.rand(customer['fields'].size)) unless customer['fields'].empty? },
          -> { customer['actions'].clear },
          -> { customer['rules'].first['field_value'] = round.to_s unless customer['rules'].empty? },
          -> { sales['resources'].reject! { |resource| resource['uuid'] == UUIDS[:supplier] } },
          -> { sales['custom_permissions'].clear },
          -> { definitions['groups'].first['is_active'] = round.odd? },
          -> { definitions['sets'] << file_set(NEW[:set], "New #{round}", group_uuid: UUIDS[:group]) },
          -> { customer['fields'] << file_field(NEW[:field], 'domain') },
          -> { set_in(definitions, UUIDS[:lockdown])&.store('allowed_hours_end', 20) },
          -> { definitions['sets'].reject! { |set| set['uuid'] == UUIDS[:lockdown] } }
        ]
        changes.sample(1 + random.rand(4), random: random).each(&:call)
        changes[round].call
      end
    end
  end
end
