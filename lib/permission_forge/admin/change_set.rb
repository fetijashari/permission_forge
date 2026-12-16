# frozen_string_literal: true

module PermissionForge
  module Admin
    # Batched edits to one Permission Set (set header, resource CRUD/scope
    # flags, field levels, new fields, action toggles, new actions) as
    # submitted by the editor forms.
    #
    # Computes the list of real changes — after the same cascades the UI
    # shows (Read off => Edit/Delete/View All/Modify All off and Editable
    # fields downgraded; Edit off => Modify All off and Editable fields
    # downgraded) — and applies them in one transaction. Muting sets have
    # inverted semantics, so no cascades or dependencies apply to them.
    #
    # Params shape (all optional):
    #   set:        { name:, description:, is_active:, permission_set_group_id: }
    #   resources:  { "<id>" => { read_access: "1", ..., label:, description: } }
    #   fields:     { "<field id>" => { level: "masked", mask_strategy:, label:, description:, is_active: } }
    #   new_fields: { "<resource id>" => { "<column>" => { level: } } }
    #   actions:    { "<action id>" => { is_permitted: "1" } }
    #   bulk:       { resource_id:, keys: [...], level: }
    #   new_actions:  { "<resource id>" => { "<key>" => { is_permitted: "1" } } }
    #   bulk_actions: { resource_id:, is_permitted: "1" } — every discovered action without a row
    #   custom_permissions: { "<declared key>" => "1" | "0" }
    #   remove_custom_permissions: { "<key nobody declares>" => "1" } — removes the set's row
    class ChangeSet
      # Collaborators, in evaluation order: later parts see earlier parts'
      # in-memory edits (field levels depend on the resource's new Edit flag).
      PARTS = [
        ChangeSetParts::SetAttrs,
        ChangeSetParts::ResourceFlags,
        ChangeSetParts::FieldLevels,
        ChangeSetParts::NewFields,
        ChangeSetParts::Actions,
        ChangeSetParts::NewActions,
        ChangeSetParts::CustomPermissions
      ].freeze

      # kind: :set_attr | :resource_flag | :resource_text | :field_level | :field_attr | :new_field | :action |
      #       :new_action | :custom_permission | :new_custom_permission | :remove_custom_permission
      Change = Struct.new(:kind, :record, :attribute, :from, :to, :cascaded, :resource, keyword_init: true) do
        # Blank-ish values (nil, "") are equal; false is a real value.
        def unchanged?
          from == to || (from.blank? && to.blank? && from != false && to != false)
        end

        # Captures the record's current value as `from` and assigns `to`.
        # Returns self, or nil (nothing assigned) when effectively unchanged.
        def assign
          self.from = record.public_send(attribute)
          return if unchanged?

          record.public_send("#{attribute}=", to)
          self
        end
      end

      # A flag the request turned on that stays off because what it needs is
      # off (`needs`: :read, or :view_all_and_edit for Modify All). Not a change.
      Refusal = Struct.new(:resource, :attribute, :needs, keyword_init: true)

      class Invalid < StandardError
        attr_reader :record

        def initialize(record)
          @record = record
          super(ListSentence.call(ErrorSentence.all(record.errors)))
        end
      end

      attr_reader :permission_set

      # @param catalog [ControllerCatalog, nil] the app's controller actions,
      #   for new_actions; built on first use when nil
      # @param resource [PermissionForge::Resource, nil] a Resource page's
      #   change set: only that Resource, its fields and actions change; the
      #   set header and every other Resource are left out
      def initialize(permission_set:, params:, sensitive: SensitiveColumns.new, catalog: nil, resource: nil)
        @permission_set = permission_set
        @context = ChangeSetParts::Context.new(permission_set: permission_set, params: normalize(params),
                                               sensitive: sensitive, catalog: catalog, resource: resource)
      end

      def changes
        @changes ||= PARTS.flat_map { |part| part.new(@context).call }
      end

      def empty?
        changes.empty?
      end

      # @return [Array<Refusal>] what the request asked for and the
      #   dependencies kept off (Edit with Read off, ...)
      def refused
        changes
        @context.refused
      end

      # Saves every pending record, all or nothing, under one audit
      # correlation id. Its own savepoint (requires_new) rolls back the saves
      # before a failing one — and their audit events — also when the caller's
      # transaction rescues Invalid and goes on to commit.
      #
      # @return [Array<Change>]
      # @raise [Invalid] a record failed validation; nothing was saved
      def apply!
        PermissionForge::Audit.correlate do
          ActiveRecord::Base.transaction(requires_new: true) do
            pending_records.each { |record| save!(record) }
          end
        end
        changes
      end

      # A stored row removed since a change set read it (by another admin,
      # the API, a rake task) is not written back: its update would touch no
      # row, yet report and audit a change. Read under a row lock, so the row
      # cannot go between this check and the save.
      #
      # @api private
      def self.stored?(record)
        record.new_record? || record.class.where(record.class.primary_key => record.id_in_database).lock.exists?
      end

      # @api private
      def self.changed_meanwhile(record)
        record.errors.add(:base, I18n.t('permission_forge.validations.changed_meanwhile'))
        record
      end

      private

      # Anything but a Hash of sections (a String, an Array) changes nothing.
      def normalize(params)
        hash = if params.respond_to?(:to_unsafe_h) then params.to_unsafe_h
               elsif params.is_a?(Hash) then params
               else {}
               end
        hash.deep_stringify_keys
      end

      # A record marked for destruction (a removed custom permission row) is
      # destroyed through its callbacks; any other is saved.
      def save!(record)
        raise Invalid, self.class.changed_meanwhile(record) unless self.class.stored?(record)
        raise Invalid, record unless record.marked_for_destruction? ? record.destroy : record.save
      rescue ActiveRecord::RecordNotUnique
        # the same row added by another request after the validation read
        raise Invalid, self.class.changed_meanwhile(record)
      end

      # Records with assigned-but-unsaved attributes, in dependency order.
      def pending_records
        changes.map(&:record).uniq.select { |record| pending?(record) }
      end

      def pending?(record)
        record.new_record? || record.changed? || record.marked_for_destruction?
      end
    end
  end
end
