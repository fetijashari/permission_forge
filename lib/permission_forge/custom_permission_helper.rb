# frozen_string_literal: true

module PermissionForge
  # The view helper of custom permissions: `custom_permission?(key)` answers
  # what `require_custom_permission` would decide for the current user, so a
  # view shows a link only to the people the guarded action lets in
  # (CustomPermissions::Guard: the bypass included, a nil user refused).
  #
  # A controller that includes Concerns::CustomPermissionGuard gets it in its
  # views; add it to every view with `helper PermissionForge::CustomPermissionHelper`
  # in ApplicationController.
  #
  # @example
  #   <% if custom_permission?('reports.sales_dashboard.view') %>
  #     <%= link_to 'Sales dashboard', sales_dashboard_path %>
  #   <% end %>
  #
  # @api public
  module CustomPermissionHelper
    # @param key [String, Symbol] a declared custom permission key
    # @param user [Object, nil] defaults to PermissionForge.current_user
    # @return [Boolean]
    # @raise [PermissionForge::UnknownCustomPermissionError] for a key nobody declared, under :raise
    def custom_permission?(key, user: PermissionForge.current_user)
      view_controller = respond_to?(:controller) ? controller : nil
      PermissionForge::CustomPermissions::Guard.allowed?(key: key, user: user, controller: view_controller)
    end
  end
end
