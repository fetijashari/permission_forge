# frozen_string_literal: true

module PermissionForge
  module Definitions
    # Builds the Plan of `Definitions.plan`: every record of the document
    # matched by uuid with the current tenant's stored rows (StoredRows, all
    # sets: one query per kind), compared column by column. Reads only.
    #
    # @api private
    class Planner
      # @param document [Document]
      def initialize(document)
        @document = document
        @stored = StoredRows.new(sets: :all)
        @entries = Hash.new { |hash, kind| hash[kind] = [] }
        @in_file = Hash.new { |hash, kind| hash[kind] = {} }
      end

      # @return [Plan]
      def call
        walk(Format.kind(:group), @document.groups, nil)
        walk(Format.kind(:set), @document.sets, nil)
        Format::KINDS.each { |kind| add_absent(kind) unless skipped?(kind) }
        Plan.new(entries: Format::KINDS.flat_map { |kind| @entries[kind.name] }, skipped: skipped_kinds)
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
          @in_file[kind.name][uuid] = true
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
      # tenant, and every child of a set or Resource the file holds.
      def add_absent(kind)
        in_file = @in_file[kind.name]
        @stored.rows(kind).sort_by { |row| row['uuid'] }.each do |row|
          next if in_file.key?(row['uuid'])

          parent_uuid = parent_uuid_of(kind, row)
          @entries[kind.name] << build(kind, row, parent_uuid, :absent) if listed_absent?(kind, parent_uuid)
        end
      end

      # A group or set always; a child when the file holds its parent.
      def listed_absent?(kind, parent_uuid)
        parent = Format.parent_of(kind)
        parent.nil? || @in_file[parent.name].key?(parent_uuid)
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
