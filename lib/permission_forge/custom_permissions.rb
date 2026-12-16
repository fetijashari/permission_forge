# frozen_string_literal: true

module PermissionForge
  # Raised by `PermissionForge.custom_permissions.fetch` for a key no
  # `config.custom_permission` declared. The gem has no common error base
  # class, so this is an ArgumentError (as Audit::EventCatalog::UnknownEventError).
  #
  # @api public
  class UnknownCustomPermissionError < ArgumentError
    # @return [String] the key that was asked for
    attr_reader :key

    # @param key [Object] the key that was asked for
    def initialize(key)
      @key = CustomPermissions.as_key(key) || (Kernel === key ? key.to_s : '') # rubocop:disable Style/CaseEquality -- a BasicObject has no is_a?
      super("Unknown custom permission #{CustomPermissions.shown(key)}: declare it with config.custom_permission in an initializer")
    end
  end

  # Custom permissions: permissions that belong to no model ("may view the
  # sales dashboard"), declared in an initializer with
  # `config.custom_permission` and read through `PermissionForge.custom_permissions`.
  #
  # Declarations are code, not settings: they live here, outside the
  # Configuration, so `PermissionForge.reset!` keeps them;
  # `PermissionForge.reset_custom_permissions!` forgets them (tests).
  #
  # A Permission Set holds them as rows of its own (the custom permissions
  # table); a user's permission hash carries what they add up to, and
  # `user.custom_permission?(key)` / `PermissionForge.custom_permission?`
  # check one (docs/custom-permissions.md).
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

    # Segment names a key may not use after its first segment: the
    # translation of a key is looked up at `<key>.label` / `<key>.description`,
    # so a key ending in (or passing through) one of them would take another
    # key's translation.
    RESERVED_SEGMENTS = %w[label description].freeze

    # Where a host translates a key's label and description:
    # `permission_forge.custom_permissions.<key>.label` / `.description`,
    # each dot of the key a level of the locale file.
    I18N_SCOPE = %i[permission_forge custom_permissions].freeze

    # What I18n answers when the host has no translation: never shown.
    MISSING = Object.new.freeze

    # How many characters of a key or value an error message quotes.
    SHOWN_LENGTH = 120

    # Guards the registry swap.
    MUTEX = Mutex.new
    private_constant :MISSING, :MUTEX

    class << self
      # Whether `value` is a well-formed key: a String or a Symbol, valid
      # ASCII, at most MAX_KEY_LENGTH characters, in KEY_FORMAT, with no
      # reserved segment after the first. Never raises.
      #
      # @param value [Object]
      # @return [Boolean]
      def key?(value)
        text = as_key(value) or return false
        return false unless text.valid_encoding? && text.ascii_only? && text.length <= MAX_KEY_LENGTH
        return false unless KEY_FORMAT.match?(text)

        text.split('.').drop(1).none? { |segment| RESERVED_SEGMENTS.include?(segment) }
      end

      # The key as stored: a plain frozen String.
      #
      # @param value [String, Symbol]
      # @return [String]
      # @raise [PermissionForge::ConfigurationError] for a malformed key
      def key!(value)
        return String.new(as_key(value)).freeze if key?(value)

        raise PermissionForge::ConfigurationError,
              "custom permission key #{shown(value)} is malformed: it must be two or more dot-separated segments of " \
              'lower-case letters, digits and underscores, each starting with a letter (reports.sales_dashboard.view), ' \
              "at most #{MAX_KEY_LENGTH} characters, with no #{RESERVED_SEGMENTS.join(' or ')} segment after the first"
      end

      # A key asked for, as the String it is stored under; nil for anything
      # but a String or a Symbol (a BasicObject included: the class is asked,
      # never the value).
      #
      # @param value [Object]
      # @return [String, nil]
      # @api private
      def as_key(value)
        if String === value then String.new(value) # rubocop:disable Style/CaseEquality -- any object answers
        elsif Symbol === value then value.name # rubocop:disable Style/CaseEquality -- any object answers
        end
      end

      # Whether `value` is a String or a Symbol, asked of the classes so any
      # object (a BasicObject too) answers.
      #
      # @api private
      def string_like?(value)
        String === value || Symbol === value # rubocop:disable Style/CaseEquality -- a BasicObject has no is_a?
      end

      # A declared text: a plain frozen String (never an html_safe buffer),
      # or nil for none (nil or blank).
      #
      # @return [String, nil]
      # @raise [PermissionForge::ConfigurationError] for anything but a String or nil
      # @api private
      def text!(key, name, value)
        return nil if NilClass === value # rubocop:disable Style/CaseEquality -- a BasicObject has no nil?
        unless String === value # rubocop:disable Style/CaseEquality -- a BasicObject has no is_a?
          raise PermissionForge::ConfigurationError,
                "custom permission #{shown(key)}: #{name} must be a String or nil; got #{shown(value)}"
        end

        plain_text(value)
      end

      # `value` as a plain frozen String when it is a String with something
      # in it (an html_safe buffer loses its flag), else nil.
      #
      # @return [String, nil]
      # @api private
      def plain_text(value)
        String.new(value).freeze if String === value && !value.strip.empty? # rubocop:disable Style/CaseEquality -- any object answers
      end

      # `value` quoted for an error message, cut to SHOWN_LENGTH characters.
      #
      # @return [String]
      # @api private
      def shown(value)
        quoted = string_like?(value) ? as_key(value).inspect : inspected(value)
        return quoted if quoted.length <= SHOWN_LENGTH + 2

        "#{quoted[0, SHOWN_LENGTH]}…"
      end

      # `value.inspect`; "#<ClassName>" when it has none or it raises.
      #
      # @return [String]
      # @api private
      def inspected(value)
        text = value.inspect if Kernel === value # rubocop:disable Style/CaseEquality -- a BasicObject has no inspect
        String === text ? text : placeholder(value) # rubocop:disable Style/CaseEquality -- any object answers
      rescue StandardError
        placeholder(value)
      end

      # "#<ClassName>", read past anything the object or its class overrides.
      #
      # @return [String]
      # @api private
      def placeholder(value)
        "#<#{Module.instance_method(:name).bind_call(Kernel.instance_method(:class).bind_call(value)) || 'anonymous'}>"
      rescue StandardError
        '#<BasicObject>'
      end

      # The key a check asks about, as the hash holds it: the declared key
      # (a frozen String). A key nobody declared follows
      # `config.unknown_custom_permission_strategy`: :raise raises, :deny
      # logs a warning and answers nil (the check denies).
      #
      # @param key [String, Symbol]
      # @return [String, nil] nil: deny
      # @raise [PermissionForge::UnknownCustomPermissionError] for a key nobody declared, under :raise
      # @api private
      def checked_key(key)
        declared = declared_key(key)
        return declared if declared

        PermissionForge::Warnings.emit(:unknown_custom_permission,
                                       "a check asked for the custom permission #{shown(key)}, which no " \
                                       'config.custom_permission declares: denied (unknown_custom_permission_strategy = :deny).')
        nil
      end

      # The declared key (a frozen String), nil for a key nobody declared
      # under `unknown_custom_permission_strategy = :deny`; a key nobody
      # declared raises under :raise. Says nothing itself: each caller
      # decides whether an undeclared key is worth a warning.
      #
      # @param key [String, Symbol]
      # @return [String, nil]
      # @raise [PermissionForge::UnknownCustomPermissionError] for a key nobody declared, under :raise
      # @api private
      def declared_key(key)
        return as_key(key) if registry.declared?(key)
        raise UnknownCustomPermissionError, key unless PermissionForge.configuration.unknown_custom_permission_strategy == :deny

        nil
      end

      # The registry; read it through `PermissionForge.custom_permissions`.
      #
      # @return [Registry]
      # @api private
      def registry
        @registry || Registry::EMPTY
      end

      # Adds `entry`: a new registry, swapped in under MUTEX. An identical
      # entry for a declared key is no change.
      #
      # @param entry [Entry]
      # @return [Entry] the entry the registry holds for the key
      # @raise [PermissionForge::ConfigurationError] when the key is declared with other arguments
      # @api private
      def add(entry)
        MUTEX.synchronize do
          current = registry
          return current.fetch(entry.key) if current.declared?(entry.key) && current.fetch(entry.key) == entry

          @registry = current.with(entry)
          entry
        end
      end

      # Forgets every declaration (tests).
      #
      # @return [void]
      # @api private
      def reset!
        MUTEX.synchronize { @registry = nil }
      end
    end

    # One declared custom permission: a frozen value object. `label` and
    # `description` answer the host's translation for the locale first, else
    # the text given to `config.custom_permission` (`declared_label`,
    # `declared_description`); the label of a key with neither is the key.
    #
    # A plain class rather than `Data`: every way to build one goes through
    # `initialize`, which checks every argument (on Ruby 3.2 `Data#with`
    # builds a copy without calling `initialize`, Ruby bug #19259), a later optional member is one keyword with
    # a default, and `to_h` answers what `label` and `description` answer.
    #
    # @api public
    class Entry
      # @return [String] the key, frozen
      attr_reader :key
      # @return [String, nil] the label given to `config.custom_permission`
      attr_reader :declared_label
      # @return [String, nil] the description given to `config.custom_permission`
      attr_reader :declared_description
      # @return [String, nil] the category given to `config.custom_permission`
      attr_reader :category

      # @param key [String, Symbol]
      # @param label [String, nil]
      # @param description [String, nil]
      # @param category [String, nil]
      # @raise [PermissionForge::ConfigurationError] for a malformed key or a text that is not a String
      # @api private
      def initialize(key:, label: nil, description: nil, category: nil)
        @key = CustomPermissions.key!(key)
        @declared_label = CustomPermissions.text!(@key, :label, label)
        @declared_description = CustomPermissions.text!(@key, :description, description)
        @category = CustomPermissions.text!(@key, :category, category)
        freeze
      end

      # @param locale [Symbol, String, nil] the locale to translate into (default: I18n.locale)
      # @return [String] the host's translation, else the declared label, else the key
      # @raise [I18n::InvalidLocale] for a locale I18n does not have (as I18n.t does)
      def label(locale: nil)
        translated(:label, locale) || declared_label || key
      end

      # @param locale [Symbol, String, nil] the locale to translate into (default: I18n.locale)
      # @return [String, nil] the host's translation, else the declared description
      # @raise [I18n::InvalidLocale] for a locale I18n does not have (as I18n.t does)
      def description(locale: nil)
        translated(:description, locale) || declared_description
      end

      # @param locale [Symbol, String, nil] the locale to translate into (default: I18n.locale)
      # @return [Hash{Symbol => String, nil}] key, label and description as resolved for the locale, category
      def to_h(locale: nil)
        { key: key, label: label(locale: locale), description: description(locale: locale), category: category }
      end

      # Two entries are equal when they were declared with the same arguments.
      #
      # @return [Boolean]
      def ==(other)
        Entry === other && declaration == other.declaration # rubocop:disable Style/CaseEquality -- any object answers
      end
      alias eql? ==

      # @return [Integer]
      def hash = declaration.hash

      # @return [String]
      def inspect = "#<#{self.class.name} #{key}>"

      # Refused: an entry is declared in code, never loaded from bytes (a
      # loaded copy would skip `initialize`'s checks and come back unfrozen).
      #
      # @raise [TypeError]
      def marshal_dump
        raise TypeError, "#{self.class.name} cannot be marshaled: declare it with config.custom_permission"
      end

      protected

      # What was declared, for equality.
      def declaration = [key, declared_label, declared_description, category]

      private

      # A plain frozen String the host's locale holds for the key; nil for
      # none (a missing key, a blank text, or a key that names a subtree).
      #
      # `resolve: false`: a Symbol (an I18n link) or a Proc the host stored is
      # not followed, so it is no translation rather than a missing link
      # handed to the app's missing-translation handler. A text holding a
      # reserved I18n key (`%{scope}`) is no translation either: I18n refuses
      # to return it.
      def translated(attribute, locale)
        CustomPermissions.plain_text(
          I18n.t(attribute, scope: [*I18N_SCOPE, *key.split('.')], locale: locale || I18n.locale, default: MISSING, resolve: false)
        )
      rescue I18n::ReservedInterpolationKey
        nil
      end
    end

    # The declared custom permissions, in declaration order: a frozen,
    # read-only object. Only the gem builds one (`new` is private); a
    # declaration swaps in a new registry, nothing changes one in place.
    #
    # @api public
    class Registry
      include Enumerable

      private_class_method :new

      # @param entries [Array<Entry>]
      # @raise [ArgumentError] for anything but an Entry
      # @raise [PermissionForge::ConfigurationError] for a key declared twice
      # @api private
      def initialize(entries)
        @entries = Registry.checked(entries).freeze
        @index = Registry.index_of(@entries)
        @by_category = @entries.group_by(&:category).transform_values(&:freeze).freeze
        freeze
      end

      # `entries` as a new Array, when every one is an Entry.
      #
      # @return [Array<Entry>]
      # @raise [ArgumentError] for anything but an Entry
      # @api private
      def self.checked(entries)
        bad = entries.find { |entry| !sound?(entry) }
        raise ArgumentError, "a custom permission registry holds Entry objects only; got #{CustomPermissions.shown(bad)}" if bad

        entries.dup
      end

      # Whether `entry` is what Entry.new builds: an Entry of the class
      # itself (a subclass could answer another key), frozen, without
      # singleton methods, whose key and texts are plain frozen Strings (or
      # nil for a text, so none can be changed later), and which equals an
      # Entry built again from its own values (so every check of
      # Entry#initialize holds: an object made with allocate,
      # instance_variable_set or YAML/Marshal loading and then frozen fails
      # unless its values are exactly what the constructor stores).
      #
      # @api private
      def self.sound?(entry)
        built_shape?(entry) && rebuilds?(entry)
      end

      # An Entry of the class itself, frozen, without singleton methods,
      # whose key and texts are frozen Strings (the key never nil).
      #
      # @api private
      def self.built_shape?(entry)
        return false unless Entry === entry && entry.instance_of?(Entry) && entry.frozen? # rubocop:disable Style/CaseEquality -- any object answers
        return false unless entry.singleton_methods.empty?

        values = [entry.key, entry.declared_label, entry.declared_description, entry.category]
        !values.first.nil? && values.all? { |value| frozen_text?(value) }
      end

      # Whether Entry.new, given the entry's own values, builds an equal entry.
      #
      # @api private
      def self.rebuilds?(entry)
        entry == Entry.new(key: entry.key, label: entry.declared_label, description: entry.declared_description, category: entry.category)
      rescue PermissionForge::ConfigurationError
        false
      end

      # nil, or a frozen String of the class itself.
      #
      # @api private
      def self.frozen_text?(value)
        NilClass === value || (String === value && value.instance_of?(String) && value.frozen?) # rubocop:disable Style/CaseEquality -- any object answers
      end

      # The entries by key, frozen.
      #
      # @return [Hash{String => Entry}]
      # @raise [PermissionForge::ConfigurationError] for a key declared twice
      # @api private
      def self.index_of(entries)
        entries.each_with_object({}) do |entry, index|
          key = entry.key
          raise PermissionForge::ConfigurationError, "custom permission #{CustomPermissions.shown(key)} is declared twice" if index.key?(key)

          index[key] = entry
        end.freeze
      end

      # This registry and `entry`, as a new registry.
      #
      # @param entry [Entry]
      # @return [Registry]
      # @raise [PermissionForge::ConfigurationError] when the key is declared already
      # @api private
      def with(entry)
        self.class.__send__(:new, [*@entries, entry])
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

      # Refused: a registry is built from declarations in code, never loaded
      # from bytes (a loaded copy would come back unfrozen).
      #
      # @raise [TypeError]
      def marshal_dump
        raise TypeError, "#{self.class.name} cannot be marshaled: it is built from config.custom_permission declarations"
      end

      # No custom permission declared.
      EMPTY = new([])
    end
  end
end
