# frozen_string_literal: true

require 'test_helper'
require_relative '../definitions/definitions_fixture'
require_relative '../tenancy/tenancy_test_helper'

module PermissionForge
  module Definitions
    # What a definitions file can do to the stored definitions: nothing the
    # is_editable lock refuses, and nothing in another tenant.
    class DefinitionsImportSecurityTest < ActiveSupport::TestCase
      include DefinitionsFixture
      include PermissionForge::Tenancy::TenancyTestHelper

      NEW = {
        group: 'a2000000-0000-4000-8000-000000000001', set: 'b2000000-0000-4000-8000-000000000001',
        resource: 'c2000000-0000-4000-8000-000000000001', field: 'd2000000-0000-4000-8000-000000000001',
        action: 'e2000000-0000-4000-8000-000000000001', rule: 'f2000000-0000-4000-8000-000000000001',
        custom_permission: '92000000-0000-4000-8000-000000000001'
      }.freeze

      setup do
        build_definitions
        @document = Definitions.export
      end

      # --- the is_editable lock ---------------------------------------------------

      test 'a change to, under, or removing a record that is not editable refuses the whole import and names it; an unchanged one passes' do
        lock(Resource, :customer)
        @document = Definitions.export
        attempts = {
          'a change to it' => ->(definitions) { resource_in(definitions, UUIDS[:customer])['description'] = 'Changed' },
          'a change under it' => lambda { |definitions|
            resource_in(definitions, UUIDS[:customer])['fields'].find { |field| field['uuid'] == UUIDS[:name_field] }['label'] = 'X'
          },
          'a row added under it' => lambda { |definitions|
            resource_in(definitions, UUIDS[:customer])['actions'] << file_action(NEW[:action], 'archive')
          },
          'a row under it removed' => ->(definitions) { resource_in(definitions, UUIDS[:customer])['rules'].clear },
          'removing it' => lambda { |definitions|
            set_in(definitions, UUIDS[:sales])['resources'].reject! { |resource| resource['uuid'] == UUIDS[:customer] }
          }
        }
        attempts.each do |name, change|
          document = changed_document(@document) do |definitions|
            set_in(definitions, UUIDS[:sales])['description'] = 'Changed first'
            change.call(definitions)
          end
          before = row_counts

          error = assert_raises(ImportRefused, name) { Definitions.import(document) }

          assert_equal :locked, error.code, name
          assert_match UUIDS[:customer], error.message, name
          assert_equal before, row_counts, name
          assert_equal 'Sales reps', PermissionSet.find_by!(uuid: UUIDS[:sales]).description, name
        end

        unchanged = changed_document(@document) { |definitions| set_in(definitions, UUIDS[:sales])['description'] = 'Changed' }
        assert Definitions.import(unchanged).applied?
        assert_equal 'Changed', PermissionSet.find_by!(uuid: UUIDS[:sales]).description
      end

      test 'a locked set refuses a change to it and every row under it, and so does a locked group' do
        lock(PermissionSet, :lockdown)
        lock(PermissionSetGroup, :group)
        @document = Definitions.export
        attempts = {
          %i[set lockdown] => ->(definitions) { set_in(definitions, UUIDS[:lockdown])['is_active'] = false },
          %i[custom_permission lockdown] => ->(definitions) { set_in(definitions, UUIDS[:lockdown])['custom_permissions'].clear },
          %i[resource lockdown] => lambda { |definitions|
            set_in(definitions, UUIDS[:lockdown])['resources'] << file_resource(NEW[:resource], 'Supplier')
          },
          %i[group group] => ->(definitions) { definitions['groups'].first['name'] = 'Renamed' },
          %i[set group] => ->(definitions) { set_in(definitions, UUIDS[:sales])['group_uuid'] = nil },
          %i[set group new] => lambda { |definitions|
            definitions['sets'] << file_set(NEW[:set], 'Into a locked group', group_uuid: UUIDS[:group])
          }
        }
        attempts.each do |(_kind, locked), change|
          document = changed_document(@document) { |definitions| change.call(definitions) }
          before = row_counts

          error = assert_raises(ImportRefused, locked.inspect) { Definitions.import(document) }

          assert_equal :locked, error.code
          assert_match UUIDS[locked], error.message
          assert_equal before, row_counts
        end
      end

      test 'a file cannot unlock a record' do
        lock(PermissionSet, :lockdown)
        lock(PermissionSetRule, :own_rule)
        [
          ->(definitions) { set_in(definitions, UUIDS[:lockdown])['is_editable'] = true },
          ->(definitions) { resource_in(definitions, UUIDS[:customer])['rules'].first['is_editable'] = true }
        ].each do |change|
          document = changed_document(Definitions.export) { |definitions| change.call(definitions) }

          error = assert_raises(ImportRefused) { Definitions.import(document) }

          assert_equal :locked, error.code
        end
        assert_equal false, PermissionSet.find_by!(uuid: UUIDS[:lockdown]).is_editable
        assert_equal false, PermissionSetRule.find_by!(uuid: UUIDS[:own_rule]).is_editable
      end

      test 'a file may lock a record, and a new locked set arrives with its rows' do
        document = changed_document(@document) do |definitions|
          set_in(definitions, UUIDS[:sales])['is_editable'] = false
          locked = file_set(NEW[:set], 'Arrives locked', resources: [file_resource(NEW[:resource], 'Supplier')])
          locked['is_editable'] = false
          definitions['sets'] << locked
        end

        Definitions.import(document)

        assert_equal false, PermissionSet.find_by!(uuid: UUIDS[:sales]).is_editable
        assert Resource.exists?(uuid: NEW[:resource])
      end

      # --- tenancy -----------------------------------------------------------------

      test 'refused without a current tenant' do
        no_tenant!
        before = row_counts

        assert_raises(TenantRequired) { Definitions.import(@document) }
        assert_raises(TenantRequired) { Definitions.import(@document, dry_run: true) }
        assert_equal before, row_counts
      end

      test 'an import writes the current tenant only' do
        other = Account.create!(name: 'Other tenant')
        document = Document.new('groups' => [file_group(NEW[:group], 'Imported')],
                                'sets' => [file_set(NEW[:set], 'Imported', group_uuid: NEW[:group],
                                                                           resources: [file_resource(NEW[:resource], 'Supplier')])])

        within(other) { Definitions.import(document) }

        [PermissionSetGroup, PermissionSet, Resource].each do |model|
          assert_equal [other.id], model.unscoped.where(uuid: NEW.values).pluck(:account_id), model.name
        end
        assert_equal [other.id], AuditEvent.unscoped.where(event: 'definitions.imported').pluck(:account_id)
      end

      test "a uuid held by another tenant is never read, changed or named, and the other tenant's rows are the same afterwards" do
        other = Account.create!(name: 'Other tenant')
        third = Account.create!(name: 'Third tenant')
        theirs = within(other) { their_rows('Their secret name') }
        elsewhere = within(third) { their_rows('Something else entirely') }
        snapshots = [their_snapshot(other), their_snapshot(third)]
        mark = AuditEvent.unscoped.maximum(:id).to_i

        taken = refusal_for(theirs.uuid)
        also_taken = refusal_for(elsewhere.uuid)

        assert_equal [:invalid, :set, theirs.uuid], [taken.code, taken.kind, taken.uuid]
        assert_equal taken.message.sub(theirs.uuid, 'UUID'), also_taken.message.sub(elsewhere.uuid, 'UUID'),
                     'the refusal says nothing of whose row holds the uuid'
        ['Their secret name', other.name].each { |text| assert_not_includes taken.message, text }
        assert_nil refusal_for(NEW[:set]), 'a uuid stored nowhere is imported'
        assert_equal snapshots, [their_snapshot(other), their_snapshot(third)]
        assert_empty AuditEvent.unscoped.where('id > ?', mark).where(account_id: [other.id, third.id])
      end

      test 'a tenant switched inside an import, after its first read, receives no row' do
        other = Account.create!(name: 'Other tenant')
        document = changed_document(@document) do |definitions|
          definitions['sets'] << file_set(NEW[:set], 'Imported', resources: [file_resource(NEW[:resource], 'Supplier')])
        end
        before = their_snapshot(other)

        begin
          after_the_first_query(-> { ActsAsTenant.test_tenant = other }) { Definitions.import(document) }
        rescue ImportRefused
          nil # refused under the switched tenant: nothing written either
        end

        assert_equal before, their_snapshot(other)
        assert_empty PermissionSet.unscoped.where(uuid: NEW[:set]).where.not(account_id: DEFAULT_TEST_ACCOUNT.id)
        assert_empty Resource.unscoped.where(uuid: NEW[:resource]).where.not(account_id: DEFAULT_TEST_ACCOUNT.id)
      end

      test 'a tenant switched inside an import receives none of its audit events' do
        other = Account.create!(name: 'Other tenant')
        document = changed_document(@document) { |definitions| set_in(definitions, UUIDS[:sales])['description'] = 'Changed' }
        mark = AuditEvent.unscoped.maximum(:id).to_i

        after_the_first_query(-> { ActsAsTenant.test_tenant = other }) { Definitions.import(document) }

        events = AuditEvent.unscoped.where('id > ?', mark)
        assert_includes events.pluck(:event), 'definitions.imported'
        assert_equal [DEFAULT_TEST_ACCOUNT.id], events.distinct.pluck(:account_id)
      end

      test 'a tenant switched inside an import does not open the is_editable lock' do
        other = Account.create!(name: 'Other tenant')
        lock(PermissionSet, :sales)
        document = changed_document(Definitions.export) do |definitions|
          resource_in(definitions, UUIDS[:customer])['fields'].find { |field| field['uuid'] == UUIDS[:name_field] }['label'] = 'Unlocked?'
        end

        error = assert_raises(ImportRefused) do
          after_the_first_query(-> { ActsAsTenant.test_tenant = other }) { Definitions.import(document) }
        end

        assert_equal :locked, error.code
        assert_equal 'Name', ResourceField.unscoped.find_by!(uuid: UUIDS[:name_field]).label
      end

      test 'a tenant switched inside an import does not open the lock of a group a set moves out of' do
        other = Account.create!(name: 'Other tenant')
        lock(PermissionSetGroup, :group)
        document = changed_document(Definitions.export) { |definitions| set_in(definitions, UUIDS[:sales])['group_uuid'] = nil }

        error = assert_raises(ImportRefused) do
          after_the_first_query(-> { ActsAsTenant.test_tenant = other }) { Definitions.import(document) }
        end

        assert_equal :locked, error.code
        assert_equal UUIDS[:group], PermissionSet.unscoped.find_by!(uuid: UUIDS[:sales]).permission_set_group&.uuid
      end

      test 'a set of another tenant is never changed or removed under, whatever the file says of its uuid' do
        other = Account.create!(name: 'Other tenant')
        theirs = within(other) { their_rows }
        snapshot = their_snapshot(other)
        document = changed_document(@document) do |definitions|
          set = file_set(theirs.uuid, 'Their secret name', resources: [])
          definitions['sets'] << set
        end

        plan = Definitions.import(document, dry_run: true).plan
        assert_equal :added, plan.entries.find { |entry| entry.uuid == theirs.uuid }.status
        assert_raises(ImportRefused) { Definitions.import(document) }

        assert_equal snapshot, their_snapshot(other)
      end

      private

      # The block's value, with `change` run by host code inside the call,
      # right after its first query.
      def after_the_first_query(change, &)
        tenant = ActsAsTenant.test_tenant
        seen = false
        subscriber = lambda do |*, payload|
          next if seen || payload[:name] == 'SCHEMA'

          seen = true
          change.call
        end
        ActiveSupport::Notifications.subscribed(subscriber, 'sql.active_record', &)
      ensure
        ActsAsTenant.test_tenant = tenant
      end

      def lock(model, name)
        model.unscoped.where(uuid: UUIDS[name]).find_each { |record| record.update!(is_editable: false) }
      end

      # A set with a Resource and a field in the current tenant.
      def their_rows(name = 'Their secret name')
        set = create_permission_set(name: name)
        resource = create_resource(permission_set: set, name: 'Supplier')
        create_resource_field(resource: resource, name: 'name')
        set
      end

      def their_snapshot(tenant)
        [PermissionSetGroup, PermissionSet, Resource, ResourceField, ResourceAction, PermissionSetRule,
         PermissionSetCustomPermission].to_h do |model|
          [model.name, model.unscoped.where(account_id: tenant.id).order(:id).map(&:attributes)]
        end
      end

      # The refusal of a file that adds a set with this uuid, or nil when it
      # is imported (then rolled back).
      def refusal_for(uuid)
        document = changed_document(@document) { |definitions| definitions['sets'] << file_set(uuid, 'Imported set') }
        in_savepoint do
          Definitions.import(document)
          nil
        rescue ImportRefused => e
          e
        end
      end
    end
  end
end
