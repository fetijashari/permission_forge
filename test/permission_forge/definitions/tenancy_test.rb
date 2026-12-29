# frozen_string_literal: true

require 'test_helper'
require_relative 'definitions_fixture'
require_relative '../tenancy/tenancy_test_helper'

module PermissionForge
  module Definitions
    # A file never mixes tenants and a plan never compares with another
    # tenant's rows: for every kind, each of the seven reads names the
    # tenant that was current when the call began.
    class TenancyTest < ActiveSupport::TestCase
      include DefinitionsFixture
      include PermissionForge::Tenancy::TenancyTestHelper

      THEIRS = {
        group: 'a7000000-0000-4000-8000-000000000001', set: 'b7000000-0000-4000-8000-000000000001',
        resource: 'c7000000-0000-4000-8000-000000000001', field: 'd7000000-0000-4000-8000-000000000001',
        action: 'e7000000-0000-4000-8000-000000000001', rule: 'f7000000-0000-4000-8000-000000000001',
        custom_permission: '97000000-0000-4000-8000-000000000001'
      }.freeze

      setup do
        build_definitions
        @document = Definitions.export
        @other = Account.create!(name: 'Other tenant')
      end

      test "a row of another tenant under this tenant's own parents is never exported or planned, for every kind" do
        rows = rows_under_my_parents
        mine = Definitions.export.to_json
        rows.each { |row| row.class.unscoped.where(id: row.id).update_all(account_id: @other.id) }
        file = Definitions.export.to_json
        plan = Definitions.plan(Definitions.parse(file))

        rows.each do |row|
          assert_includes mine, row.uuid
          assert_not_includes file, row.uuid, "#{row.class.name} #{row.uuid} belongs to another tenant now"
        end
        assert_empty plan.entries.map(&:uuid) & rows.map(&:uuid)
      end

      test 'a uuid of another tenant plans exactly as one that exists nowhere, for every kind' do
        file = changed_file(@document) do |root|
          root['definitions']['groups'] << group_record
          sales = root['definitions']['sets'].find { |set| set['uuid'] == UUIDS[:sales] }
          sales['custom_permissions'] << { 'uuid' => THEIRS[:custom_permission], 'key' => 'reports.other.view', 'is_active' => true }
          sales['resources'] << resource_record
        end
        nowhere = Definitions.plan(Definitions.parse(file)).entries

        within(@other) { their_definitions }
        theirs = Definitions.plan(Definitions.parse(file)).entries

        assert_equal nowhere, theirs
        added = theirs.select { |entry| THEIRS.value?(entry.uuid) }
        assert_equal %i[action custom_permission field group resource rule], added.map(&:kind).sort
        assert(added.all? { |entry| entry.status == :added }, added.inspect)
      end

      test "another tenant's group, set, Resource, field, action, rule and custom permission are never absent" do
        within(@other) { their_definitions }

        plan = Definitions.plan(@document)

        assert_not plan.changes?, plan.entries.reject { |entry| entry.status == :unchanged }.inspect
        assert_empty plan.entries.map(&:uuid) & THEIRS.values
      end

      test "a caller's unscoped block does not widen an export or a plan" do
        within(@other) { their_definitions }

        file = PermissionSet.unscoped { PermissionSetGroup.unscoped { Resource.unscoped { Definitions.export.to_json } } }
        plan = PermissionSet.unscoped { PermissionSetGroup.unscoped { Definitions.plan(@document) } }

        THEIRS.each_value { |uuid| assert_not_includes file, uuid }
        assert_equal @document.to_json, file
        assert_not plan.changes?
      end

      test 'a set without a tenant (stored before tenancy was on) is in no export' do
        legacy = create_permission_set(name: 'Stored before tenancy')
        PermissionSet.unscoped.where(id: legacy.id).update_all(account_id: nil)

        assert_not_includes Definitions.export.to_json, legacy.uuid
        within(@other) { assert_not_includes Definitions.export.to_json, legacy.uuid }
      end

      test 'a tenant switched inside an export, after its first read, changes nothing in the file' do
        within(@other) { their_definitions }
        mine = Definitions.export.to_json

        file = after_the_first_query(-> { ActsAsTenant.test_tenant = @other }) { Definitions.export.to_json }

        assert_equal mine, file
        THEIRS.each_value { |uuid| assert_not_includes file, uuid }
      end

      test 'a tenant switched inside a plan, after its first read, changes nothing in the plan' do
        within(@other) { their_definitions }
        mine = Definitions.plan(@document).entries

        entries = after_the_first_query(-> { ActsAsTenant.test_tenant = @other }) { Definitions.plan(@document).entries }

        assert_equal mine, entries
        assert_empty entries.map(&:uuid) & THEIRS.values
      end

      test 'a tenant cleared inside an export, after its first read, adds no row without a tenant' do
        legacy = create_permission_set_group(name: 'Stored before tenancy')
        PermissionSetGroup.unscoped.where(id: legacy.id).update_all(account_id: nil)
        mine = Definitions.export.to_json

        file = after_the_first_query(-> { no_tenant! }) { Definitions.export.to_json }

        assert_equal mine, file
        assert_not_includes file, legacy.uuid
      end

      private

      # The block's value, with `change` run by host code inside the call,
      # right after its first query (a SQL subscriber, as a query log tag
      # could be).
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

      # A row of every kind under this tenant's own parents.
      def rows_under_my_parents
        sales = PermissionSet.find_by!(uuid: UUIDS[:sales])
        customer = Resource.find_by!(uuid: UUIDS[:customer])
        [
          create_resource(permission_set: sales, uuid: THEIRS[:resource], name: 'PfVirtualThing'),
          create_resource_field(resource: customer, uuid: THEIRS[:field], name: 'domain', label: 'Domain'),
          create_resource_action(resource: customer, uuid: THEIRS[:action], name: 'archive'),
          create_permission_set_rule(permission_set: sales, resource: customer, uuid: THEIRS[:rule], name: 'Their rule',
                                     field_name: 'supplier_id', field_value: '7'),
          PermissionSetCustomPermission.find_by!(uuid: UUIDS[:sales_key]),
          PermissionSetGroup.find_by!(uuid: UUIDS[:group])
        ]
      end

      # Every kind, with THEIRS's uuids, in the current tenant.
      def their_definitions
        group = create_permission_set_group(uuid: THEIRS[:group], name: 'Their group')
        set = create_permission_set(uuid: THEIRS[:set], name: 'Theirs', permission_set_group: group)
        resource = create_resource(permission_set: set, uuid: THEIRS[:resource], name: 'Supplier')
        create_resource_field(resource: resource, uuid: THEIRS[:field], name: 'name', label: 'Theirs')
        create_resource_action(resource: resource, uuid: THEIRS[:action], name: 'archive')
        create_permission_set_rule(permission_set: set, resource: resource, uuid: THEIRS[:rule], name: 'Theirs',
                                   field_name: 'owner_id', field_value: '1')
        create_permission_set_custom_permission(permission_set: set, key: KEY, uuid: THEIRS[:custom_permission])
      end

      def group_record
        { 'uuid' => THEIRS[:group], 'name' => 'New group', 'description' => nil, 'is_active' => true, 'is_editable' => true }
      end

      def resource_record
        {
          'uuid' => THEIRS[:resource], 'name' => 'PfVirtualThing', 'label' => nil, 'description' => nil, 'is_active' => true,
          'is_editable' => true, 'read_access' => true, 'create_access' => false, 'edit_access' => false,
          'delete_access' => false, 'view_all' => false, 'modify_all' => false,
          'fields' => [{ 'uuid' => THEIRS[:field], 'name' => 'name', 'label' => 'Name', 'description' => nil, 'is_active' => true,
                         'is_editable' => true, 'read_access' => true, 'edit_access' => false, 'mask_access' => false,
                         'mask_strategy' => 'full' }],
          'actions' => [{ 'uuid' => THEIRS[:action], 'name' => 'archive', 'label' => nil, 'description' => nil,
                          'is_permitted' => true, 'is_active' => true }],
          'rules' => [{ 'uuid' => THEIRS[:rule], 'name' => 'Mine', 'failure_message' => nil, 'join_type' => nil,
                        'field_name' => 'owner_id', 'field_value' => '1', 'field_accessor_path' => nil, 'operator' => 'equal',
                        'include_nulls' => false, 'is_active' => true, 'is_editable' => true }]
        }
      end
    end
  end
end
