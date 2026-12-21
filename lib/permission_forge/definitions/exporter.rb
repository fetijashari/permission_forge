# frozen_string_literal: true

module PermissionForge
  module Definitions
    # Builds the Document of `Definitions.export`: the stored rows of the
    # sets asked for (StoredRows), each kind's rows sorted by uuid and nested
    # under their parent, with the format's columns only.
    #
    # @api private
    class Exporter
      # @param sets [:all, Array<String>]
      def initialize(sets:)
        @stored = StoredRows.new(sets: sets)
        @sets = sets
      end

      # @return [Document]
      # @raise [ArgumentError] a uuid asked for is no set of the current tenant
      def call
        sets = @stored.rows(Format.kind(:set))
        refuse_unknown(sets)
        group_uuids = @stored.uuids(Format.kind(:group))
        Document.new(
          'groups' => records(Format.kind(:group), @stored.rows(Format.kind(:group))),
          'sets' => records(Format.kind(:set), sets) { |record, row| record['group_uuid'] = group_uuids[row[:parent_id]] }
        )
      end

      private

      def refuse_unknown(rows)
        return if @sets == :all

        unknown = @sets.uniq - rows.map { |row| row['uuid'] }
        return if unknown.empty?

        raise ArgumentError, "No Permission Set of the current tenant has the uuid #{unknown.join(', ')}"
      end

      # The kind's rows as records of the file, sorted by uuid, each with its
      # children's lists (the block adds the references).
      def records(kind, rows)
        rows.sort_by { |row| row['uuid'] }.map do |row|
          record = kind.column_names.to_h { |name| [name, row[name]] }
          yield(record, row) if block_given?
          Format.children_of(kind).each { |child| record[child.key] = records(child, children(child, row[:id])) }
          record
        end
      end

      # The rows of `kind` under the parent row with id `parent_id`.
      def children(kind, parent_id)
        (@children ||= {})[kind.name] ||= @stored.rows(kind).group_by { |row| row[:parent_id] }
        @children[kind.name].fetch(parent_id, [])
      end
    end
  end
end
