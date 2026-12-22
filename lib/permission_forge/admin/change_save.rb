# frozen_string_literal: true

module PermissionForge
  module Admin
    # One admin save that asks a config.admin_change_authorization taking a
    # PendingChange (ChangeAuthorization#pf_change_save): the rows it has
    # locked, and whether the hook has been asked.
    #
    # The rows a request touches are locked in one order, so two saves wait
    # for each other instead of deadlocking: the Permission Set Groups (a
    # group the request names, the group a deleted set leaves), then the
    # Permission Sets, then their Resources, then the rows themselves — each
    # class by ascending id, every record with what it belongs to
    # (EditableLock.chain). A row is locked once per save; one first named
    # when the hook is asked (read again under the lock) is locked then, a
    # second safeguard beside the save's first lock, which names the rows
    # the request reads before it.
    # SQLite takes no row lock: the statement runs, and the database ignores
    # FOR UPDATE.
    #
    # @api private
    class ChangeSave
      # The SQL comment on every lock statement.
      MARKER = 'permission_forge change lock'

      # @return [Array<ActiveRecord::Base>] the records the save writes, as
      #   the site hands them over when it asks (#ask)
      attr_reader :records

      def initialize
        @locked = Hash.new { |hash, model| hash[model] = [] }
        @records = []
        @asked = false
        @asking = false
      end

      # The lock order: the classes whose rows a save locks.
      #
      # @return [Array<Class>]
      def self.order
        [PermissionForge::PermissionSetGroup, PermissionForge::PermissionSet, PermissionForge::Resource,
         PermissionForge::ResourceField, PermissionForge::ResourceAction, PermissionForge::PermissionSetRule,
         PermissionForge::PermissionSetCustomPermission]
      end

      # [class => stored ids] of the rows `requests` touch.
      # Read before the save's transaction opens: on MySQL the snapshot of
      # a transaction starts at its first plain read, which must come after
      # the lock.
      #
      # @param requests [Array<Array(Symbol, Object)>] [action, record] pairs
      # @return [Hash{Class=>Array<Integer>}]
      def self.rows_of(requests)
        rows = Hash.new { |hash, model| hash[model] = [] }
        requests.each do |action, record|
          links_of(action, record).each { |link| rows[link.class.base_class] << link.id_in_database }
        end
        rows
      end

      # The stored rows of the #order classes one request touches: the
      # record with what it belongs to and, for a deletion, the container it
      # leaves.
      def self.links_of(action, record)
        return [] unless record.is_a?(ActiveRecord::Base)

        links = EditableLock.chain(record)
        links << EditableLock.container_of(record) if action == :destroy
        links.select { |link| lockable?(link) }
      end
      private_class_method :links_of

      # @return [Boolean] a stored row of an #order class
      def self.lockable?(record)
        record.is_a?(ActiveRecord::Base) && record.persisted? && order.include?(record.class.base_class)
      end

      # One statement: the rows of `model` with these ids, FOR UPDATE, by
      # ascending id.
      #
      # @param model [Class]
      # @param ids [Array<Integer>]
      # @return [Array<Integer>] the ids locked
      def self.lock_statement(model, ids)
        key = model.primary_key
        model.where(key => ids).order(key).lock.annotate(MARKER).pluck(key)
      end

      # Locks the rows of `requests` (or of #rows_of's answer) not locked
      # yet: one statement per class, in #order, by ascending id.
      #
      # @param requests [Array<Array(Symbol, Object)>, Hash{Class=>Array<Integer>}]
      # @return [void]
      def lock(requests)
        rows = requests.is_a?(Hash) ? requests : self.class.rows_of(requests)
        self.class.order.each { |model| lock_rows(model, rows.fetch(model, [])) }
      end

      # @return [Boolean] whether the hook may still be asked: once per save
      def ask?
        !@asked
      end

      # @return [Boolean] whether the hook is being asked now
      def asking?
        @asking
      end

      # Asks once: `records` are the records the save writes; the block asks
      # the hook.
      #
      # @param records [Array<ActiveRecord::Base>]
      # @return the block's value
      def ask(records)
        @asked = true
        @records = records.compact.uniq(&:object_id)
        @asking = true
        yield
      ensure
        @asking = false
      end

      private

      def lock_rows(model, ids)
        ids = ids.compact.uniq - @locked[model]
        return if ids.empty?

        self.class.lock_statement(model, ids)
        @locked[model].concat(ids)
      end
    end
  end
end
