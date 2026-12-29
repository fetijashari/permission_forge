# frozen_string_literal: true

module PermissionForge
  module Definitions
    # Builds the Plan of `Definitions.plan` and `Definitions.import`: every
    # record of the document matched by uuid with the current tenant's stored
    # rows (StoredRows, all sets: one query per kind), compared column by
    # column (a changed one again on what its model would store:
    # StoredForm), and every stored record the file does not hold, with
    # what an import does to it (`:absent`: left as it is; `:removed`).
    # Reads only. The dry run and the import read this one plan.
    #
    # @api private
    class Planner
      # @return [Hash{Symbol => Hash{String => Hash}}] the document's records, by kind and uuid (filled by #call)
      attr_reader :records

      # @param document [Document]
      # @param stored [StoredRows] the stored rows to compare with (the import's own, read under its locks)
      def initialize(document, stored: StoredRows.new(sets: :all))
        @document = document
        @stored = stored
        @entries = Hash.new { |hash, kind| hash[kind] = [] }
        @records = Hash.new { |hash, kind| hash[kind] = {} }
        @removed = Hash.new { |hash, kind| hash[kind] = {} }
      end

      # @return [Plan]
      def call
        walk(Format.kind(:group), @document.groups, nil)
        walk(Format.kind(:set), @document.sets, nil)
        Format::KINDS.each { |kind| add_absent(kind) unless skipped?(kind) }
        Plan.new(entries: Format::KINDS.flat_map { |kind| StoredForm.new(@stored, kind).call(@entries[kind.name]) }, skipped: skipped_kinds)
      end

      private

      def skipped_kinds = Format::KINDS.map(&:name).select { |name| @stored.missing.include?(name) }

      def skipped?(kind)
        @stored.rows(kind) # reading the kind tells whether its table is there
        @stored.missing.include?(kind.name)
      end

      def walk(kind, records, parent_uuid)
        return if skipped?(kind)

        records.each do |record|
          uuid = record['uuid']
          @records[kind.name][uuid] = record
          @entries[kind.name] << entry(kind, record, parent_uuid)
          Format.children_of(kind).each { |child| walk(child, record[child.key], uuid) }
        end
      end

      def entry(kind, record, parent_uuid)
        stored = by_uuid(kind)[record['uuid']]
        return build(kind, record, parent_uuid, :added) unless stored
        return build(kind, record, parent_uuid, :conflict, reason: :other_parent) if moved?(kind, stored, parent_uuid)

        changes = column_changes(kind, stored, record).merge(reference_changes(kind, stored, record))
        build(kind, record, parent_uuid, changes.empty? ? :unchanged : :changed, changes: changes)
      end

      # `detail`: the `changes:` and the `reason:` of the entry.
      def build(kind, record, parent_uuid, status, detail = {})
        Plan::Entry.new(kind: kind.name, uuid: record['uuid'], status: status, parent_uuid: parent_uuid,
                        name: record[kind.unique || 'name'], changes: detail.fetch(:changes, {}).freeze,
                        reason: detail[:reason])
      end

      def moved?(kind, stored, parent_uuid)
        kind.parent_column && parent_uuid_of(kind, stored) != parent_uuid
      end

      def column_changes(kind, stored, record)
        kind.column_names.each_with_object({}) do |name, changes|
          was = stored[name]
          now = record[name]
          changes[name] = [was, now] unless was == now
        end
      end

      # A set's group, by uuid (the only reference of the format).
      def reference_changes(kind, stored, record)
        kind.references.each_with_object({}) do |(key, target), changes|
          was = @stored.uuids(Format.kind(target))[stored[:parent_id]]
          now = record[key]
          changes[key] = [was, now] unless was == now
        end
      end

      # A stored record the file does not hold: every group and set of the
      # tenant (absent: an import never deletes one), and every child of a
      # set or Resource the file holds, or of a Resource an import removes
      # (removed: the import removes it). Kinds come parents first, so a
      # Resource is known removed before its fields, actions and rules.
      def add_absent(kind)
        in_file = @records[kind.name]
        @stored.rows(kind).sort_by { |row| row['uuid'] }.each { |row| add_not_in_file(kind, row) unless in_file.key?(row['uuid']) }
      end

      def add_not_in_file(kind, row)
        parent_uuid = parent_uuid_of(kind, row)
        status = absent_status(kind, parent_uuid)
        return unless status

        @removed[kind.name][row['uuid']] = true if status == :removed
        @entries[kind.name] << build(kind, row, parent_uuid, status)
      end

      # :absent for a group or set; :removed for a child whose parent the
      # file holds or the import removes; nil (not listed) for a child of a
      # set the file does not hold.
      def absent_status(kind, parent_uuid)
        parent = Format.parent_of(kind)
        return :absent unless parent

        :removed if @records[parent.name].key?(parent_uuid) || @removed[parent.name].key?(parent_uuid)
      end

      def by_uuid(kind)
        (@by_uuid ||= {})[kind.name] ||= @stored.rows(kind).to_h { |row| [row['uuid'], row] }
      end

      # The uuid of the row's set or Resource, as stored; nil for a group or a set.
      def parent_uuid_of(kind, row)
        parent = Format.parent_of(kind)
        @stored.uuids(parent)[row[:parent_id]] if parent
      end
    end
  end
end
