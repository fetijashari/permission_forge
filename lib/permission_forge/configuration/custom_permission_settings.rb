# frozen_string_literal: true

module PermissionForge
  class Configuration
    # Custom permissions: permissions that belong to no model, declared with
    # `config.custom_permission` (PermissionForge::CustomPermissions), held
    # by Permission Sets and checked with `user.custom_permission?(key)`.
    #
    # @api public
    module CustomPermissionSettings
      # What a check (`user.custom_permission?`, `PermissionForge.custom_permission?`)
      # of a key nobody declared does:
      #   :raise (default) — raise PermissionForge::UnknownCustomPermissionError
      #   :deny            — answer false, with a warning in the log
      attr_accessor :unknown_custom_permission_strategy

      # Lambda(user, controller, key) returning true to let a request past
      # `require_custom_permission` (Concerns::CustomPermissionGuard) without
      # the custom permission, e.g. ->(user, _controller, _key) { user.admin? }.
      # Default: nil (nobody is let past). `action_guard_bypass` is not asked
      # by that guard: this is its own opt-in. Asked only with a signed-in
      # user; only an exact true lets the request through, and a lambda that
      # raises counts as no bypass. `user.custom_permission?` never asks it.
      attr_accessor :custom_permission_guard_bypass

      # Declares a custom permission. Declarations accumulate, in order, from
      # every `PermissionForge.configure` block (an engine's too). They are
      # code, not settings: they are kept outside the configuration, so
      # `PermissionForge.reset!` keeps them. Declaring a key again with the
      # same arguments is no change (a `to_prepare` block that runs again);
      # with other arguments it raises.
      #
      # @param key [String, Symbol] dotted, lower case: `reports.sales_dashboard.view`
      #   (two or more segments, at most 100 characters, no `label` or `description` segment after the first)
      # @param label [String, nil] the label shown when the host's locale has none
      # @param description [String, nil] the description shown when the host's locale has none
      # @param category [String, nil] the group it is listed under
      # @return [PermissionForge::CustomPermissions::Entry] the declared entry
      # @raise [PermissionForge::ConfigurationError] for a malformed key, a key declared with other arguments,
      #   or a label, description or category that is not a String
      def custom_permission(key, label: nil, description: nil, category: nil)
        CustomPermissions.add(CustomPermissions::Entry.new(key:, label:, description:, category:))
      end

      # Sets this group's defaults; called from Configuration#initialize.
      # @return [void]
      # @api private
      def set_custom_permission_defaults
        @unknown_custom_permission_strategy = :raise
        @custom_permission_guard_bypass = nil
      end
    end
  end
end
