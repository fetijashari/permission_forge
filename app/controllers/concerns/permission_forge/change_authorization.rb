module PermissionForge
  # Asks `config.admin_change_authorization` before a change to what a
  # Permission Set or Permission Set Group contains — its header, mode and
  # conditions, its Resources, fields, actions and record rules, a copy or a
  # deletion — in the HTML admin and in the API (there after
  # `api_action_authorization` and the editable lock). Who holds a set stays
  # with `admin_assignment_authorization` (AssignmentAuthorization): this hook
  # is never asked for an assignment or a membership.
  #
  #   config.admin_change_authorization = lambda { |controller, action, record|
  #     admin = PermissionForge.current_user
  #     admin&.admin? && !(action == :switch_mode && record.permission_set_users.exists?(user_id: admin.id))
  #   }
  #
  # The lambda receives (controller, action, record):
  #   controller — the admin or API controller handling the request
  #   action     — one of ACTIONS
  #   record     — the record changed: a PermissionSet, PermissionSetGroup,
  #                Resource, ResourceField, ResourceAction or
  #                PermissionSetRule. For :create, the new record, not saved
  #                (`new_record?` is true; its parent's key is set, so
  #                `record.permission_set` / `record.resource` read the
  #                container); the gem never saves that object. For :add_set
  #                and :remove_set, the group whose list of sets changes.
  # A truthy answer allows; nil (no lambda) allows everything. A refused
  # request changes nothing, so it writes no change event, and is recorded
  # (admin.auth_failed / api.auth_failed); a raising lambda raises (the
  # request fails, nothing changes).
  #
  # @api private
  module ChangeAuthorization
    extend ActiveSupport::Concern

    ACTIONS = %i[create update destroy clone switch_mode change_conditions sync generate_fields acknowledge
                 apply_recommendation toggle add_set remove_set].freeze
    # A Permission Set's activation conditions: an API update that changes
    # one is also a :change_conditions.
    CONDITION_ATTRIBUTES = %w[requires_session_flag allowed_ips allowed_hours_start allowed_hours_end].freeze

    included do
      class_attribute :pf_change_actions, instance_writer: false, default: {}.freeze
    end

    class_methods do
      # Asks the hook before each listed controller action, after the
      # callbacks declared before this call (the record lookups and the
      # editable lock). The controller answers #pf_change_record(action) and
      # #pf_change_refused_path.
      #
      # @param actions [Hash{Symbol=>Symbol}] controller action => ACTIONS entry
      # @return [void]
      # @raise [ArgumentError] for an entry outside ACTIONS
      def pf_authorize_changes(**actions)
        unknown = actions.values - ACTIONS
        raise ArgumentError, "unknown change actions #{unknown.inspect}" if unknown.any?

        self.pf_change_actions = pf_change_actions.merge(actions.transform_keys(&:to_s)).freeze
        before_action :pf_authorize_change!, only: actions.keys
      end
    end

    private

    # @param action [Symbol] one of ACTIONS
    # @param record [ActiveRecord::Base] see the module comment
    # @return [Boolean]
    def pf_change_allowed?(action, record)
      raise ArgumentError, "unknown change action #{action.inspect}" unless ACTIONS.include?(action)

      hook = PermissionForge.configuration.admin_change_authorization
      return true unless hook

      hook.call(self, action, record) ? true : false
    end

    # HTML admin: the before_action of pf_authorize_changes (a refusal
    # redirects, which halts the chain).
    def pf_authorize_change!
      action = pf_change_action(pf_change_actions.fetch(action_name))
      pf_change_refused?(action, pf_change_record(action), pf_change_refused_path)
      nil
    end

    # The action the hook is asked; a controller whose action may also
    # create (a field without a row) overrides it.
    def pf_change_action(action) = action

    # HTML admin: true (after redirecting with an alert) when the hook
    # refuses, so nothing runs. The refusal is recorded (admin.auth_failed).
    def pf_change_refused?(action, record, path)
      return false if pf_change_allowed?(action, record)

      pf_audit_refused('admin.auth_failed', **PermissionForge::Audit::Refusals.change(record, action: action))
      redirect_to path, alert: t('permission_forge.flash.change_not_authorized')
      true
    end

    # API: true (after rendering a 403) when the hook refuses the action, or
    # any of a list of them. The refusal is recorded (api.auth_failed).
    def pf_change_refused_api?(actions, record)
      action = Array(actions).find { |candidate| !pf_change_allowed?(candidate, record) }
      return false unless action

      pf_audit_refused('api.auth_failed', **PermissionForge::Audit::Refusals.change(record, action: action))
      render_not_authorized(I18n.t('permission_forge.api.errors.change_not_authorized'))
      true
    end

    # What an API update of a Permission Set asks besides :update, before
    # it is applied: a change of mode is also a :switch_mode, of a condition
    # a :change_conditions (each value cast as the set would store it).
    #
    # @param permission_set [PermissionForge::PermissionSet] the stored set
    # @param attrs [Hash] the request's attributes
    # @return [Array<Symbol>]
    def pf_set_update_actions(permission_set, attrs)
      requested = attrs.to_h.stringify_keys.slice('is_muting', *CONDITION_ATTRIBUTES)
      probe = PermissionForge::PermissionSet.new(requested)
      changed = requested.keys.reject { |name| probe[name] == permission_set[name] }
      actions = []
      actions << :switch_mode if changed.include?('is_muting')
      actions << :change_conditions if changed.intersect?(CONDITION_ATTRIBUTES)
      actions
    end
  end
end
