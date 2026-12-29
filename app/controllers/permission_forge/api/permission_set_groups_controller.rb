# frozen_string_literal: true

module PermissionForge
  module Api
    class PermissionSetGroupsController < BaseController
      before_action :set_group, only: %i[show update destroy clone]

      def index
        scope = PermissionForge::PermissionSetGroup.order(:name)
        render_collection(scope, serializer_for(:permission_set_group))
      end

      def show
        render_record(@group, serializer_for(:permission_set_group))
      end

      def create
        group = PermissionForge::PermissionSetGroup.new(group_params)
        guard_mutation!(:create, group)
        return if performed?

        saved = pf_change_save do
          pf_change_ask!(group)
          group.save
        end
        return if performed?

        if saved
          render_created(group, serializer_for(:permission_set_group))
        else
          render_validation_errors(group)
        end
      end

      def update
        guard_mutation!(:update, @group) { pf_toggle_requests(@group, group_params) }
        return if performed?

        saved = pf_change_save do
          @group.assign_attributes(group_params)
          pf_change_ask!(@group)
          @group.save
        end
        return if performed?

        if saved
          render_record(@group, serializer_for(:permission_set_group))
        else
          render_validation_errors(@group)
        end
      end

      def destroy
        guard_mutation!(:destroy, @group)
        return if performed?

        pf_change_save(ask_first: true) { @group.destroy! }
        return if performed?

        head :no_content
      end

      def clone
        authorize_action!(:clone, @group)
        return if performed? || pf_api_change_refused? { pf_group_clone_requests(@group) }

        # As the admin's Duplicate: the copy of the group and of its sets is
        # editable, and named "<name> (copy)" in the request's locale.
        cloned = pf_change_save(ask_first: true) do
          name = pf_copy_name.presence || I18n.t('permission_forge.permission_sets.copy_name', name: @group.name)
          PermissionForge::Services::PermissionSetGroupCloner.call(
            permission_set_group: @group, attrs: { name: name, is_editable: true }, unlock: true
          )
        end
        return if performed?

        render_created(cloned, serializer_for(:permission_set_group))
      end

      private

      def set_group
        @group = find_record(PermissionForge::PermissionSetGroup)
      end

      def group_params
        pf_record_attributes(:permission_set_group, PermissionForge::PermissionSetGroup, :name, :description, :is_active, :is_editable)
      end
    end
  end
end
