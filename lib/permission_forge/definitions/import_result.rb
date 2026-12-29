# frozen_string_literal: true

module PermissionForge
  module Definitions
    # What `Definitions.import` answers: the plan it read, whether it wrote
    # it, how many records of each kind it adds, changes and removes, and
    # what it did to the cached permissions.
    #
    # - `plan` — the Plan (the dry run) the import read;
    # - `applied` — true when the import wrote something; false for a dry run,
    #   and for an import whose plan changes nothing;
    # - `cache` — a `Cache::Outcome`: `work: false` when nothing was written;
    #   `confirmed: nil` inside a caller's transaction, whose commit runs the
    #   invalidations.
    #
    # @example
    #   result = PermissionForge::Definitions.import(File.read('definitions.json'), dry_run: true)
    #   result.counts[:resource] # => { added: 1, changed: 0, removed: 2 }
    #
    # @api public
    ImportResult = Data.define(:plan, :applied, :cache) do
      # @return [Boolean] whether the import wrote anything
      def applied? = applied == true

      # @return [Hash{Symbol => Hash{Symbol => Integer}}] per kind (`:group`, `:set`, `:resource`, `:field`,
      #   `:action`, `:rule`, `:custom_permission`), how many records the plan adds, changes and removes
      def counts
        tally = plan.entries.map { |entry| [entry.kind, entry.status] }.tally
        Format::KINDS.to_h { |kind| [kind.name, counts_of(kind.name, tally)] }
      end

      private

      def counts_of(name, tally) = %i[added changed removed].to_h { |status| [status, tally.fetch([name, status], 0)] }
    end
  end
end
