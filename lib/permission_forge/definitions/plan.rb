# frozen_string_literal: true

module PermissionForge
  module Definitions
    # The dry run of a definitions file against the stored definitions of
    # the current tenant (`Definitions.plan`): one entry per record, matched
    # by uuid. Building it writes nothing.
    #
    # Statuses:
    # - `:added` — in the file, not stored (a uuid held only by another
    #   tenant reads exactly as one stored nowhere);
    # - `:changed` — stored under the same parent with other values: `changes`
    #   names each column, `[stored, in the file]`;
    # - `:unchanged`;
    # - `:absent` — a group or set of the tenant the file does not hold: an
    #   import leaves it as it is (it never deletes a group or a set);
    # - `:removed` — stored, not in the file, under a set or Resource the file
    #   holds (or under a Resource the import removes): an import removes it;
    # - `:conflict` — the uuid is stored under another parent (`reason`
    #   `:other_parent`): a record never moves to another set or Resource.
    #
    # @example
    #   plan = PermissionForge::Definitions.plan(PermissionForge::Definitions.parse(File.read('definitions.json')))
    #   plan.changed.each { |entry| puts "#{entry.kind} #{entry.name}: #{entry.changes.keys.join(', ')}" }
    #
    # @api public
    class Plan
      # Every status an entry can have, in the order entries are listed.
      STATUSES = %i[added changed unchanged absent removed conflict].freeze

      # One record of a plan.
      #
      # - `kind` — `:group`, `:set`, `:resource`, `:field`, `:action`, `:rule` or `:custom_permission`;
      # - `uuid`;
      # - `status` — one of STATUSES;
      # - `parent_uuid` — its set's or Resource's uuid (in the file; for a removed record, as stored); nil for a
      #   group or a set;
      # - `name` — its name (a custom permission's key);
      # - `changes` — `{ column => [stored, in the file] }` (frozen; empty unless changed); a set's group is the
      #   column `group_uuid`;
      # - `reason` — why a conflict (`:other_parent`); nil otherwise.
      #
      # @api public
      Entry = Data.define(:kind, :uuid, :status, :parent_uuid, :name, :changes, :reason)

      # @return [Array<Entry>] every entry, frozen: by kind (groups, sets, Resources, fields, actions, rules,
      #   custom permissions), the document's records by uuid (each list under its parent), then the absent and
      #   removed ones by uuid
      attr_reader :entries

      # @return [Array<Symbol>] the kinds this plan did not compare: `:custom_permission` while the custom
      #   permissions table is not there (the file's custom permissions are not listed)
      attr_reader :skipped

      # @param entries [Array<Entry>]
      # @param skipped [Array<Symbol>]
      # @api private
      def initialize(entries:, skipped:)
        @entries = entries.freeze
        @skipped = skipped.freeze
        freeze
      end

      # @param status [Symbol] one of STATUSES
      # @return [Array<Entry>] the entries with that status
      def with_status(status)
        raise ArgumentError, "Unknown status #{status.inspect} (one of #{STATUSES.join(', ')})" unless STATUSES.include?(status)

        entries.select { |entry| entry.status == status }
      end

      # @api private
      # @param kind [Symbol]
      # @param status [Symbol]
      # @return [Array<Entry>] the entries of that kind with that status
      def of(kind, status) = with_status(status).select { |entry| entry.kind == kind }

      # @return [Array<Entry>]
      def added = with_status(:added)

      # @return [Array<Entry>]
      def changed = with_status(:changed)

      # @return [Array<Entry>]
      def unchanged = with_status(:unchanged)

      # @return [Array<Entry>]
      def absent = with_status(:absent)

      # @return [Array<Entry>] what an import removes
      def removed = with_status(:removed)

      # @return [Array<Entry>]
      def conflicts = with_status(:conflict)

      # @return [Boolean] whether the file and the stored definitions differ at all
      def changes? = entries.any? { |entry| entry.status != :unchanged }

      # @return [Hash{Symbol => Integer}] how many entries have each status
      def counts = STATUSES.to_h { |status| [status, entries.count { |entry| entry.status == status }] }
    end
  end
end
