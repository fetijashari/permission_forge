# frozen_string_literal: true

module PermissionForge
  module Definitions
    # The order an import saves the changed rows of one kind in (ImportWriter):
    # a row that takes a name another changed row of the same parent gives
    # up is saved after that one. Each row waits for at most one other (the
    # one that holds, as stored, the name it takes), so the order follows
    # each chain from its free end, with one Hash lookup per row: linear in
    # the number of rows. Names that go round in a circle are saved from
    # wherever their chain was entered, and the models refuse the first of
    # them that is saved.
    #
    # @api private
    class RenameOrder
      # The column a name is unique by: a child's under its parent, a set's
      # in the tenant; nil for a group or a rule.
      #
      # @param kind [Format::Kind]
      # @return [String, nil]
      def self.column(kind) = kind.unique || (kind.name == :set ? 'name' : nil)

      # @param kind [Format::Kind]
      # @param changed [Array<Plan::Entry>] the kind's changed entries
      # @param stored_name [#call] the name a changed entry's row holds, as stored
      def initialize(kind, changed, stored_name)
        @kind = kind
        @column = self.class.column(kind)
        @changed = changed
        @stored_name = stored_name
      end

      # @return [Array<Plan::Entry>]
      def call
        return @changed unless @column

        @holders = @changed.to_h { |entry| [key(entry.parent_uuid, @stored_name.call(entry)), entry] }
        @placed = {}.compare_by_identity
        @changed.each_with_object([]) { |entry, ordered| place(chain_from(entry), ordered) }
      end

      private

      # The chain's rows, its free end first.
      def place(chain, ordered)
        chain.reverse_each do |link|
          @placed[link] = true
          ordered << link
        end
      end

      # The row, the row holding the name it takes, the row holding that
      # one's, ... up to a row that waits for nobody, one already placed, or
      # one already in the chain (a circle).
      def chain_from(entry)
        @seen = {}.compare_by_identity
        chain = []
        while entry && !@placed.key?(entry) && !@seen.key?(entry)
          @seen[entry] = true
          chain << entry
          entry = holder_of(entry)
        end
        chain
      end

      # The other changed row that holds, as stored, the name `entry` takes.
      def holder_of(entry)
        wanted = entry.changes.dig(@column, 1)
        holder = @holders[key(entry.parent_uuid, wanted)] unless wanted.nil?
        holder unless holder.equal?(entry)
      end

      # A set's name is unique in the tenant whatever its case; a child's
      # under its parent.
      def key(parent_uuid, name)
        @kind.name == :set ? name.to_s.strip.downcase : [parent_uuid, name]
      end
    end
  end
end
