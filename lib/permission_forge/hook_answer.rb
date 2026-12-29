# frozen_string_literal: true

module PermissionForge
  # The one reading of what a configuration hook answered to a yes-or-no
  # question: false, nil and an AuthorizationRefusal (PermissionForge.refusal)
  # say no; every other value says yes, as it did before refusals existed.
  # A refusal is truthy in Ruby, so every option that allows on a truthy
  # answer reads it here: admin_change_authorization,
  # admin_assignment_authorization, api_auth, api_action_authorization,
  # api_assignment_authorization, api_stats_authorization and
  # user_active_check. The options that allow on exactly `true`
  # (audit_log_authorization, action_guard_bypass,
  # custom_permission_guard_bypass) need no reading: a refusal is never
  # `true`.
  #
  # Only a refusal counts as one: an object that merely answers `code` and
  # `message` is a truthy answer like any other, and allows. A subclass of
  # AuthorizationRefusal refuses, and what it shows is read again through a
  # new refusal, so it is kept to what PermissionForge.refusal keeps.
  #
  # @api private
  module HookAnswer
    # What false and nil refuse with: no code, no message (the option's own
    # text is shown).
    NO = AuthorizationRefusal.new

    module_function

    # @param answer [Object] what the hook returned
    # @return [Boolean] whether the answer says yes
    def yes?(answer)
      answer ? !(AuthorizationRefusal === answer) : false # rubocop:disable Style/CaseEquality -- any object, a BasicObject too
    end

    # @param answer [Object] what the hook returned
    # @return [AuthorizationRefusal, nil] nil when the answer says yes; else
    #   the refusal (NO for false and nil)
    def refusal(answer)
      return if yes?(answer)
      return NO unless answer

      AuthorizationRefusal.new(answer.code, message: answer.message)
    end
  end
end
