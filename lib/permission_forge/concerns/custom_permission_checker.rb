# frozen_string_literal: true

module PermissionForge
  module Concerns
    # The custom permission check on a user (docs/custom-permissions.md).
    # Depends on PermissionCacheAccessor: the answer comes from the
    # permission hash, memoized on the instance, so after the first read a
    # check runs no query and asks no store.
    #
    # @api public
    module CustomPermissionChecker
      extend ActiveSupport::Concern

      # Whether this user holds the custom permission `key`: only an exact
      # `true` in the hash grants (a granting set holds an active row of the
      # key, and no muting set does). Nobody bypasses it, an administrator
      # included, and `custom_permission_guard_bypass` is not asked: the
      # view helper of the same name (CustomPermissionHelper) answers the
      # guard's question instead, the bypass included. A hash without the custom permission section (one the
      # build could not complete, or a cached entry of another shape)
      # denies. A key nobody declared follows
      # `config.unknown_custom_permission_strategy`.
      #
      # @example
      #   user.custom_permission?('reports.sales_dashboard.view') # => true
      #
      # @param key [String, Symbol]
      # @return [Boolean]
      # @raise [PermissionForge::UnknownCustomPermissionError] for a key nobody declared, under :raise
      def custom_permission?(key)
        name = PermissionForge::CustomPermissions.checked_key(key)
        name ? CustomPermissionChecker.held?(permissions_hash, name) : false
      end

      # Whether the hash holds an exact `true` for the declared key `name`;
      # false for a hash without the section, or of another shape. The cache
      # symbolizes the keys of the hash: only declared keys become Symbols
      # here.
      #
      # @api private
      def self.held?(hash, name)
        permissions = hash[:permissions]
        held = permissions[:custom_permissions] if permissions.is_a?(Hash)
        held.is_a?(Hash) && held[name.to_sym] == true
      end
    end
  end
end
