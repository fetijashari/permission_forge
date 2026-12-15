# frozen_string_literal: true

module PermissionForge
  class Configuration
    # Custom permissions: permissions that belong to no model, declared with
    # `config.custom_permission` (PermissionForge::CustomPermissions). This
    # release declares them only; no Permission Set grants one and nothing
    # checks one yet.
    #
    # @api public
    module CustomPermissionSettings
      # What a check of a key nobody declared will do, once checks exist:
      #   :raise (default) — raise PermissionForge::UnknownCustomPermissionError
      #   :deny            — answer "not allowed"
      # Stored only in this release: nothing checks a custom permission yet.
      attr_accessor :unknown_custom_permission_strategy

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
      end
    end
  end
end
