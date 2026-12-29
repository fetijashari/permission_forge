# frozen_string_literal: true

module PermissionForge
  module Api
    # The custom permission rows of one Permission Set: list, add a declared
    # key, switch a row on or off, remove a row. A row is created with its
    # key and is_active (the key must be declared, in the body section
    # `permission_set_custom_permission`, the name of its serializer and
    # override key). An update changes is_active only: the key and the set
    # never change, so a key other than the row's own is a 422 (remove the
    # row and add another). Every change goes through
    # api_action_authorization, the editable lock and
    # config.admin_change_authorization (:create with a frozen copy of the
    # row; :update, then :toggle when is_active changes, and :destroy, each
    # with the stored row), as every nested record does. A 503 while the
    # table is missing (the upgrade migration has not run).
    class PermissionSetCustomPermissionsController < BaseController
      include CrudActions

      before_action :require_custom_permission_table!
      before_action :set_permission_set
      before_action :set_custom_permission, only: %i[update destroy]

      # Switches the row's is_active. The key is read in its shape and must
      # be the row's own; it is never assigned. The body is read after the
      # authorization and the lock, as for every update.
      def update
        guard_mutation!(:update, current_record) { pf_toggle_requests(current_record, update_attributes) }
        return if performed?

        other_key? ? render_fixed_key : save_switch
      end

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

      def update_attributes = @update_attributes ||= record_params

      def other_key?
        update_attributes.key?('key') && update_attributes['key'] != current_record.key
      end

      def save_switch
        saved = pf_change_save do
          current_record.assign_attributes(update_attributes.slice('is_active'))
          pf_change_ask!(current_record)
          current_record.save
        end
        return if performed?

        if saved
          render_record(current_record, serializer_for(serializer_type))
        else
          render_validation_errors(current_record)
        end
      end

      def render_fixed_key
        current_record.errors.add(:key, :immutable,
                                  message: I18n.t('permission_forge.validations.permission_set_custom_permission.immutable'))
        render_validation_errors(current_record)
      end

      def require_custom_permission_table!
        return if PermissionForge::PermissionSetCustomPermission.table?

        render_unavailable(I18n.t('permission_forge.api.errors.custom_permissions_unavailable'))
      end
    end
  end
end
