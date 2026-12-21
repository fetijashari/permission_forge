# frozen_string_literal: true

module PermissionForge
  module Admin
    # The PermissionForge::PendingChange of each question one ask of
    # config.admin_change_authorization makes (ChangeAuthorization), built
    # from the records the request saves.
    #
    # A pending copy is made from the stored row, read for the hook, with the
    # values the save writes, then normalized as the save normalizes (the
    # before- and after-validation callbacks: a generated label, a blank
    # condition read as none, an IP list written one way), then made
    # read-only and frozen. The record the request saves through is never
    # touched. A new row's copy keeps what a copy of a stored row keeps
    # (Concerns::KeepsCopiedValues), so it is normalized as the save does.
    #
    # @api private
    class PendingChanges
      # Values the save itself writes: never listed as a change.
      BOOKKEEPING = Concerns::RecordsAuditEvents::BOOKKEEPING_COLUMNS

      # @param records [Array<ActiveRecord::Base>] the records the save writes
      # @param view [#call] the stored row as the hook reads it, for a stored record
      # @param originals [Hash{ActiveRecord::Base=>ActiveRecord::Base}] a
      #   create's frozen copy => the new record the save stores
      # @param locked [Boolean] asked under the save's lock
      def initialize(records, view:, originals:, locked:)
        @records = records.compact.uniq(&:object_id)
        @view = view
        @originals = originals
        @locked = locked
        @copies = {}.compare_by_identity
      end

      # @param action [Symbol]
      # @param record [Object] the hook's third argument
      # @return [PermissionForge::PendingChange]
      def for(action, record)
        PermissionForge::PendingChange.new(action: action, record: record, pending: pending_of(action, record),
                                           changes: changes, locked: @locked)
      end

      private

      def pending_of(action, record)
        return if action == :destroy
        return record unless record.is_a?(ActiveRecord::Base)
        return copy_of(@originals.fetch(record, record)) if record.new_record?

        working = working_of(record)
        return record unless working
        return if working.marked_for_destruction?

        copy_of(working)
      end

      # The record the save writes for this stored row, when it writes it.
      def working_of(view)
        @records.find do |record|
          record.persisted? && record.instance_of?(view.class) && record.id_in_database == view.id &&
            (record.audited_changes_pending? || record.marked_for_destruction?)
        end
      end

      def changes
        @changes ||= @records.reject(&:marked_for_destruction?).flat_map { |record| entries_of(record) }.freeze
      end

      def entries_of(record)
        copy = copy_of(record)
        if record.new_record?
          values = copy.attributes.except(copy.class.primary_key, *BOOKKEEPING).compact
          return values.map { |name, value| PermissionForge::PendingChange::Entry.new(record: copy, attribute: name, from: nil, to: value) }
        end

        view = @view.call(record)
        written(copy).map do |name, (from, to)|
          PermissionForge::PendingChange::Entry.new(record: view, attribute: name, from: from, to: to)
        end
      end

      def copy_of(record)
        @copies[record] ||= begin
          copy = record.new_record? ? new_copy(record) : stored_copy(record)
          copy.run_callbacks(:validation)
          copy.tap(&:readonly!).freeze
        end
      end

      # A stored row as read for the hook, with the values the save writes:
      # dirty against what is stored, as the record the save writes is.
      def stored_copy(record)
        copy = record.class.instantiate(@view.call(record).attributes_before_type_cast)
        written(record).each { |name, (_, to)| copy[name] = to.deep_dup }
        copy
      end

      # What saving `record` now writes, [was, will be] by attribute, but
      # the bookkeeping columns.
      def written(record) = record.changes_to_save.except(*BOOKKEEPING)

      def new_copy(record)
        record.respond_to?(:pf_pending_dup, true) ? record.send(:pf_pending_dup) : record.dup
      end
    end
  end
end
