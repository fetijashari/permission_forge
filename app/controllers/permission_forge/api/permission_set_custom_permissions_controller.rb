# frozen_string_literal: true

module PermissionForge
  module Api
    # The custom permission rows of one Permission Set: list, add a declared
    # key, remove a row. A row is created with its key and is_active (the
    # key must be declared, in the body section `permission_set_custom_permission`,
    # the name of its serializer and override key; the key and the set never change afterwards, so
    # there is no update: remove the row and add another). Every change goes
    # through api_action_authorization, the editable lock and
    # config.admin_change_authorization (:create with a frozen copy of the
    # row, :destroy with the stored row), as every nested record does. A 503
    # while the table is missing (the upgrade migration has not run).
    class PermissionSetCustomPermissionsController < BaseController
      include CrudActions

      before_action :require_custom_permission_table!
      before_action :set_permission_set
      before_action :set_custom_permission, only: %i[destroy]

      private

      def collection_scope = @permission_set.custom_permissions
      def current_record = @custom_permission
      def serializer_type = :permission_set_custom_permission
      def sort_column = :key

      def set_permission_set
        @permission_set = find_record(PermissionForge::PermissionSet, :permission_set_identifier)
      end

      def set_custom_permission
        @custom_permission = find_record(@permission_set.custom_permissions)
      end

      def record_params
        pf_record_attributes(:permission_set_custom_permission, PermissionForge::PermissionSetCustomPermission, :key, :is_active)
      end

      def require_custom_permission_table!
        return if PermissionForge::PermissionSetCustomPermission.table?

        render_unavailable(I18n.t('permission_forge.api.errors.custom_permissions_unavailable'))
      end
    end
  end
end
