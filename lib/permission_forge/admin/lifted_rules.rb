# frozen_string_literal: true

module PermissionForge
  module Admin
    # The record rules a removal from a granting Permission Set lifts, for
    # the Remove confirmation and the bulk revoke confirmation. The rules of
    # every granting set a person holds apply together, so leaving a set
    # lifts its rules for the person: the ones the editable lock reads when
    # it decides that the set restricts its holders
    # (HolderRestriction.restricting_rules), never a second reading.
    #
    # Judged on the set, not on any one holder: whether the person then sees
    # more depends on their other sets, and the confirmation says so in one
    # conditional sentence. Nothing for a Muting Permission Set (it takes
    # access away) or a set that is not active (it applies nothing now).
    #
    # @api private
    module LiftedRules
      module_function

      # @param permission_set [PermissionForge::PermissionSet]
      # @return [Array<PermissionForge::PermissionSetRule>] ordered by
      #   Resource name, each with its Resource loaded: one statement
      def for(permission_set)
        return [] if permission_set.is_muting || !permission_set.is_active

        HolderRestriction.restricting_rules(permission_set).eager_load(:resource)
                         .order(PermissionForge::Resource.arel_table[:name], :id).to_a
      end
    end
  end
end
