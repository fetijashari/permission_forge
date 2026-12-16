# frozen_string_literal: true

module PermissionForge
  module Concerns
    # Runtime guard for host controllers that requires a custom permission
    # (docs/custom-permissions.md) before an action runs — for a controller
    # with no model behind it:
    #
    #   class SalesDashboardsController < ApplicationController
    #     include PermissionForge::Concerns::CustomPermissionGuard
    #     require_custom_permission 'reports.sales_dashboard.view'
    #     require_custom_permission 'reports.sales_dashboard.export', only: :export
    #   end
    #
    # Every declaration that covers the action must be held (each is checked
    # in turn; the first one refused raises). A denial raises
    # PermissionForge::ActionNotAuthorizedError with reason
    # :custom_permission_denied (:nil_user_denied when nobody is signed in)
    # and the key in `custom_permission`, and is
    # published as action.denied (via custom_permission_guard). The guard
    # never renders: rescue the error as for ControllerActionGuard.
    #
    # The decision itself lives in {PermissionForge::CustomPermissions::Guard}.
    #
    # @api public
    module CustomPermissionGuard
      extend ActiveSupport::Concern

      # The before_action the concern installs.
      CALLBACK = :pf_require_custom_permissions!

      included do
        # The controller's declarations (CustomPermissions::Requirement), in
        # order. Class-level only: a public instance reader would be routable
        # as a controller action.
        class_attribute :pf_custom_permission_requirements, instance_accessor: false, instance_predicate: false,
                                                            default: [].freeze

        before_action CALLBACK
        helper PermissionForge::CustomPermissionHelper if respond_to?(:helper)
      end

      class_methods do
        # Requires the custom permission `key` for this controller's actions:
        # all of them, those named by `only:`, or all but those named by
        # `except:`. Subclasses inherit the declarations; a subclass adds its
        # own. The key is checked now, when the controller loads.
        #
        # @param key [String, Symbol] a declared custom permission key
        # @param only [String, Symbol, Array, nil] the actions it covers alone
        # @param except [String, Symbol, Array, nil] the actions it leaves out
        # @return [PermissionForge::CustomPermissions::Requirement]
        # @raise [ArgumentError] for a malformed key, only: and except: together, or an empty action list
        # @raise [PermissionForge::UnknownCustomPermissionError] for a key nobody declared, under
        #   `unknown_custom_permission_strategy = :raise` (the default)
        def require_custom_permission(key, only: nil, except: nil)
          requirement = PermissionForge::CustomPermissions::Requirement.new(key, only: only, except: except)
          self.pf_custom_permission_requirements = [*pf_custom_permission_requirements, requirement].freeze
          requirement
        end
      end

      private

      # @raise [PermissionForge::ActionNotAuthorizedError] when the current
      #   user does not hold a custom permission the action requires
      def pf_require_custom_permissions!
        actions = self.class.action_methods
        all = self.class.pf_custom_permission_requirements
        pf_check_custom_permission_actions!(all, actions)
        requirements = all.select { |requirement| requirement.applies_to?(action_name, actions) }
        return if requirements.empty?

        user = PermissionForge.current_user
        requirements.each { |requirement| pf_require_custom_permission!(requirement.key, user) }
      end

      # An `only:` or `except:` naming an action the controller does not
      # have is a typo that would leave an action open. Under Rails'
      # `raise_on_missing_callback_actions` it raises, as Rails does for a
      # callback's own `only:`; otherwise the requirement covers every action
      # (Requirement#applies_to?), so the typo refuses rather than opens.
      #
      # @raise [AbstractController::ActionNotFound]
      def pf_check_custom_permission_actions!(requirements, actions)
        return unless self.class.respond_to?(:raise_on_missing_callback_actions) && self.class.raise_on_missing_callback_actions

        requirements.each do |requirement|
          missing = requirement.missing_actions(actions).first
          next unless missing

          raise AbstractController::ActionNotFound.new(
            "The #{missing} action could not be found for require_custom_permission #{requirement.key.inspect} " \
            "in #{self.class.name}", self, missing
          )
        end
      end

      def pf_require_custom_permission!(key, user)
        decision = PermissionForge::CustomPermissions::Guard.call(key: key, user: user, controller: self)
        return pf_custom_permission_allowed(decision, user) if decision.allowed?

        pf_custom_permission_denied(decision, user)
        raise PermissionForge::ActionNotAuthorizedError.new(
          resource: nil, action: nil, controller_path: controller_path, reason: decision.reason, user: user,
          custom_permission: decision.key
        )
      end

      def pf_custom_permission_allowed(decision, user)
        reason = decision.bypass_reason
        return unless reason

        PermissionForge::Audit::Runtime.bypassed(reason, model: nil, via: 'custom_permission_guard', user: user,
                                                         data: pf_custom_permission_event_data(decision))
      end

      def pf_custom_permission_denied(decision, user)
        PermissionForge::Audit::Runtime.denied(
          PermissionForge::Audit::Runtime::ACTION_DENIED, reason: decision.reason, model: nil,
                                                          via: 'custom_permission_guard', user: user,
                                                          data: pf_custom_permission_event_data(decision)
        )
      end

      def pf_custom_permission_event_data(decision)
        { 'custom_permission' => decision.key, 'controller' => controller_path, 'action_name' => action_name }
      end
    end
  end
end
