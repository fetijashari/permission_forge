# frozen_string_literal: true

module PermissionForge
  # Permission definitions as a file, to carry them from one environment to
  # another: groups, Permission Sets, Resources, fields, actions, rules and
  # custom permissions, each row by uuid (docs/definitions.md). Never an id,
  # a tenant, who made or changed a row, a timestamp, a field's
  # acknowledgement, who holds a set or who is in a group.
  #
  # Read-only: `export` reads the stored definitions, `parse` reads a file,
  # `plan` compares the two. None of them writes a row, an audit event or
  # the permission cache.
  #
  # With a tenant model, `export` and `plan` read the current tenant's rows
  # only, and are refused (TenantRequired) when no tenant is current.
  #
  # @example
  #   File.write('definitions.json', PermissionForge::Definitions.export.to_json)
  #
  #   document = PermissionForge::Definitions.parse(File.read('definitions.json'))
  #   plan = PermissionForge::Definitions.plan(document)
  #   plan.counts # => { added: 3, changed: 1, unchanged: 40, absent: 0, conflict: 0 }
  #
  # @api public
  module Definitions
    # A file `parse` refuses. `code` says why:
    #
    # - `:wrong_type` — not a String; or a value of the wrong JSON type, or a blank uuid
    # - `:too_large` — more than Format::MAX_BYTES bytes
    # - `:invalid_encoding` — not valid UTF-8
    # - `:malformed` — not JSON (a comment, NaN or a byte order mark included)
    # - `:too_deep` — nested deeper than the format
    # - `:duplicate_key` — a key twice in one object, at any depth (a key written with escapes as it reads)
    # - `:unknown_format` — `format` is not `permission_forge/definitions`
    # - `:unknown_format_version` — a `format_version` this release does not read
    # - `:unknown_key` / `:missing_key` — a key the format does not have, or lacks one it has
    # - `:too_long` — a string longer than its column holds, an integer outside an integer column, or a number of
    #   more than 20 characters
    # - `:duplicate_uuid` — two records of one kind with one uuid
    # - `:duplicate_name` — two Resources of one set, two fields or two actions of one Resource, or two custom
    #   permissions of one set with one name (key)
    # - `:missing_parent` — a set names a group the file does not hold
    # - `:checksum_mismatch` — the checksum is not the definitions' own
    #
    # @api public
    class InvalidDocument < StandardError
      # @return [Symbol] why the file was refused
      attr_reader :code

      # @return [String, nil] where in the file, e.g. `definitions.sets[0].resources[2].name`; nil for a refusal
      #   of the whole text (`:wrong_type` of the file itself, `:too_large`, `:invalid_encoding`, `:malformed`,
      #   `:too_deep`)
      attr_reader :path

      # @param code [Symbol]
      # @param message [String]
      # @param path [String, nil]
      def initialize(code, message, path: nil)
        @code = code
        @path = path
        super(path ? "#{message} (#{path})" : message)
      end
    end

    # Raised by `export` and `plan` while `config.tenant_model` is set and no
    # tenant is current: a file never mixes tenants, and a plan never
    # compares with another tenant's rows.
    #
    # @api public
    class TenantRequired < StandardError
      def initialize(message = 'Definitions are read for one tenant: set the current tenant first')
        super
      end
    end

    class << self
      # The stored definitions of the current tenant as a Document.
      #
      # @param sets [:all, Array<String>] every Permission Set, or the sets with these uuids (with only the
      #   groups they belong to)
      # @return [Document]
      # @raise [TenantRequired] tenancy is on and no tenant is current
      # @raise [ArgumentError] `sets` is neither `:all` nor uuids, or names a uuid no set of the tenant has
      # @raise [InvalidDocument] a stored value a file cannot hold (`code` says why; the message names the record),
      #   or a file larger than `parse` reads (`:too_large`; export fewer sets with `sets:`): an export never writes
      #   a file `parse` refuses
      def export(sets: :all)
        raise ArgumentError, 'sets: takes :all or an Array of set uuids' unless sets == :all || (sets.is_a?(Array) && sets.all?(String))

        tenant_required!
        Exporter.new(sets: sets).call
      end

      # Reads a definitions file strictly.
      #
      # @param json [String] the file
      # @return [Document]
      # @raise [InvalidDocument] the file is refused; `code` says why
      def parse(json) = Parser.new(json).call

      # The dry run: what the document would add, change and leave out,
      # compared with the current tenant's stored definitions. Writes
      # nothing.
      #
      # @param document [Document] from `parse` or `export`
      # @return [Plan]
      # @raise [TenantRequired] tenancy is on and no tenant is current
      # @raise [ArgumentError] `document` is not a Document
      def plan(document)
        raise ArgumentError, "plan takes a #{Document.name}, not #{document.class}" unless document.is_a?(Document)

        tenant_required!
        Planner.new(document).call
      end

      # A stored value as a file holds it, typed by the format's column (a
      # boolean column a database reports as an integer is still true or
      # false): a String as UTF-8.
      #
      # @api private
      # @param value [Object]
      # @param type [Symbol] the format's type: :string, :boolean or :integer
      # @return [Object]
      def stored_value(value, type)
        return value if value.nil?

        case type
        when :boolean then ActiveModel::Type::Boolean.new.cast(value)
        when :integer then ActiveModel::Type::Integer.new.cast(value)
        else utf8(value.to_s)
        end
      end

      private

      # A String the database handed over in another encoding, as UTF-8.
      # One that cannot be made UTF-8 is returned as it is: the export's
      # checks refuse it (`:invalid_encoding`) instead of writing it.
      def utf8(text)
        return text if text.encoding == Encoding::UTF_8

        text.encoding == Encoding::BINARY ? text.dup.force_encoding(Encoding::UTF_8) : text.encode(Encoding::UTF_8)
      rescue EncodingError
        text
      end

      def tenant_required!
        raise TenantRequired if PermissionForge.configuration.tenant_enabled? && PermissionForge.ambient_tenant_id.nil?
      end
    end
  end
end
