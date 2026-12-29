# frozen_string_literal: true

module PermissionForge
  # @api private
  module ApiAuthentication
    extend ActiveSupport::Concern

    included do
      before_action :verify_api_enabled!
      before_action :authenticate_api_request!
    end

    private

    def verify_api_enabled!
      return if PermissionForge.configuration.api_enabled

      head :not_found
    end

    # A refused request records api.auth_failed: who the host knows (the
    # audit actor resolver, the signed-in user), else unknown.
    #
    # api_auth answers whether the caller is authenticated: a falsy answer
    # (or a PermissionForge.refusal, HookAnswer) is a 401, so a client that
    # refreshes its credentials on 401 does so.
    # What an authenticated caller may change is the authorization lambdas'
    # decision (403). The gem cannot know the host's scheme, so it sends no
    # WWW-Authenticate of its own: one the lambda set on
    # `controller.response.headers` is kept.
    def authenticate_api_request!
      auth_check = PermissionForge.configuration.api_auth
      if auth_check.nil?
        audit_api_auth_failure('api_auth_not_configured', 401)
        return head(:unauthorized)
      end
      return if PermissionForge::HookAnswer.yes?(auth_check.call(self))

      audit_api_auth_failure('api_auth_denied', 401)
      # Runs before the request's locale is assigned (set_api_locale is a
      # later callback): the 401 says it in the request's language too
      # (through 0.14.1 always in the default locale).
      set_api_locale
      render json: { error: { status: 401, messages: I18n.t('permission_forge.api.errors.unauthorized') } }, status: :unauthorized
    end

    def audit_api_auth_failure(reason, status)
      PermissionForge::Audit::RequestContext.refused(self, 'api.auth_failed', source: 'api',
                                                                              data: { 'reason' => reason, 'status' => status })
    end
  end
end
