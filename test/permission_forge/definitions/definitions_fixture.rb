# frozen_string_literal: true

module PermissionForge
  module Definitions
    # The definitions the tests export, parse and plan: a group, a granting
    # set in it with two Resources (fields, an action, a rule), a muting
    # set with activation conditions and no group, and a custom permission
    # on each set. Fixed uuids, so two builds hold the same definitions.
    module DefinitionsFixture
      KEY = 'reports.sales_dashboard.view'

      UUIDS = {
        group: 'a0000000-0000-4000-8000-000000000001',
        sales: 'b0000000-0000-4000-8000-000000000001',
        lockdown: 'b0000000-0000-4000-8000-000000000002',
        customer: 'c0000000-0000-4000-8000-000000000001',
        supplier: 'c0000000-0000-4000-8000-000000000002',
        muted_customer: 'c0000000-0000-4000-8000-000000000003',
        name_field: 'd0000000-0000-4000-8000-000000000001',
        email_field: 'd0000000-0000-4000-8000-000000000002',
        export_action: 'e0000000-0000-4000-8000-000000000001',
        own_rule: 'f0000000-0000-4000-8000-000000000001',
        sales_key: '90000000-0000-4000-8000-000000000001',
        lockdown_key: '90000000-0000-4000-8000-000000000002'
      }.freeze

      private

      # Builds the fixture. `reverse: true` creates every list's rows in the
      # opposite order (other ids, another insertion order: the same
      # definitions).
      def build_definitions(reverse: false)
        order = ->(list) { reverse ? list.reverse : list }
        group = create_permission_set_group(uuid: UUIDS[:group], name: 'Sales team', description: 'Everyone in sales')
        sets = order.call([-> { sales_set(group, order) }, -> { lockdown_set(order) }]).map(&:call)
        sets.sort_by(&:uuid)
      end

      def sales_set(group, order)
        set = create_permission_set(uuid: UUIDS[:sales], name: 'Sales', description: 'Sales reps', permission_set_group: group)
        order.call([-> { customer_resource(set, order) }, -> { supplier_resource(set) }]).each(&:call)
        create_permission_set_custom_permission(permission_set: set, key: KEY, uuid: UUIDS[:sales_key])
        set
      end

      def customer_resource(set, order)
        resource = create_resource(permission_set: set, uuid: UUIDS[:customer], name: 'Customer', label: 'Clients',
                                   description: 'Customers of the shop', edit_access: true)
        order.call([
                     -> { create_resource_field(resource: resource, uuid: UUIDS[:name_field], name: 'name', label: 'Name') },
                     lambda {
                       create_resource_field(resource: resource, uuid: UUIDS[:email_field], name: 'email', label: 'E-mail',
                                             description: 'Café «contact» ✓', mask_access: true, mask_strategy: 'email')
                     }
                   ]).each(&:call)
        create_resource_action(resource: resource, uuid: UUIDS[:export_action], name: 'export', label: 'Export')
        create_permission_set_rule(permission_set: set, resource: resource, uuid: UUIDS[:own_rule], name: 'Own customers',
                                   failure_message: 'Only your own customers', field_name: 'supplier_id',
                                   field_value: 'current_user', include_nulls: false)
        resource
      end

      def supplier_resource(set)
        create_resource(permission_set: set, uuid: UUIDS[:supplier], name: 'Supplier', read_access: true)
      end

      def lockdown_set(order)
        set = create_permission_set(uuid: UUIDS[:lockdown], name: 'Lockdown', description: nil, is_muting: true,
                                    requires_session_flag: 'mfa', allowed_ips: '10.0.0.0/8', allowed_hours_start: 8,
                                    allowed_hours_end: 18)
        order.call([-> { create_resource(permission_set: set, uuid: UUIDS[:muted_customer], name: 'Customer', read_access: false) }])
             .each(&:call)
        create_permission_set_custom_permission(permission_set: set, key: KEY, uuid: UUIDS[:lockdown_key])
        set
      end

      # A copy of `document` changed by the block (a Hash of the definitions,
      # unfrozen), with its checksum computed again.
      def changed_document(document)
        definitions = JSON.parse(JSON.generate(document.definitions))
        yield definitions
        Document.new(definitions)
      end

      # A file: the document's JSON changed by the block (a Hash of the whole
      # file), its checksum computed again unless `checksum: false`.
      def changed_file(document, checksum: true)
        file = JSON.parse(document.to_json)
        yield file
        file['checksum'] = Document.new(file['definitions']).checksum if checksum
        JSON.generate(file)
      end
    end
  end
end
