module PermissionForge
  # What a refusal of admin_change_authorization or
  # admin_assignment_authorization shows: the message of the refusal the hook
  # returned (PermissionForge.refusal), else the generic sentence. The
  # screens put the message in the flash as a String under a key of its own
  # (HOST_ALERT), which the toast prints escaped and marked as the host's
  # text; the API's 403 carries it in the same envelope as the generic
  # message. The refusal's code goes into the refusal event, the message
  # never does. Plain false and nil show what they always did.
  #
  # Included by ChangeAuthorization and AssignmentAuthorization.
  #
  # @api private
  module HookRefusal
    # The flash key of a sentence the host wrote: shown as the toast's alert,
    # marked as host data.
    HOST_ALERT = :pf_host_alert

    private

    # Reads a hook's answer (HookAnswer) and keeps the refusal it gives for
    # what the request then shows and records.
    #
    # @param answer [Object] what the hook returned
    # @return [Boolean] whether the answer refuses
    def pf_refused_by?(answer)
      @pf_hook_refusal = PermissionForge::HookAnswer.refusal(answer)
      !@pf_hook_refusal.nil?
    end

    # @return [String, nil] the code of the refusal kept, for the refusal event
    def pf_refusal_code
      @pf_hook_refusal&.code
    end

    # HTML admin: back to `path` with the refusal's message, else the
    # generic sentence of `key`.
    def pf_redirect_refused(path, key)
      message = @pf_hook_refusal&.message
      return redirect_to(path, alert: t(key)) unless message

      flash[HOST_ALERT] = message
      redirect_to path
    end

    # API: the 403 envelope with the refusal's message, else the generic
    # message of `key`.
    def pf_render_refused(key)
      render_not_authorized(@pf_hook_refusal&.message || I18n.t(key))
    end
  end
end
