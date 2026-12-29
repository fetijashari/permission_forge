# frozen_string_literal: true

module PermissionForge
  # Permission definitions as a file, to carry them from one environment to
  # another: groups, Permission Sets, Resources, fields, actions, rules and
  # custom permissions, each row by uuid (docs/definitions.md). Never an id,
  # a tenant, who made or changed a row, a timestamp, a field's
  # acknowledgement, who holds a set or who is in a group.
  #
  # `export` reads the stored definitions, `parse` reads a file, `plan`
  # compares the two; none of them writes a row, an audit event or the
  # permission cache. `import` writes a file's definitions through the
  # models, in one transaction (`dry_run: true` is the plan).
  #
  # With a tenant model, `export`, `plan` and `import` read and write the
  # current tenant's rows only, and are refused (TenantRequired) when no
  # tenant is current.
  #
  # @example
  #   File.write('definitions.json', PermissionForge::Definitions.export.to_json)
  #
  #   document = PermissionForge::Definitions.parse(File.read('definitions.json'))
  #   plan = PermissionForge::Definitions.plan(document)
  #   plan.counts # => { added: 3, changed: 1, unchanged: 40, absent: 0, removed: 0, conflict: 0 }
  #   PermissionForge::Definitions.import(document, actor: 'deploy', reason: 'reviewed access model')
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

    # Raised by `export`, `plan` and `import` while `config.tenant_model` is
    # set and no tenant is current: a file never mixes tenants, a plan never
    # compares with another tenant's rows, and an import never writes them.
    #
    # @api public
    class TenantRequired < StandardError
      def initialize(message = 'Definitions are read for one tenant: set the current tenant first')
        super
      end
    end

    # An import `import` refused; nothing was written. `code` says why:
    #
    # - `:conflict` — a uuid of the file is stored under another set or Resource (a record never moves)
    # - `:locked` — a change to, under, or removing a record that is not editable (the is_editable lock), or a set
    #   moved into or out of a group that is not editable
    # - `:invalid` — the model refused the record (its validations, its callbacks, or a uniqueness the database
    #   holds); `errors` holds the model's messages
    # - `:concurrent` — another write ran at the same time: a row the plan read was removed meanwhile, or the
    #   database ended the transaction (a deadlock, a lock wait that ran out). Run the import again.
    #
    # The message names the record of the file (its kind, uuid and name) and, for a lock, the locked record. A
    # deadlock or a lock wait names no record: `kind` and `uuid` are nil.
    #
    # @api public
    class ImportRefused < StandardError
      # @return [Symbol] :conflict, :locked, :invalid or :concurrent
      attr_reader :code

      # @return [Symbol, nil] the kind of the refused record (:group, :set, :resource, :field, :action, :rule,
      #   :custom_permission); nil when no record is refused
      attr_reader :kind

      # @return [String, nil] the refused record's uuid
      attr_reader :uuid

      # @return [Array<String>] the model's messages (`:invalid`); empty otherwise
      attr_reader :errors

      # @param code [Symbol]
      # @param message [String]
      # @param kind [Symbol, nil]
      # @param uuid [String, nil]
      # @param errors [Array<String>]
      def initialize(code, message, kind:, uuid:, errors: [])
        @code = code
        @kind = kind
        @uuid = uuid
        @errors = errors.freeze
        super(message)
      end

      # The refusal of the plan entry's record: `detail` says what is wrong
      # (a sentence), or is the model's messages (an Array, `:invalid`).
      #
      # @api private
      # @param entry [Plan::Entry]
      # @param code [Symbol]
      # @param detail [String, Array<String>]
      # @return [ImportRefused]
      def self.about(entry, code, detail)
        errors = detail.is_a?(Array) ? detail : []
        text = errors.empty? ? detail : "cannot be saved: #{errors.join('; ')}"
        name = entry.name.is_a?(String) ? " #{Format.shown(entry.name)}" : ''
        new(code, "The #{entry.kind} #{Format.shown(entry.uuid)}#{name} #{text}", kind: entry.kind, uuid: entry.uuid, errors: errors)
      end

      # The refusal of an import the database stopped (a deadlock, a lock
      # wait that ran out): no record of the file is wrong.
      #
      # @api private
      # @return [ImportRefused]
      def self.concurrent
        new(:concurrent, 'Another write to the definitions ran at the same time and the database stopped the import: ' \
                         'nothing was written. Run the import again.', kind: nil, uuid: nil)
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

      # Writes a file's definitions into the current tenant, by uuid: the
      # groups and sets of the file are created or brought to the file's
      # values; under a set the file holds, Resources, fields, actions, rules
      # and custom permissions are created, changed, and removed when the
      # file does not hold them. A group or set the file does not hold is
      # left as it is, none is ever deleted, and who holds a set or belongs
      # to a group is never touched (docs/definitions.md).
      #
      # Every write goes through the models, in one transaction: validations
      # and callbacks run, each row writes its own audit event, the holders'
      # cached permissions are invalidated after the commit, and one
      # `definitions.imported` event holds the counts and the checksum. A
      # row whose file values the model would store as they are stored
      # (after its normalization) is unchanged and not saved. The
      # authorization hooks are not asked: the caller decides who may import.
      #
      # @param document [Document, String] a Document, or a file (read by `parse` first)
      # @param dry_run [Boolean] true: the plan only, nothing written
      # @param actor [Object, nil] who imports, as the other services take it: a person (a user record, decorated
      #   or not), an Audit::Actor, a Hash (type:, id:, label:), or a label (a system actor); nil keeps the actor
      #   already in force
      # @param reason [String, nil] why, for the audit events
      # @return [ImportResult]
      # @raise [ArgumentError] `document`, `dry_run`, `actor` or `reason` of another kind
      # @raise [InvalidDocument] the file is refused (`parse`), before anything is read
      # @raise [TenantRequired] tenancy is on and no tenant is current
      # @raise [ImportRefused] a conflict, a locked record, a record the model refuses, or a write that ran at the
      #   same time; nothing was written
      def import(document, dry_run: false, actor: nil, reason: nil)
        check_import_arguments(dry_run, actor, reason)
        document = parse(document) if document.is_a?(String)
        raise ArgumentError, "import takes a #{Document.name} or a String, not #{document.class}" unless document.is_a?(Document)

        tenant_required!
        return ImportResult.new(plan: Planner.new(document).call, applied: false, cache: Cache::Report.none) if dry_run

        Importer.new(document, actor: actor, reason: reason).call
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

      def check_import_arguments(dry_run, actor, reason)
        raise ArgumentError, 'dry_run: takes true or false' unless [true, false].include?(dry_run)
        raise ArgumentError, 'reason: takes a String or nil' unless reason.nil? || reason.is_a?(String)
        raise ArgumentError, 'actor: takes a person, an Audit::Actor, a Hash, a label or nil' unless import_actor?(actor)
      end

      # What Audit::Actor.coerce and a label take: nil, a label, an
      # Audit::Actor, a Hash, or a record (anything with an id: a user of
      # any class, decorated or not).
      def import_actor?(actor)
        [NilClass, String, Audit::Actor, Hash].any? { |type| actor.is_a?(type) } || actor.respond_to?(:id)
      end

      def tenant_required!
        raise TenantRequired if PermissionForge.configuration.tenant_enabled? && PermissionForge.ambient_tenant_id.nil?
      end
    end
  end
end
