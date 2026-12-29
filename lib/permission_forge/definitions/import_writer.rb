# frozen_string_literal: true

module PermissionForge
  module Definitions
    # The writes of an import (Importer), in the transaction it opened and
    # after its refusals: the removed rows (children before their parent),
    # then per kind, parents before children, the changed rows and the added
    # rows. Removals come first, so a name a removed row held is free; a
    # changed row that takes a name another changed row of the same parent
    # gives up is saved after it. Every save and destroy goes through the
    # model; a record the model refuses raises ImportRefused.
    #
    # @api private
    class ImportWriter
      # The kinds whose removed rows are destroyed, children before their
      # parent (a set or group is never removed).
      REMOVAL_ORDER = %i[rule action field custom_permission resource].freeze

      # @param plan [Plan]
      # @param records [Hash{Symbol => Hash{String => ActiveRecord::Base}}] the stored records, by kind and uuid
      # @param in_file [Hash{Symbol => Hash{String => Hash}}] the document's records, by kind and uuid
      # @param stored [StoredRows]
      def initialize(plan:, records:, in_file:, stored:)
        @plan = plan
        @records = records
        @in_file = in_file
        @stored = stored
        @saved = Hash.new { |hash, kind| hash[kind] = {} }
      end

      # @return [void]
      # @raise [ImportRefused]
      def call
        REMOVAL_ORDER.each { |name| @plan.of(name, :removed).each { |entry| destroy(entry) } }
        Format::KINDS.each { |kind| write_kind(kind) }
      end

      private

      def write_kind(kind)
        column = RenameOrder.column(kind)
        stored_name = ->(entry) { record_of(entry)[column] }
        RenameOrder.new(kind, @plan.of(kind.name, :changed), stored_name).call.each { |entry| save(entry, changed_record(entry)) }
        @plan.of(kind.name, :added).each { |entry| save(entry, added_record(kind, entry)) }
      end

      def record_of(entry) = @records.fetch(entry.kind).fetch(entry.uuid)

      def destroy(entry)
        record_of(entry).destroy!
      rescue ActiveRecord::RecordNotDestroyed => e
        refuse_invalid(entry, e.record)
      end

      def save(entry, record)
        record.save!
        @saved[entry.kind][entry.uuid] = record
      rescue ActiveRecord::RecordInvalid, ActiveRecord::RecordNotSaved
        refuse_invalid(entry, record)
      rescue ActiveRecord::RecordNotUnique
        record.errors.clear
        refuse_invalid(entry, record, 'a row with the same uuid or name was stored meanwhile')
      end

      # The model's messages; `fallback` when it refused without one (a
      # callback that stopped the save).
      def refuse_invalid(entry, record, fallback = 'the model refused it')
        raise ImportRefused.about(entry, :invalid, Admin::ErrorSentence.all(record.errors).presence || [fallback])
      end

      # The stored record with the file's values of the columns that differ.
      def changed_record(entry)
        record = record_of(entry)
        exposed = record.is_a?(ResourceField) && record.exposes_in_clear?
        values = entry.changes.transform_values(&:last)
        group_uuid = values.delete('group_uuid') { :unchanged }
        values['permission_set_group_id'] = id_of(:group, group_uuid) unless group_uuid == :unchanged
        record.assign_attributes(values)
        unacknowledge(record, exposed) if record.is_a?(ResourceField)
        record
      end

      # A field the import shows in the clear where it did not (or under
      # another name) is asked about again by the privacy audit: the
      # acknowledgement was given for what the field showed before.
      def unacknowledge(field, was_exposed)
        return unless field.acknowledged_as_intended? && field.exposes_in_clear?
        return if was_exposed && !field.will_save_change_to_name?

        field.sensitive_acknowledged_at = nil
        field.sensitive_acknowledged_by_id = nil if field.has_attribute?(:sensitive_acknowledged_by_id)
      end

      # A new record with the file's values, under its parent, in the tenant
      # read when the import began.
      def added_record(kind, entry)
        record = @in_file[kind.name].fetch(entry.uuid)
        values = kind.column_names.to_h { |name| [name, record[name]] }
        model = kind.model.call
        model.new(values.merge(parent_ids(kind, entry, record), @stored.tenant_values(model)))
      end

      def parent_ids(kind, entry, record)
        parent_uuid = entry.parent_uuid
        case kind.name
        when :group then {}
        when :set then { 'permission_set_group_id' => id_of(:group, record['group_uuid']) }
        when :resource, :custom_permission then { 'permission_set_id' => id_of(:set, parent_uuid) }
        when :rule then { 'resource_id' => id_of(:resource, parent_uuid), 'permission_set_id' => resource_set_id(parent_uuid) }
        else { 'resource_id' => id_of(:resource, parent_uuid) }
        end
      end

      # The id of the record of `name` with this uuid: saved by this import,
      # or stored in the tenant. nil for a nil uuid.
      def id_of(name, uuid)
        return if uuid.nil?

        @saved[name][uuid]&.id || @stored.ids(Format.kind(name)).fetch(uuid)
      end

      # The id of the set a Resource of the file belongs to.
      def resource_set_id(resource_uuid)
        @resource_sets ||= @plan.entries.select { |entry| entry.kind == :resource }.to_h { |entry| [entry.uuid, entry.parent_uuid] }
        id_of(:set, @resource_sets.fetch(resource_uuid))
      end
    end
  end
end
