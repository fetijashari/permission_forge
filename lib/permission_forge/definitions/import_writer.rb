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
        in_rename_order(kind, @plan.of(kind.name, :changed)).each { |entry| save(entry, changed_record(entry)) }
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
        resource = @plan.entries.find { |entry| entry.kind == :resource && entry.uuid == resource_uuid }
        id_of(:set, resource.parent_uuid)
      end

      # Changed rows of one kind in an order where a name a row takes is no
      # longer held by another changed row of the same parent: that one goes
      # first. Names that go round in a circle stay as they are, and the
      # models refuse the first.
      def in_rename_order(kind, changed)
        return changed unless unique_column(kind)

        ordered = []
        pending = changed.dup
        until pending.empty?
          ready = pending.reject { |entry| waits?(kind, entry, pending) }.presence || pending
          ordered.concat(ready)
          pending -= ready
        end
        ordered
      end

      # The column a name is unique by: a child's under its parent, a set's
      # in the tenant; nil for a group or a rule.
      def unique_column(kind) = kind.unique || (kind.name == :set ? 'name' : nil)

      # Whether another pending row holds, as stored, the name `entry` takes.
      def waits?(kind, entry, pending)
        column = unique_column(kind)
        wanted = entry.changes.dig(column, 1)
        return false if wanted.nil?

        key = name_key(kind, entry.parent_uuid, wanted)
        pending.any? { |other| !other.equal?(entry) && name_key(kind, other.parent_uuid, record_of(other)[column]) == key }
      end

      # A set's name is unique in the tenant whatever its case; a child's
      # under its parent.
      def name_key(kind, parent_uuid, name)
        kind.name == :set ? name.to_s.strip.downcase : [parent_uuid, name]
      end
    end
  end
end
