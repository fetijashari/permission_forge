# frozen_string_literal: true

module PermissionForge
  module Definitions
    # Format version 1 of a definitions file, in one place: the kinds of
    # record it holds, where each sits, and the columns of each — exported,
    # or named here as left out. The exporter writes these lists, the
    # parser reads exactly these keys, the dry run compares these columns;
    # a column the gem's tables gain is placed here in the same change (a
    # test fails while one is not), and a column a host adds to the gem's
    # tables is never exported.
    #
    # @api private
    module Format
      # The value of a file's `format` key.
      NAME = 'permission_forge/definitions'
      # The only `format_version` this release reads and writes.
      VERSION = 1
      # A file larger than this many bytes is refused before it is parsed.
      MAX_BYTES = 32 * 1024 * 1024
      # The deepest a file nests: the document, its definitions, the sets,
      # a set, its Resources, a Resource, its fields, a field.
      MAX_DEPTH = 8
      # The longest string a file holds for a column that declares no limit
      # (a PostgreSQL or SQLite `string`).
      MAX_STRING = 65_535
      # What an integer column holds (allowed_hours_start / _end).
      INTEGER_RANGE = (-(2**31))..((2**31) - 1)

      # One exported column: its name, its JSON type, and whether a file may
      # hold null for it.
      Column = Data.define(:name, :type, :null)

      # One kind of record: its name, the key of its list in the file, the
      # model it is read through (a lambda: the models are autoloaded), its
      # columns, the key of its parent's uuid in the stored row, its child
      # lists, the column a name is unique by under one parent (nil: none),
      # the references it holds to records of another kind ({key => kind})
      # and the columns of its table a file never holds.
      Kind = Data.define(:name, :key, :model, :columns, :parent_column, :children, :unique, :references, :left_out) do
        # @return [Array<String>] the exported column names
        def column_names = columns.map(&:name)

        # @return [Array<String>] every key of one record in a file
        def keys = column_names + references.keys + children
      end

      string = ->(name, null: false) { Column.new(name: name, type: :string, null: null) }
      boolean = ->(name) { Column.new(name: name, type: :boolean, null: false) }
      integer = ->(name) { Column.new(name: name, type: :integer, null: true) }

      # Columns no file holds, whatever the table: the row's id, its parent's
      # id (the file nests children under their parent, by uuid), who made
      # and changed it, and when.
      COMMON_LEFT_OUT = %w[id created_by_id updated_by_id created_at updated_at].freeze

      # Every kind of record a file holds, parents before their children.
      KINDS = [
        Kind.new(
          name: :group, key: 'groups', model: -> { PermissionSetGroup }, parent_column: nil, children: [], unique: nil,
          references: {}, left_out: COMMON_LEFT_OUT,
          columns: [string.call('uuid'), string.call('name'), string.call('description', null: true),
                    boolean.call('is_active'), boolean.call('is_editable')]
        ),
        Kind.new(
          name: :set, key: 'sets', model: -> { PermissionSet }, parent_column: nil,
          children: %w[resources custom_permissions], unique: nil, references: { 'group_uuid' => :group },
          left_out: COMMON_LEFT_OUT + %w[permission_set_group_id],
          columns: [string.call('uuid'), string.call('name'), string.call('description', null: true),
                    boolean.call('is_active'), boolean.call('is_editable'), boolean.call('is_muting'),
                    string.call('requires_session_flag', null: true), string.call('allowed_ips', null: true),
                    integer.call('allowed_hours_start'), integer.call('allowed_hours_end')]
        ),
        Kind.new(
          name: :resource, key: 'resources', model: -> { Resource }, parent_column: 'permission_set_id',
          children: %w[fields actions rules], unique: 'name', references: {},
          left_out: COMMON_LEFT_OUT + %w[permission_set_id],
          columns: [string.call('uuid'), string.call('name'), string.call('label', null: true),
                    string.call('description', null: true), boolean.call('is_active'), boolean.call('is_editable'),
                    boolean.call('read_access'), boolean.call('create_access'), boolean.call('edit_access'),
                    boolean.call('delete_access'), boolean.call('view_all'), boolean.call('modify_all')]
        ),
        # A field's "This is intended" acknowledgement is one person's
        # attestation about one set: no file carries it (a copy starts
        # without it too, Services::Clonable).
        Kind.new(
          name: :field, key: 'fields', model: -> { ResourceField }, parent_column: 'resource_id', children: [],
          unique: 'name', references: {},
          left_out: COMMON_LEFT_OUT + %w[resource_id sensitive_acknowledged_at sensitive_acknowledged_by_id],
          columns: [string.call('uuid'), string.call('name'), string.call('label'),
                    string.call('description', null: true), boolean.call('is_active'), boolean.call('is_editable'),
                    boolean.call('read_access'), boolean.call('edit_access'), boolean.call('mask_access'),
                    string.call('mask_strategy')]
        ),
        Kind.new(
          name: :action, key: 'actions', model: -> { ResourceAction }, parent_column: 'resource_id', children: [],
          unique: 'name', references: {}, left_out: COMMON_LEFT_OUT + %w[resource_id],
          columns: [string.call('uuid'), string.call('name'), string.call('label', null: true),
                    string.call('description', null: true), boolean.call('is_permitted'), boolean.call('is_active')]
        ),
        # A rule belongs to its Resource's set: the file nests it under the
        # Resource, as a copy of the set copies it (PermissionSetCloner).
        Kind.new(
          name: :rule, key: 'rules', model: -> { PermissionSetRule }, parent_column: 'resource_id', children: [],
          unique: nil, references: {}, left_out: COMMON_LEFT_OUT + %w[permission_set_id resource_id],
          columns: [string.call('uuid'), string.call('name'), string.call('failure_message', null: true),
                    string.call('join_type', null: true), string.call('field_name'), string.call('field_value'),
                    string.call('field_accessor_path', null: true), string.call('operator'),
                    boolean.call('include_nulls'), boolean.call('is_active'), boolean.call('is_editable')]
        ),
        Kind.new(
          name: :custom_permission, key: 'custom_permissions', model: -> { PermissionSetCustomPermission },
          parent_column: 'permission_set_id', children: [], unique: 'key', references: {},
          left_out: COMMON_LEFT_OUT + %w[permission_set_id],
          columns: [string.call('uuid'), string.call('key'), boolean.call('is_active')]
        )
      ].freeze

      # The kinds by name (:group, :set, ...).
      BY_NAME = KINDS.to_h { |kind| [kind.name, kind] }.freeze
      # The kinds by the key a file lists them under (groups, sets, resources, ...).
      BY_KEY = KINDS.to_h { |kind| [kind.key, kind] }.freeze

      # The top-level keys of a file.
      ROOT_KEYS = %w[checksum definitions format format_version].freeze
      # The keys of a file's `definitions`.
      DEFINITIONS_KEYS = %w[groups sets].freeze

      module_function

      # @param name [Symbol] :group, :set, :resource, :field, :action, :rule, :custom_permission
      # @return [Kind]
      def kind(name) = BY_NAME.fetch(name)

      # A value of a file as a message names it: a String cut to 80
      # characters, with every hidden character written as an escape, an
      # Integer of more than 64 bits by its size, a list or object by its
      # kind; never the whole value.
      #
      # @param value [Object]
      # @param quoted [Boolean] a String in quotes
      # @return [String]
      def shown(value, quoted: true)
        case value
        when String then shown_text(value, quoted)
        when Integer then value.bit_length > 64 ? "an integer of #{value.bit_length} bits" : value.to_s
        when Hash then 'an object'
        when Array then 'a list'
        else value.inspect
        end
      end

      # The text cut to 80 characters, with every character a message never
      # holds as it is written as `\uXXXX`: a control character (a new line,
      # an escape sequence), a format character (a direction override, a
      # zero-width one), a line or paragraph separator.
      #
      # @api private
      # @param text [String]
      # @param quoted [Boolean]
      # @return [String]
      def shown_text(text, quoted)
        text = "#{text[0, 77]}..." if text.length > 80
        text = text.inspect if quoted || !(text.encoding == Encoding::UTF_8 && text.valid_encoding?)
        text.gsub(/[\p{Cc}\p{Cf}\p{Zl}\p{Zp}]/) { |char| format('\u%04X', char.ord) }
      end

      # The kind whose record holds `kind`'s records (a set, a Resource); nil
      # for a group or a set.
      #
      # @param kind [Kind]
      # @return [Kind, nil]
      def parent_of(kind)
        case kind.parent_column
        when 'permission_set_id' then BY_NAME.fetch(:set)
        when 'resource_id' then BY_NAME.fetch(:resource)
        end
      end

      # The name of the kind whose record holds records of the kind named
      # `name` (:set, :resource); nil for a group or a set.
      #
      # @param name [Symbol]
      # @return [Symbol, nil]
      def parent_name(name) = parent_of(kind(name))&.name

      # The kinds whose lists a record of `kind` holds.
      #
      # @param kind [Kind]
      # @return [Array<Kind>]
      def children_of(kind) = kind.children.map { |key| BY_KEY.fetch(key) }

      # The columns of the kind's table no file holds: the named ones and the
      # tenant column (never in a file: a file never mixes tenants).
      #
      # @param kind [Kind]
      # @return [Array<String>]
      def left_out(kind)
        config = PermissionForge.configuration
        tenant = config.tenant_enabled? ? [config.resolved_tenant_column.to_s] : []
        kind.left_out + tenant
      end
    end
  end
end
