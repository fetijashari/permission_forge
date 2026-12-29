# frozen_string_literal: true

module PermissionForge
  module Definitions
    # Builds the Document of `Definitions.export`: the stored rows of the
    # sets asked for (StoredRows), nested under their parent, with the
    # format's columns only (Document sorts them by uuid). What it builds is
    # held to the checks of `parse` (Parser#check_definitions): a stored
    # value a file cannot hold (longer than the format allows, not valid
    # UTF-8, NULL in a column the format never leaves empty) is refused
    # here, never written, and so is a file larger than parse reads.
    #
    # @api private
    class Exporter
      # How many unknown uuids a message names.
      NAMED = 5

      # @param sets [:all, Array<String>]
      def initialize(sets:)
        @stored = StoredRows.new(sets: sets)
        @sets = sets
      end

      # @return [Document]
      # @raise [ArgumentError] a uuid asked for is no set of the current tenant
      # @raise [InvalidDocument] a stored value a file cannot hold, or a file larger than parse reads
      def call
        sets = @stored.rows(Format.kind(:set))
        refuse_unknown(sets)
        document = Document.new(Parser.new(nil, export: true).check_definitions(definitions(sets)))
        refuse_too_large(document)
        document
      end

      private

      # The file's size, held to parse's cap: a file parse would refuse is
      # never written.
      def refuse_too_large(document)
        size = document.to_json.bytesize
        return if size <= Format::MAX_BYTES

        raise InvalidDocument.new(:too_large, "The export is #{size} bytes; parse reads at most #{Format::MAX_BYTES}. " \
                                              'Export fewer sets at a time, with export(sets:)')
      end

      def definitions(sets)
        group = Format.kind(:group)
        group_uuids = @stored.uuids(group)
        {
          'groups' => records(group, @stored.rows(group)),
          'sets' => records(Format.kind(:set), sets) { |record, row| record['group_uuid'] = group_uuids[row[:parent_id]] }
        }
      end

      def refuse_unknown(rows)
        return if @sets == :all

        unknown = @sets.uniq - rows.map { |row| row['uuid'] }
        return if unknown.empty?

        raise ArgumentError, "No Permission Set of the current tenant has the uuid #{named(unknown)}"
      end

      # The uuids as parse names a value of a file (they are the caller's:
      # a request parameter, a line of a script), the first five only.
      def named(uuids)
        shown = uuids.first(NAMED).map { |uuid| Format.shown(uuid) }.join(', ')
        uuids.size > NAMED ? "#{shown} and #{uuids.size - NAMED} more" : shown
      end

      # The kind's rows as records of the file, each with its children's
      # lists (the block adds the references).
      def records(kind, rows)
        rows.map do |row|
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
