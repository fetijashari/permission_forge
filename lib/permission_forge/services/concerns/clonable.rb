module PermissionForge
  module Services
    # Copies one record as a new row. The copy is a new record in every sense:
    # its own uuid, and no author or editor carried over from the original —
    # HasAuditTrail credits whoever makes the copy, and the copy's create
    # event (RecordsAuditEvents) names the same person. A field's "This is
    # intended" acknowledgement is one person's attestation about one set, so
    # a copy starts unacknowledged.
    #
    # @api private
    module Clonable
      # Columns a copy never takes from its original (those the table has).
      RESET_ON_COPY = %w[uuid created_by_id updated_by_id sensitive_acknowledged_at sensitive_acknowledged_by_id].freeze

      private

      def duplicate_record(record, **attrs)
        build_duplicate(record, **attrs).tap(&:save!)
      end

      # `record` read again from the database, by the id it was stored
      # under, in the current tenant's scope: a copy is built from the stored
      # rows, never from an object a caller (or the change hook it handed
      # that object to) may have changed in memory, nor from associations it
      # loaded.
      def fresh_from_database(record)
        record.class.find(record.id_in_database)
      end

      # The copy #duplicate_record saves, not saved.
      def build_duplicate(record, **attrs)
        cloned = mark_copy(record.dup, record)
        cloned.assign_attributes(reset_on_copy(cloned).merge(attrs))
        cloned
      end

      # Marks `copy` as the copy of `original` (KeepsCopiedValues#pf_copy_of,
      # private: only the copy services mark a copy).
      def mark_copy(copy, original)
        copy.send(:pf_copy_of, original) if copy.respond_to?(:pf_copy_of, true)
        copy
      end

      def reset_on_copy(record)
        RESET_ON_COPY.select { |column| record.has_attribute?(column) }.index_with(nil)
      end

      # A row whose blank name the validations would refuse on a new record
      # (ResourceField, ResourceAction: `validates :name, presence`), so a
      # copy of it can never be saved.
      def refused_for_blank_name?(record)
        return false unless record.respond_to?(:name) && record.name.to_s.strip.empty?

        record.class.validators_on(:name).any? { |validator| validator.kind == :presence }
      end
    end
  end
end
