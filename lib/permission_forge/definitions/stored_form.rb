# frozen_string_literal: true

module PermissionForge
  module Definitions
    # The changed entries of a plan, compared on what the model would store:
    # the stored record with the file's values, its normalization run (the
    # model's validation callbacks, before and after, not its validations: a
    # blank label, the spacing of an IP list, ...), then compared again with
    # what is stored. So a plan and a dry run run those callbacks, a host's
    # included. A column the
    # model would store as it is stored drops out of the changes, and an
    # entry left with none is :unchanged, so a file whose values are in
    # another form than the stored one is imported once and then plans as
    # unchanged. Only the columns the file changes are compared again: a
    # column a callback changes beside them (a rename relabels a row whose
    # label was generated for the old name) is not listed. The records are
    # read in the tenant (StoredRows), changed in memory only, and never
    # saved.
    #
    # @api private
    class StoredForm
      # @param stored [StoredRows]
      # @param kind [Format::Kind]
      def initialize(stored, kind)
        @stored = stored
        @kind = kind
      end

      # @param entries [Array<Plan::Entry>] the kind's entries; only the :changed ones are compared again
      # @return [Array<Plan::Entry>]
      def call(entries)
        changed = entries.select { |entry| entry.status == :changed }
        return entries if changed.empty?

        records = records_of(changed)
        entries.map { |entry| restated(entry, records[entry.uuid]) }
      end

      private

      # The stored records of the changed entries, by uuid (a record gone
      # meanwhile is not there: its entry stays as it is, and the import
      # refuses it).
      def records_of(changed)
        ids = @stored.ids(@kind)
        @stored.of_model(@kind.model.call, changed.map { |entry| ids.fetch(entry.uuid) }).values.index_by(&:uuid)
      end

      # The entry with its columns as the model would store them; as it is
      # without a record (not changed, or gone), or when the model's
      # normalization stops (a NUL byte: the import refuses it).
      def restated(entry, record)
        columns = entry.changes.keys.reject { |key| @kind.references.key?(key) }
        return entry unless record && columns.any? && normalized?(record, entry, columns)

        changes = restated_changes(entry, record, columns)
        entry.with(status: changes.empty? ? :unchanged : :changed, changes: changes.freeze)
      end

      # Assigns the file's values and runs the model's validation callbacks,
      # before and after (not its validations); false when one stopped.
      def normalized?(record, entry, columns)
        record.assign_attributes(columns.to_h { |name| [name, entry.changes.fetch(name).last] })
        record.run_callbacks(:validation) { true }
      end

      def restated_changes(entry, record, columns)
        entry.changes.each_with_object({}) do |(name, (was, now)), changes|
          now = stored_value(record, name) if columns.include?(name)
          changes[name] = [was, now] unless was == now
        end
      end

      def stored_value(record, name)
        Definitions.stored_value(record[name], @kind.columns.find { |column| column.name == name }.type)
      end
    end
  end
end
