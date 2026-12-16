# frozen_string_literal: true

module PermissionForge
  module Services
    module SecurityAuditChecks
      # Rows the models' validations would refuse but the database holds
      # anyway (written by SQL, an older version, or another app), and field
      # rows that name nothing on their model.
      class IntegrityCheck < BaseCheck
        RESOURCE_RULES = {
          'edit without read' => ->(r) { r.edit_access && !r.read_access },
          'delete without read' => ->(r) { r.delete_access && !r.read_access },
          'Modify All without View All' => ->(r) { r.modify_all && !r.view_all }
        }.freeze

        FIELD_RULES = {
          'edit without read' => ->(field) { field.edit_access && !field.read_access },
          'masked without read' => ->(field) { field.mask_access && !field.read_access }
        }.freeze

        def call
          [duplicate_fields, duplicate_actions, dependency_violations, unknown_models, unknown_fields,
           unknown_mask_strategies, undeclared_custom_permissions, custom_permissions_of_another_tenant].compact
        end

        private

        def duplicate_fields
          groups = PermissionForge::ResourceField.group(:resource_id, :name).having('COUNT(*) > 1').count
          return if groups.empty?

          names = PermissionForge::Resource.where(id: groups.keys.map(&:first)).pluck(:id, :name).to_h
          finding(:high, :duplicate_fields, 'Duplicate field rows',
                  'Two rows for one field merge with mask AND-logic, so an unmasked duplicate unmasks the field. ' \
                  'Run `bin/rails generate permission_forge:upgrade` to de-duplicate and add the unique index.',
                  items: groups.map { |(resource_id, name), count| "#{names[resource_id]}.#{name}: #{count} rows" })
        end

        def duplicate_actions
          groups = PermissionForge::ResourceAction.group(:resource_id, :name).having('COUNT(*) > 1').count
          return if groups.empty?

          resources = PermissionForge::Resource.where(id: groups.keys.map(&:first)).includes(:permission_set).index_by(&:id)
          finding(:medium, :duplicate_actions, 'Duplicate action rows',
                  'Two rows for one action are OR-ed, so a permitting duplicate permits what the other row blocks. ' \
                  'Remove the extra row; a unique index on (resource, name) keeps new ones out ' \
                  '(the install migration creates idx_pf_resource_actions_unique).',
                  items: groups.map do |(resource_id, name), count|
                    resource = resources[resource_id]
                    "#{resource&.permission_set&.name} › #{resource&.name}.#{name}: #{count} rows"
                  end)
        end

        def dependency_violations
          items = resource_violations + field_violations
          return if items.empty?

          finding(:low, :dependency_violations, 'Grants that skip a required permission',
                  'Validations require read before edit / delete / mask, and View All before Modify All. ' \
                  'Fix these rows in the admin so they mean what they say.', items: items)
        end

        def resource_violations
          granting_resources.flat_map do |resource|
            violations(RESOURCE_RULES, resource).map { |what| "#{resource.permission_set.name} › #{resource.name}: #{what}" }
          end
        end

        def field_violations
          fields = PermissionForge::ResourceField.where(resource_id: granting_resources.map(&:id))
                                                 .where('edit_access = ? OR mask_access = ?', true, true)
                                                 .where(read_access: false).includes(resource: :permission_set)
          fields.flat_map do |field|
            resource = field.resource
            violations(FIELD_RULES, field).map do |what|
              "#{resource.permission_set.name} › #{resource.name}.#{field.name}: #{what}"
            end
          end
        end

        def violations(rules, record)
          rules.select { |_, broken| broken.call(record) }.keys
        end

        def granting_resources
          @granting_resources ||= PermissionForge::Resource.where(
            permission_set_id: PermissionForge::PermissionSet.granting.select(:id)
          ).includes(:permission_set).to_a
        end

        def unknown_models
          names = PermissionForge::Resource.distinct.order(:name).pluck(:name).reject { |name| model?(name) }
          return if names.empty?

          finding(:low, :unknown_models, 'Resources for models this app does not have',
                  'No ActiveRecord class matches these names, so the grants do nothing here. If another app ' \
                  'shares these tables it may still use them — check there before deleting.', items: names)
        end

        # Field rows in effect whose name is nothing their model has
        # (PermissionForge::FieldNames): a typo such as `emial`. Saving does
        # not refuse them — a key only a serializer computes is filtered by
        # a row of its name — so they are reported here. Low when a muting
        # set holds one (it mutes nothing it was meant to), otherwise info (a
        # granting row grants nothing on the model).
        def unknown_fields
          fields = unknown_field_rows
          return if fields.empty?

          muting = fields.any? { |field| field.resource.permission_set.is_muting }
          finding(muting ? :low : :info, :unknown_fields, 'Fields naming nothing on their model',
                  'No column, attribute, alias, public method, declared or discovered virtual field, or configured ' \
                  'variant of the model has these names, so the rows configure nothing on it: a muting row mutes ' \
                  'nothing (a typo such as emial leaves email as it was), a granting row grants nothing. Correct ' \
                  'or remove the row; for a key only a serializer computes (filtered by FiltersResponseAttributes) ' \
                  'declare it in the model\'s extra_fields_for_permissions (see "Extra Virtual Fields" in ' \
                  'docs/field-filtering.md).',
                  items: fields.map { |field| unknown_field_item(field) })
        end

        def unknown_field_rows
          fields = PermissionForge::ResourceField.in_effect.includes(resource: :permission_set).order(:resource_id, :id)
          fields.group_by(&:resource).flat_map do |resource, rows|
            names = PermissionForge::FieldNames.for(resource.name, siblings: rows.map(&:name), configuration: configuration)
            names ? rows.reject { |field| names.include?(field.name) } : []
          end
        end

        def unknown_field_item(field)
          resource = field.resource
          set = resource.permission_set
          "#{set.name}#{' (muting)' if set.is_muting} › #{resource.name}.#{field.name} · #{people(set.id)}"
        end

        # Field rows in effect that mask with a strategy this app does not
        # know (Services::MaskValue.known?): written past the model, or a
        # custom strategy since removed from config.custom_mask_strategies.
        # Their values are masked fully until the row or the configuration is
        # fixed — medium, high when people hold the set (they read ********
        # where a lighter mask was meant, and nobody is told why).
        def unknown_mask_strategies
          fields = unknown_strategy_rows
          return if fields.empty?

          held = fields.any? { |field| people_counts.fetch(field.resource.permission_set_id, 0).positive? }
          finding(held ? :high : :medium, :unknown_mask_strategies, 'Fields masked with a strategy this app does not know',
                  'No built-in mask strategy and no entry of config.custom_mask_strategies has these names — a row ' \
                  'written past the model, or a custom strategy since removed. Such a field is masked fully ' \
                  '(********) until the row or the configuration is fixed: pick a strategy in the field drawer, or ' \
                  'add the custom strategy back.',
                  items: fields.map { |field| unknown_strategy_item(field) })
        end

        # The reading Home's card takes too (ResourceField.with_unknown_mask_strategy).
        def unknown_strategy_rows
          PermissionForge::ResourceField.with_unknown_mask_strategy
        end

        def unknown_strategy_item(field)
          resource = field.resource
          "#{resource.permission_set.name} › #{resource.name}.#{field.name}: #{field.mask_strategy.inspect} · " \
            "#{people(resource.permission_set_id)}"
        end

        # Custom permission rows whose key no `config.custom_permission`
        # declares (the declaration was removed or renamed). They are
        # stored, editable and removable, and no permission hash takes them
        # (only declared keys enter it). Low when one is active in a granting set (it grants again
        # as soon as the key is declared again), otherwise Info. Nothing
        # while the table is not there (the upgrade not run yet).
        def undeclared_custom_permissions
          model = PermissionForge::PermissionSetCustomPermission
          return unless model.table?

          rows = model.includes(:permission_set).undeclared_rows
          return if rows.empty?

          severity = rows.any? { |row| granting_custom_permission?(row) } ? :low : :info
          finding(severity, :undeclared_custom_permissions, 'Custom permissions nobody declares',
                  'No config.custom_permission declares these keys any more, so the rows grant or mute nothing that is ' \
                  'checked. Declaring the key again brings them back as stored: remove the rows (the set\'s Custom ' \
                  'permissions tab, or bin/rails permission_forge:custom_permissions:purge_orphans), or declare the key ' \
                  'again if they are still meant.',
                  items: rows.map { |row| undeclared_custom_permission_item(row) })
        end

        # Custom permission rows whose tenant is not their set's: written
        # past the model (which refuses them on create and never lets the
        # set or the tenant change). The permission hash ignores them, so
        # they grant nobody anything, but something wrote a grant for
        # another tenant's set. Rows of the current tenant (all rows
        # without one); their sets whatever their tenant.
        def custom_permissions_of_another_tenant
          model = PermissionForge::PermissionSetCustomPermission
          column = model.table? && model.tenant_column
          return unless column && PermissionForge::SchemaRead.column?(model, column, ignored: false)

          rows = foreign_tenant_rows(model, column)
          return if rows.empty?

          finding(:medium, :custom_permission_tenant_mismatch, 'Custom permissions of another tenant than their set',
                  'These rows name a Permission Set of another tenant. The models never create such a row, so it was ' \
                  'written past them. No permission hash takes them; remove them.',
                  items: rows.map { |id, key, set_id| "row #{id} › #{key} · set #{set_id}" })
        end

        # The connection is taken for the quoting only (never leased:
        # permanent_connection_checkout = :disallowed).
        def foreign_tenant_rows(model, column)
          model.connection_pool.with_connection { |connection| foreign_tenant_query(model, column, connection) }
        end

        def foreign_tenant_query(model, column, connection)
          sets = connection.quote_table_name(PermissionForge::PermissionSet.table_name)
          rows = connection.quote_table_name(model.table_name)
          set_tenant = "#{sets}.#{connection.quote_column_name(column)}"
          row_tenant = "#{rows}.#{connection.quote_column_name(column)}"
          model.joins("INNER JOIN #{sets} ON #{sets}.#{connection.quote_column_name('id')} = #{rows}.permission_set_id")
               .where("#{set_tenant} <> #{row_tenant} OR (#{set_tenant} IS NULL) <> (#{row_tenant} IS NULL)")
               .order(:id).pluck(:id, :key, :permission_set_id)
        end

        def granting_custom_permission?(row)
          set = row.permission_set
          row.is_active && set && !set.is_muting
        end

        def undeclared_custom_permission_item(row)
          set = row.permission_set
          state = row.is_active ? '' : ' (inactive)'
          "#{set&.name}#{' (muting)' if set&.is_muting} › #{row.key}#{state} · #{people(row.permission_set_id)}"
        end

        # The one definition of "a model with a table" (PermissionForge::ModelLookup).
        def model?(name)
          PermissionForge::ModelLookup.model?(name)
        end
      end
    end
  end
end
