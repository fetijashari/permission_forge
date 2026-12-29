# frozen_string_literal: true

module PermissionForge
  # What config.admin_change_authorization is told about a change when the
  # hook declares a fourth positional parameter (required or optional):
  #
  #   config.admin_change_authorization = lambda { |controller, action, record, change|
  #     next true unless %i[create toggle].include?(action) && record.is_a?(PermissionForge::PermissionSetRule)
  #     next true unless change.pending.is_active
  #
  #     PermissionForge::PermissionSetRule.where(permission_set_id: change.pending.permission_set_id, is_active: true).none?
  #   }
  #
  # For a request that saves, such a hook is asked inside the save's own
  # transaction, after the save locked the rows it touches
  # (docs/configuration.md#admin_change_authorization): what it reads is the
  # stored state the save builds on, and #pending is what the save then
  # stores. A page that saves nothing (a confirmation, the review step) asks
  # with #locked? false.
  #
  # Everything here is frozen: the change, its #changes and the #pending
  # copy (read-only too), so nothing the hook does to it reaches the save.
  #
  # @api public
  class PendingChange
    # One value the save changes: on a stored row from its stored value, on
    # a new row from nil.
    #
    # @api public
    class Entry
      # @return [ActiveRecord::Base] the stored row as read for the hook
      #   (read-only, frozen), or the pending copy of a new row
      attr_reader :record
      # @return [String] the attribute's name
      attr_reader :attribute
      # @return [Object] the stored value; nil on a new row
      attr_reader :from
      # @return [Object] the value the save stores
      attr_reader :to

      # @param record [ActiveRecord::Base]
      # @param attribute [String]
      # @param from [Object]
      # @param to [Object]
      def initialize(record:, attribute:, from:, to:)
        @record = record
        @attribute = attribute.to_s.freeze
        @from = Entry.frozen(from)
        @to = Entry.frozen(to)
        freeze
      end

      # @param other [Object]
      # @return [Boolean] whether `other` names the same row, attribute and values
      def ==(other)
        other.is_a?(Entry) && key == other.key
      end
      alias eql? ==

      # @return [Integer]
      def hash = key.hash

      # A copy of a value no one can change through the entry: Strings,
      # Arrays and Hashes are copied and frozen, all the way down.
      #
      # @api private
      # @param value [Object]
      # @return [Object]
      def self.frozen(value)
        case value
        when Hash then value.to_h { |name, item| [frozen(name), frozen(item)] }.freeze
        when Array then value.map { |item| frozen(item) }.freeze
        when String then value.dup.freeze
        else value
        end
      end

      protected

      # [model, id, attribute, from, to]: a new row has no id; its copy is
      # told apart by identity.
      def key
        [record.class.name, record.persisted? ? record.id : record.object_id, attribute, from, to]
      end
    end

    # @return [Symbol] the action asked, as the hook's second argument
    attr_reader :action
    # @return [Object] the hook's third argument: the stored record read
    #   again (read-only, frozen), or a create's frozen copy of its new record
    attr_reader :record
    # @return [ActiveRecord::Base, nil] a read-only, frozen copy of #record as
    #   the save will store it; #record itself when the save does not change
    #   it; nil for a deletion
    attr_reader :pending
    # @return [Array<Entry>] every value the save changes on the rows it
    #   edits and the new rows it adds, the same list for every action of
    #   one save (rows a deletion removes, and the rows a copy, a preset or
    #   Sync fields makes for itself, are not listed)
    attr_reader :changes

    # @param action [Symbol]
    # @param record [Object]
    # @param pending [ActiveRecord::Base, nil]
    # @param changes [Array<Entry>]
    # @param locked [Boolean]
    def initialize(action:, record:, pending:, changes:, locked:)
      @action = action
      @record = record
      @pending = pending
      @changes = changes.frozen? ? changes : changes.dup.freeze
      @locked = locked ? true : false
      freeze
    end

    # @return [Boolean] true when asked inside the save's transaction after
    #   it locked its rows; false on a page that saves nothing
    def locked?
      @locked
    end

    # Whether `hook` declares a fourth positional parameter, required or
    # optional, and so takes a PendingChange. A Proc or a Method is read
    # itself, anything else through its #call method; a bare splat, a
    # keyword, or a #call that only method_missing answers does not count.
    #
    # @api private
    # @param hook [#call, nil]
    # @return [Boolean]
    def self.taken_by?(hook)
      return false if hook.nil?

      callable = hook.is_a?(Proc) || hook.is_a?(Method) ? hook : hook.method(:call)
      callable.parameters.count { |kind, _| %i[req opt].include?(kind) } >= 4
    rescue NameError
      false
    end
  end
end
