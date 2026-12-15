# frozen_string_literal: true

module PermissionForge
  # Raised by `PermissionForge.custom_permissions.fetch` for a key no
  # `config.custom_permission` declared.
  #
  # @api public
  class UnknownCustomPermissionError < ArgumentError
    # @return [String] the key that was asked for
    attr_reader :key

    # @param key [Object] the key that was asked for
    def initialize(key)
      @key = key.to_s
      super("Unknown custom permission #{key.inspect}: declare it with config.custom_permission in the PermissionForge initializer")
    end
  end

  # Custom permissions: permissions that belong to no model ("may view the
  # sales dashboard"), declared in the initializer with
  # `config.custom_permission` and read through `PermissionForge.custom_permissions`.
  #
  # This release declares them only: no Permission Set grants one yet and
  # nothing checks one (docs/custom-permissions.md).
  #
  # @example
  #   PermissionForge.configure do |config|
  #     config.custom_permission 'reports.sales_dashboard.view', label: 'View sales dashboard', category: 'Reports'
  #   end
  #   PermissionForge.custom_permissions.declared?('reports.sales_dashboard.view') # => true
  #
  # @api public
  module CustomPermissions
    # A key: two or more dot-separated segments, each a lower-case letter
    # followed by lower-case letters, digits or underscores.
    KEY_FORMAT = /\A[a-z][a-z0-9_]*(\.[a-z][a-z0-9_]*)+\z/

    # The longest key, in characters.
    MAX_KEY_LENGTH = 100

    # Where a host translates a key's label and description:
    # `permission_forge.custom_permissions.<key>.label` / `.description`,
    # each dot of the key a level of the locale file.
    I18N_SCOPE = %i[permission_forge custom_permissions].freeze

    # What I18n answers when the host has no translation: never shown.
    MISSING = Object.new.freeze

    class << self
      # Whether `value` is a well-formed key (a String or a Symbol).
      #
      # @param value [Object]
      # @return [Boolean]
      def key?(value)
        text = as_key(value) or return false

        text.length <= MAX_KEY_LENGTH && KEY_FORMAT.match?(text)
      end

      # The key as stored: a frozen String.
      #
      # @param value [String, Symbol]
      # @return [String]
      # @raise [PermissionForge::ConfigurationError] for a malformed key
      def key!(value)
        return -value.to_s if key?(value)

        raise PermissionForge::ConfigurationError,
              "custom permission key #{value.inspect} is malformed: it must be two or more dot-separated segments of " \
              'lower-case letters, digits and underscores, each starting with a letter (reports.sales_dashboard.view), ' \
              "at most #{MAX_KEY_LENGTH} characters"
      end

      # A key asked for, as the String it is stored under; nil for anything
      # but a String or a Symbol.
      #
      # @param value [Object]
      # @return [String, nil]
      # @api private
      def as_key(value)
        value.to_s if value.is_a?(String) || value.is_a?(Symbol)
      end

      # A declared text: a frozen String, or nil for none (nil or blank).
      #
      # @return [String, nil]
      # @raise [PermissionForge::ConfigurationError] for anything but a String or nil
      # @api private
      def text!(key, name, value)
        return nil if value.nil?
        unless value.is_a?(String)
          raise PermissionForge::ConfigurationError,
                "custom permission #{key.inspect}: #{name} must be a String or nil; got #{value.inspect}"
        end

        present_text(-value)
      end

      # `value` when it is a String with something in it, else nil.
      #
      # @return [String, nil]
      # @api private
      def present_text(value)
        value if value.is_a?(String) && !value.strip.empty?
      end
    end

    # One declared custom permission: a frozen value object (key, label,
    # description, category). `label` and `description` answer the host's
    # translation for the locale first, else the text given to
    # `config.custom_permission` (`declared_label`, `declared_description`);
    # the label of a key with neither is the key itself.
    #
    # @!attribute [r] key
    #   @return [String] the key, frozen
    # @!attribute [r] declared_label
    #   @return [String, nil] the label given to `config.custom_permission`
    # @!attribute [r] declared_description
    #   @return [String, nil] the description given to `config.custom_permission`
    # @!attribute [r] category
    #   @return [String, nil] the category given to `config.custom_permission`
    #
    # @api public
    Entry = Data.define(:key, :declared_label, :declared_description, :category) do
      # Builds an entry from a declaration, checking every argument.
      #
      # @param key [String, Symbol]
      # @param texts [Hash] label:, description:, category: (each a String or nil)
      # @return [Entry]
      # @raise [PermissionForge::ConfigurationError] for a malformed key or a text that is not a String
      def self.declare(key, **texts)
        key = CustomPermissions.key!(key)
        label, description, category = %i[label description category].map { |name| CustomPermissions.text!(key, name, texts[name]) }
        new(key: key, declared_label: label, declared_description: description, category: category)
      end

      # @param locale [Symbol, String, nil] the locale to translate into (default: I18n.locale)
      # @return [String] the host's translation, else the declared label, else the key
      def label(locale: nil)
        translated(:label, locale) || declared_label || key
      end

      # @param locale [Symbol, String, nil] the locale to translate into (default: I18n.locale)
      # @return [String, nil] the host's translation, else the declared description
      def description(locale: nil)
        translated(:description, locale) || declared_description
      end

      private

      # A String the host's locale holds for the key, nil for none (a
      # missing key, a blank text, or a key that names a subtree).
      def translated(attribute, locale)
        CustomPermissions.present_text(
          I18n.t(attribute, scope: [*I18N_SCOPE, *key.split('.')], locale: locale || I18n.locale, default: MISSING)
        )
      end
    end

    # The declared custom permissions, in declaration order: a frozen,
    # read-only object. A declaration returns a new registry
    # (`Configuration#custom_permission`); nothing changes one in place.
    #
    # @api public
    class Registry
      include Enumerable

      # @param entries [Array<Entry>]
      # @raise [PermissionForge::ConfigurationError] for a key declared twice
      def initialize(entries = [])
        @entries = entries.dup.freeze
        @index = @entries.each_with_object({}) do |entry, index|
          raise PermissionForge::ConfigurationError, "custom permission #{entry.key.inspect} is declared twice" if index.key?(entry.key)

          index[entry.key] = entry
        end.freeze
        @by_category = @entries.group_by(&:category).transform_values(&:freeze).freeze
        freeze
      end

      # This registry and `entry`, as a new registry.
      #
      # @param entry [Entry]
      # @return [Registry]
      # @raise [PermissionForge::ConfigurationError] when the key is declared already
      # @api private
      def with(entry)
        self.class.new([*@entries, entry])
      end

      # @param key [String, Symbol]
      # @return [Boolean] whether `key` was declared
      def declared?(key)
        @index.key?(CustomPermissions.as_key(key))
      end

      # @param key [String, Symbol]
      # @return [Entry]
      # @raise [PermissionForge::UnknownCustomPermissionError] for a key nobody declared
      def fetch(key)
        raise UnknownCustomPermissionError, key unless declared?(key)

        @index.fetch(CustomPermissions.as_key(key))
      end

      # Yields each entry in declaration order.
      #
      # @yieldparam entry [Entry]
      # @return [Registry, Enumerator]
      def each(&)
        return enum_for(:each) { size } unless block_given?

        @entries.each(&)
        self
      end

      # @return [Array<String>] the keys, in declaration order
      def keys = @index.keys

      # @return [Integer] how many custom permissions were declared
      def size = @entries.size

      # @return [Boolean] whether none was declared
      def empty? = @entries.empty?

      # The entries grouped by category (nil: declared without one), the
      # categories in the order they were first declared, the entries in
      # declaration order.
      #
      # @return [Hash{String, nil => Array<Entry>}] frozen
      attr_reader :by_category

      # @return [String]
      def inspect = "#<#{self.class.name} #{keys.inspect}>"

      # No custom permission declared: what a new Configuration starts with.
      EMPTY = new
    end
  end
end
