# frozen_string_literal: true

require 'test_helper'
require_relative 'definitions_fixture'

module PermissionForge
  module Definitions
    # Two imports, or an import and another write, at the same time on two
    # connections. PostgreSQL and MySQL only: SQLite runs one write
    # transaction at a time and takes no row lock.
    class ImportRaceTest < ActiveSupport::TestCase
      include DefinitionsFixture

      self.use_transactional_tests = false

      TABLES = [AuditEvent, PermissionSetRule, ResourceField, ResourceAction, PermissionSetCustomPermission, PermissionSetUser,
                PermissionSetGroupUser, Resource, PermissionSet, PermissionSetGroup].freeze
      GROUP = 'a4000000-0000-4000-8000-000000000001'
      SET = 'b4000000-0000-4000-8000-000000000001'
      RESOURCE = 'c4000000-0000-4000-8000-000000000001'
      FIELD = 'd4000000-0000-4000-8000-000000000001'

      setup do
        skip 'SQLite runs one write transaction at a time' unless %w[PostgreSQL Mysql2 Trilogy].include?(ActiveRecord::Base.connection.adapter_name)
        @baseline = TABLES.to_h { |model| [model, model.unscoped.maximum(:id) || 0] }
        @accounts = Account.unscoped.maximum(:id) || 0
        @tenant = Account.create!(name: "Race #{SecureRandom.hex(4)}")
        @previous = ActsAsTenant.test_tenant
        ActsAsTenant.test_tenant = @tenant
        @document = document_with(label: 'Name')
      end

      teardown do
        next unless @baseline

        ActsAsTenant.test_tenant = @previous
        TABLES.each { |model| model.unscoped.where(model.arel_table[:id].gt(@baseline.fetch(model))).delete_all }
        Account.unscoped.where(Account.arel_table[:id].gt(@accounts)).delete_all
      end

      test 'two imports of one file into a tenant with no group or set store every record once' do
        outcomes = two_imports_at_once

        assert_equal %i[applied nothing], outcomes.sort, outcomes.inspect
        assert_equal({ group: 1, set: 1, resource: 1, field: 1 }, stored_counts)
        assert Definitions.parse(Definitions.export.to_json)
      end

      test "while an import writes, every set and group of the tenant is locked, and no other tenant's" do
        here = create_permission_set(name: 'Not in the file')
        group = create_permission_set_group(name: 'Not in the file')
        ActsAsTenant.test_tenant = Account.create!(name: "Elsewhere #{SecureRandom.hex(4)}")
        elsewhere = create_permission_set(name: 'Other tenant')
        ActsAsTenant.test_tenant = @tenant
        free = nil
        seen = Concurrent::AtomicBoolean.new(false)
        subscriber = lambda do |*, payload|
          next unless payload[:sql].match?(/\A\s*INSERT/i) && seen.make_true

          free = [here, group, elsewhere].map { |record| Thread.new { free_to_lock?(record) }.value }
        end

        ActiveSupport::Notifications.subscribed(subscriber, 'sql.active_record') { Definitions.import(@document) }

        assert_equal [false, false, true], free
      end

      test 'an import beside the deletion of a set it changes is applied or refused as concurrent, never a raw database error' do
        Definitions.import(@document)
        set = PermissionSet.find_by!(uuid: SET)
        hold = Queue.new
        tenant = @tenant
        deleting = Thread.new do
          ActsAsTenant.test_tenant = tenant
          first = Concurrent::AtomicBoolean.new(true)
          subscriber = ->(*, payload) { hold.pop if Thread.current[:deleter] && payload[:sql].match?(/\A\s*DELETE/i) && first.make_false }
          Thread.current[:deleter] = true
          ActiveSupport::Notifications.subscribed(subscriber, 'sql.active_record') { PermissionSet.find(set.id).destroy! }
          :deleted
        rescue StandardError => e
          e.class.name
        ensure
          ActiveRecord::Base.connection_handler.clear_active_connections!
        end
        sleep 0.01 until hold.num_waiting.positive?
        importing = Thread.new do
          ActsAsTenant.test_tenant = tenant
          Definitions.import(document_with(label: 'Changed')).applied? ? :applied : :nothing
        rescue ImportRefused => e
          e.code
        rescue StandardError => e
          "#{e.class.name}: #{e.message}"
        ensure
          ActiveRecord::Base.connection_handler.clear_active_connections!
        end
        importing.join(1.0)
        hold << :go

        assert_includes %i[applied concurrent], importing.value
        deleting.value
      end

      test 'an import that waited for a save holding the row lock of its set plans from what that save committed' do
        Definitions.import(@document)
        field = ResourceField.quoted_table_name
        outcome = import_after_a_save_that_holds_the_set(@document) do
          ResourceField.connection.update("UPDATE #{field} SET label = 'Changed by the admin' WHERE uuid = '#{FIELD}'")
        end

        assert @waited, 'the import did not wait for the save'
        assert_equal :applied, outcome
        assert_equal 'Name', ResourceField.unscoped.find_by!(uuid: FIELD).label
      end

      test 'an import that waited for a save which locked its set is refused, and writes nothing under the set' do
        Definitions.import(@document)
        sets = PermissionSet.quoted_table_name
        off = PermissionSet.connection.quoted_false
        outcome = import_after_a_save_that_holds_the_set(document_with(label: 'Changed by the file')) do
          PermissionSet.connection.update("UPDATE #{sets} SET is_editable = #{off} WHERE uuid = '#{SET}'")
        end

        assert @waited, 'the import did not wait for the save'
        assert_equal :locked, outcome
        assert_equal 'Name', ResourceField.unscoped.find_by!(uuid: FIELD).label
      end

      test "while an import changes stored rows, another tenant's set and group are free to lock" do
        Definitions.import(@document)
        ActsAsTenant.test_tenant = Account.create!(name: "Elsewhere #{SecureRandom.hex(4)}")
        theirs = [create_permission_set(name: 'Other tenant'), create_permission_set_group(name: 'Other tenant')]
        ActsAsTenant.test_tenant = @tenant
        free = nil
        seen = Concurrent::AtomicBoolean.new(false)
        subscriber = lambda do |*, payload|
          next unless payload[:sql].match?(/\A\s*(INSERT|UPDATE)/i) && seen.make_true

          free = theirs.map { |record| Thread.new { free_to_lock?(record) }.value }
        end

        ActiveSupport::Notifications.subscribed(subscriber, 'sql.active_record') { Definitions.import(document_with(label: 'Changed')) }

        assert_equal [true, true], free
      end

      private

      def document_with(label:)
        resource = file_resource(RESOURCE, 'Supplier', fields: [file_field(FIELD, 'name').merge('label' => label)])
        Document.new('groups' => [file_group(GROUP, 'Imported group')],
                     'sets' => [file_set(SET, 'Imported set', group_uuid: GROUP, resources: [resource])])
      end

      def stored_counts
        { group: PermissionSetGroup, set: PermissionSet, resource: Resource, field: ResourceField }
          .transform_values { |model| model.unscoped.where(uuid: [GROUP, SET, RESOURCE, FIELD]).count }
      end

      # Both imports run at once; each stops at its first audit event until
      # the other has come as far, or 1.5 s have passed.
      def two_imports_at_once
        arrived = Concurrent::CountDownLatch.new(2)
        Array.new(2) { Thread.new { import_meeting(arrived) } }.map(&:value)
      end

      def import_meeting(arrived)
        ActsAsTenant.test_tenant = @tenant
        Thread.current[:importer] = true
        ActiveSupport::Notifications.subscribed(meeting(arrived), 'sql.active_record') do
          Definitions.import(@document).applied? ? :applied : :nothing
        end
      rescue StandardError => e
        "#{e.class.name}: #{e.message}"
      ensure
        ActiveRecord::Base.connection_handler.clear_active_connections!
      end

      # Holds this thread's first audit event INSERT until the other thread
      # reaches its own.
      def meeting(arrived)
        first = Concurrent::AtomicBoolean.new(true)
        lambda do |*, payload|
          next unless Thread.current[:importer] && payload[:sql].match?(/\A\s*INSERT\b.*audit_events/im) && first.make_false

          arrived.count_down
          arrived.wait(1.5)
        end
      end

      # Another connection takes the set's row lock (as the set editor's
      # batched save does), runs the block's write and holds on; the import
      # starts and waits on that row; then the other commits. Returns the
      # import's outcome: :applied, :nothing or the refusal's code.
      def import_after_a_save_that_holds_the_set(document, &)
        holds = Queue.new
        go = Queue.new
        saving = save_holding_the_set(holds, go, &)
        holds.pop(timeout: 30)
        importing = in_tenant_thread { Definitions.import(document).applied? ? :applied : :nothing }
        @waited = a_lock_waiter? || importing.alive?
        go << true
        saving.value
        importing.value
      end

      def save_holding_the_set(holds, release)
        set_id = PermissionSet.unscoped.find_by!(uuid: SET).id
        in_tenant_thread do
          PermissionSet.transaction do
            PermissionSet.unscoped.where(id: set_id).lock.ids
            yield
            holds << true
            release.pop(timeout: 30)
          end
        end
      end

      def in_tenant_thread(&)
        tenant = @tenant
        Thread.new do
          ActsAsTenant.test_tenant = tenant
          yield
        rescue ImportRefused => e
          e.code
        rescue StandardError => e
          "#{e.class.name}: #{e.message}"
        ensure
          ActiveRecord::Base.connection_handler.clear_active_connections!
        end
      end

      def a_lock_waiter?
        postgres = PermissionSet.connection.adapter_name == 'PostgreSQL'
        sql = if postgres
                "SELECT count(*) FROM pg_stat_activity WHERE datname = current_database() AND wait_event_type = 'Lock'"
              else
                "SELECT count(*) FROM information_schema.innodb_trx WHERE trx_state = 'LOCK WAIT'"
              end
        300.times do
          PermissionSet.connection.select_value('SELECT pg_stat_clear_snapshot()') if postgres
          return true if PermissionSet.connection.select_value(sql).to_i.positive?

          sleep 0.01
        end
        false
      end

      def free_to_lock?(record)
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
