# frozen_string_literal: true

module PermissionForge
  module CustomPermissions
    # One `require_custom_permission` declaration of a controller: the key and
    # the actions it covers. Built, and so checked, when the controller class
    # loads: a malformed key raises ArgumentError; a well-formed key nobody
    # declared raises UnknownCustomPermissionError under
    # `unknown_custom_permission_strategy = :raise` (the default), and is
    # kept under :deny (each check then denies with a warning).
    #
    # @api private
    class Requirement
      # @return [String] the custom permission key, a frozen String
      attr_reader :key

      # @return [Array<String>, nil] the action names the requirement covers alone
      attr_reader :only

      # @return [Array<String>, nil] the action names the requirement leaves out
      attr_reader :except

      # @param key [String, Symbol]
      # @param only [String, Symbol, Array<String, Symbol>, nil]
      # @param except [String, Symbol, Array<String, Symbol>, nil]
      # @raise [ArgumentError] for a malformed key, only: and except: together, or an
      #   action list that names no action or holds anything but names
      # @raise [PermissionForge::UnknownCustomPermissionError] for a key nobody declared, under :raise
      def initialize(key, only: nil, except: nil)
        @key = self.class.checked_key(key)
        raise ArgumentError, 'require_custom_permission: give only: or except:, not both' unless only.nil? || except.nil?

        @only = self.class.action_names(only, :only)
        @except = self.class.action_names(except, :except)
        freeze
      end

      # Whether the requirement covers the controller action `action_name`.
      # An `only:` that names an action the controller does not have (a
      # typo: `only: :exprot`) would leave the action it meant open: such a
      # requirement covers every action (fail closed) when `actions` is
      # given.
      #
      # @param action_name [String, Symbol]
      # @param actions [Enumerable<String>, nil] the controller's action names
      # @return [Boolean]
      def applies_to?(action_name, actions = nil)
        name = action_name.to_s
        return only.include?(name) || (actions && missing_actions(actions).any?) if only
        return !except.include?(name) if except

        true
      end

      # The names in `only:` / `except:` that are not among `actions`.
      #
      # @param actions [Enumerable<String>] the controller's action names
      # @return [Array<String>]
      def missing_actions(actions)
        names = only || except || []
        names.reject { |name| actions.include?(name) }
      end

      # The key as the registry holds it, checked when the controller loads.
      #
      # @return [String]
      def self.checked_key(key)
        unless CustomPermissions.key?(key)
          raise ArgumentError, "require_custom_permission: #{CustomPermissions.shown(key)} is not a custom permission " \
                               'key (two or more dot-separated lower-case segments, such as reports.sales_dashboard.view)'
        end

        name = CustomPermissions.as_key(key).freeze
        return name if PermissionForge.custom_permissions.declared?(name)
        raise UnknownCustomPermissionError, name unless PermissionForge.configuration.unknown_custom_permission_strategy == :deny

        name
      end

      # `only:` / `except:` as frozen action-name Strings; nil when not given.
      # An empty list or a blank name would leave the action unguarded (or
      # guard none) without saying so: refused.
      #
      # @return [Array<String>, nil]
      def self.action_names(value, option)
        return if value.nil?

        names = Array(value)
        valid = names.any? && names.all? { |name| action_name?(name) }
        raise ArgumentError, "require_custom_permission: #{option}: must name one or more actions" unless valid

        names.map { |name| name.to_s.dup.freeze }.uniq.freeze
      end

      # A String or Symbol with something in it.
      def self.action_name?(name)
        CustomPermissions.string_like?(name) && !name.to_s.strip.empty?
      end
    end
  end
end
