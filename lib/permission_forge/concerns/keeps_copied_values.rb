# frozen_string_literal: true

module PermissionForge
  module Concerns
    # A copy made by the copy services (Services::Clonable, which calls
    # #pf_copy_of on it) names what its original names.
    # The checks a row gets when it is new or when an attribute changes —
    # an operator or join type this version knows, a mask strategy that is
    # one, an IP list of addresses — would refuse a copy of a row stored
    # before them (or written past the model), and with it the whole copy
    # of the set: a 500 in the admin's Duplicate. The copy keeps its
    # original's stored values instead and behaves exactly like it (the rule
    # matches nothing, the field masks fully, the condition never passes);
    # `rake permission_forge:audit` reports both rows.
    #
    #   keeps_copied :operator, :join_type
    #   validates :operator, ..., if: -> { !copied_unchanged?(:operator) && (new_record? || ...) }
    #
    # Only such a copy, of a stored row, counts: a bare `record.dup` (of a
    # stored row or of an unsaved one) is checked like any new row, so a dup
    # can never carry a value the checks refuse past them.
    #
    # @api private
    module KeepsCopiedValues
      extend ActiveSupport::Concern

      included do
        class_attribute :pf_copied_attributes, instance_writer: false, default: [].freeze
      end

      class_methods do
        # @param attributes [Array<Symbol>] the attributes a copy keeps unchecked while it holds the original's value
        # @return [void]
        def keeps_copied(*attributes)
          self.pf_copied_attributes = (pf_copied_attributes + attributes.map(&:to_s)).uniq.freeze
        end
      end

      private

      # A dup of a copy is a bare dup: it starts unmarked, as #pf_copy_of
      # never saw it (Ruby's dup copies instance variables, the marker
      # included).
      def initialize_dup(other)
        super
        @pf_copied = nil
        @pf_copy_notes = nil
      end

      # Marks this new row as the copy of a stored original. Private: only
      # Services::Clonable marks a copy (through send): while an attribute keeps the original's
      # value, its check-on-change validations are not due. An original that
      # is not stored marks nothing.
      #
      # @param original [ActiveRecord::Base] the row this one was dup'ed from
      # @return [void]
      def pf_copy_of(original)
        return unless new_record? && original.persisted?

        @pf_copied = original.attributes.slice(*pf_copied_attributes).freeze
        @pf_copy_notes = pf_copied_from(original)
      end

      # A dup that stays marked as this row is: the pending copy a change
      # hook reads (Admin::PendingChanges), normalized as this row's save
      # will be. It is made read-only and frozen there, never saved.
      #
      # @return [ActiveRecord::Base]
      def pf_pending_dup
        copied = @pf_copied
        notes = @pf_copy_notes
        dup.tap do |copy|
          copy.instance_variable_set(:@pf_copied, copied)
          copy.instance_variable_set(:@pf_copy_notes, notes)
        end
      end

      # A model's own record of what it copied (a hook, after #pf_copy_of):
      # what it returns is kept in @pf_copy_notes, which a dup forgets with
      # the marker.
      def pf_copied_from(_original) = nil

      # Whether this row is a copy and each attribute still holds what the
      # original held: a check-on-change validation is not due for it.
      def copied_unchanged?(*names)
        !@pf_copied.nil? && names.all? { |name| @pf_copied.key?(name.to_s) && @pf_copied[name.to_s] == self[name] }
      end
    end
  end
end
