# frozen_string_literal: true

module PermissionForge
  module Admin
    # What the "New Permission Set" form asks for, read once: the group (its
    # id cast with RecordId, as the editable lock casts it) and the set it
    # starts from. The create, the lock and admin_change_authorization all
    # read these, so none of them can see another group or source than the
    # one written.
    #
    # @api private
    class NewSetRequest
      # @param params [ActionController::Parameters, Hash] the request's params
      def initialize(params)
        @params = params
        @muting = params[:type] == 'muting'
      end

      # @return [Boolean] whether the new set is a Muting Permission Set
      attr_reader :muting

      # @return [Integer, false, nil] the posted group id: nil when blank,
      #   false when it is not an id
      def group_id
        return @group_id if defined?(@group_id)

        value = @params[:permission_set_group_id]
        @group_id = value.blank? ? nil : (RecordId.cast(value) || false)
      end

      # @return [PermissionForge::PermissionSetGroup, nil] the group that id names
      def group
        return @group if defined?(@group)

        @group = group_id ? PermissionForge::PermissionSetGroup.find_by(id: group_id) : nil
      end

      # @return [Boolean] a group was chosen, but the value names no group
      def group_invalid?
        !group_id.nil? && group.nil?
      end

      # What a create asks admin_change_authorization: :create of the new
      # set, :add_set of its group, :clone of the set it starts from. A group
      # value that names no group asks no :add_set (the create answers 422).
      #
      # @param name [String] the posted name
      # @return [Array<Array(Symbol, ActiveRecord::Base)>] the new set is
      #   unsaved, read-only and frozen
      def change_requests(name:)
        new_set = PermissionForge::PermissionSet.new(name: name, is_muting: @muting, permission_set_group: group)
        [[:create, new_set.tap(&:readonly!).freeze], *([[:add_set, group]] if group), *([[:clone, source]] if source)]
      end

      # @return [PermissionForge::PermissionSet, nil] the set of the same
      #   direction the form starts from, named by exactly its id
      def source
        return @source if defined?(@source)

        start = @params[@muting ? :start_from_muting : :start_from_granting].to_s
        found = PermissionForge::PermissionSet.find_by(id: start, is_muting: @muting) if start.present?
        @source = found&.id.to_s == start ? found : nil
      end
    end
  end
end
