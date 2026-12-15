# frozen_string_literal: true

module PermissionForge
  module Admin
    module ChangeSetParts
      # The set's custom permissions (`custom_permissions: { "<key>" => "1" }`):
      # "1" turns the key on in the set (grants it, or in a muting set takes it
      # away), "0" turns it off. A key on with no row builds one; a row is
      # switched with is_active and never destroyed here. Only declared keys
      # count, and only a key whose row is not taken by the set already
      # (orphan rows are shown, never edited). Nothing changes in a locked
      # set, on a Resource page, or while the table is missing.
      class CustomPermissions < Base
        def call
          return [] unless changeable?

          section('custom_permissions').filter_map do |key, value|
            next unless PermissionForge.custom_permissions.declared?(key)

            on = truthy?(value)
            row = rows[key]
            row ? switch(row, on) : (build(key) if on)
          end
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
