# frozen_string_literal: true

module PermissionForge
  module Admin
    module ChangeSetParts
      # The set's custom permissions (`custom_permissions: { "<key>" => "1" }`):
      # "1" turns the key on in the set (grants it, or in a muting set takes it
      # away), "0" turns it off. A key on with no row builds one; a declared
      # key's row is switched with is_active and never destroyed. Only
      # declared keys are switched. A row whose key nobody declares (an
      # orphan) is never switched; `remove_custom_permissions: { "<key>" =>
      # "1" }` marks it for destruction, and only such a row: a declared
      # key's row is never removed here. Nothing changes in a locked set, on
      # a Resource page, or while the table is missing.
      class CustomPermissions < Base
        def call
          return [] unless changeable?

          switches + removals
        end

        private

        delegate :resource_scoped?, to: :@context

        def changeable?
          !resource_scoped? && !locked?(permission_set) && PermissionForge::PermissionSetCustomPermission.table?
        end

        # The set's stored rows by key.
        def rows
          @rows ||= permission_set.custom_permissions.index_by(&:key)
        end

        def switches
          section('custom_permissions').filter_map do |key, value|
            next unless PermissionForge.custom_permissions.declared?(key)

            on = truthy?(value)
            row = rows[key]
            row ? switch(row, on) : (build(key) if on)
          end
        end

        # The orphan rows the request removes (ChangeSet#apply! destroys a
        # record marked for destruction).
        def removals
          section('remove_custom_permissions').filter_map do |key, value|
            row = rows[key]
            next unless row && truthy?(value) && !row.declared?

            row.mark_for_destruction
            # no attribute changes: the row goes (ChangeSet#save! destroys it)
            change(kind: :remove_custom_permission, record: row)
          end
        end

        def switch(row, on)
          assign_change(kind: :custom_permission, record: row, attribute: 'is_active', to: on)
        end

        def build(key)
          row = permission_set.custom_permissions.build(key: key, is_active: true)
          change(kind: :new_custom_permission, record: row, attribute: 'is_active', from: nil, to: true)
        end
      end
    end
  end
end
