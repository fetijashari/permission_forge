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
      # @param name [String] the posted name, as the create reads it
      def initialize(params, name:)
        @params = params
        @name = name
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
      # @param copy [#call] makes the read-only, frozen copy of #new_set the
      #   hook is handed (the controller's, which remembers what it copied)
      # @return [Array<Array(Symbol, ActiveRecord::Base)>] a read-only,
      #   frozen copy of #new_set first
      def change_requests(copy: ->(record) { record.dup.tap(&:readonly!).freeze })
        [[:create, copy.call(new_set)], *([[:add_set, group]] if group), *([[:clone, source]] if source)]
      end

      # The set the create saves, built once (PermissionSetFactory.build:
      # for a start from another set, the copy of its header), not saved.
      #
      # @return [PermissionForge::PermissionSet]
      def new_set
        @new_set ||= PermissionSetFactory.build({ name: @name, is_muting: @muting, permission_set_group: group }, source: source)
      end

      # Saves #new_set, that same object, copying the contents of the set it
      # starts from.
      #
      # @return [PermissionForge::PermissionSet] #new_set, saved
      def save
        PermissionSetFactory.save(new_set, source: source)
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
