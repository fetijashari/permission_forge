# frozen_string_literal: true

module PermissionForge
  module Api
    # The API's side of PendingChangeAuthorization. BaseController#guard_mutation!
    # runs api_action_authorization and the editable lock first, as for any
    # hook; a hook taking a PendingChange is then not asked there: the
    # question is kept for the save (#pf_change_save), which asks it under
    # its lock, after the editable lock once more.
    #
    # @api private
    module PendingChangeGuard
      private

      # True (after rendering a 403) when the hook refuses the requests the
      # block returns. A hook taking a PendingChange is not asked here: the
      # block is kept for the save, which asks it under its lock, after the
      # editable lock of `relock` ([action, record]) once more.
      def pf_api_change_refused?(relock: nil, &requests)
        return pf_change_refused_api?(requests.call) unless pf_change_pending?

        @pf_change_guard = [requests, relock]
        false
      end

      # The editable lock of a mutation: a destroy also asks the record's
      # container (EditableLock.container_of), so a set in a locked group is
      # not deleted. May render a 403.
      def enforce_editable_for!(action, record)
        enforce_editable!(record, (PermissionForge::Admin::EditableLock.container_of(record) if action == :destroy))
      end

      # A save that asks under its lock: one guarded for such a hook.
      def pf_change_save_due? = !@pf_change_guard.nil?

      def pf_change_planned = @pf_change_guard.first.call

      def pf_change_ask_now
        pf_change_refused_api?(pf_change_planned)
        nil
      end

      # The editable lock again, under the save's lock: true when it refused.
      def pf_change_relocked?
        action, record = @pf_change_guard.last
        return false unless record

        enforce_editable_for!(action, record)
        performed?
      end
    end
  end
end
