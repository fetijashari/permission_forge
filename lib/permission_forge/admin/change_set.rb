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
      # A :remove_custom_permission names its record only (no attribute, from
      # or to): the record is marked for destruction.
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
        @set_state = self.class.state_of(permission_set)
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
      # The set's row is locked first and its mode and lock read again: a set
      # switched to the other mode or locked since this change set read it
      # (after the change hook was asked about it, so a grant could be saved
      # as a mute nobody was asked about) is refused whole.
      #
      # @return [Array<Change>]
      # @raise [Invalid] a record failed validation, or the set changed
      #   meanwhile; nothing was saved
      def apply!
        PermissionForge::Audit.correlate do
          ActiveRecord::Base.transaction(requires_new: true) do
            refuse_changed_set!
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
      def self.changed_meanwhile(record, message = 'changed_meanwhile')
        record.errors.add(:base, I18n.t("permission_forge.validations.#{message}"))
        record
      end

      # What decides how a set's rows are read (granting or muting) and
      # whether they may change, as stored: compared again under a row lock
      # when the change set is saved.
      #
      # @api private
      SET_STATE = %w[is_muting is_editable].freeze

      # @api private
      def self.state_of(permission_set)
        SET_STATE.map { |name| permission_set.attribute_in_database(name) }
      end

      # The set's stored state, its row locked; nil when it is gone.
      #
      # @api private
      def self.locked_state_of(permission_set)
        model = permission_set.class
        model.where(model.primary_key => permission_set.id_in_database).lock.pick(*SET_STATE)
      end

      # The records #apply! saves: those with assigned but unsaved values,
      # new or marked for destruction, in dependency order.
      #
      # @return [Array<ActiveRecord::Base>]
      def pending_records
        changes.map(&:record).uniq.select { |record| pending?(record) }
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

      def refuse_changed_set!
        return if permission_set.new_record? || self.class.locked_state_of(permission_set) == @set_state

        raise Invalid, self.class.changed_meanwhile(permission_set, 'set_changed_meanwhile')
      end

      # A record marked for destruction (a removed custom permission row) is
      # destroyed through its callbacks; any other is saved.
      def save!(record)
        raise Invalid, self.class.changed_meanwhile(record) unless self.class.stored?(record)
        raise Invalid, refusal_of(record) unless record.marked_for_destruction? ? record.destroy : record.save
      rescue ActiveRecord::RecordNotUnique
        # the same row added by another request after the validation read
        raise Invalid, self.class.changed_meanwhile(record)
      end

      # Why `record` was not saved. A set saved with a header change also
      # saves the custom permission rows built on it; one that fails there
      # (the same row added by another request after this change set read
      # the rows) says so, not "custom permissions is invalid".
      def refusal_of(record)
        return record unless record == permission_set && record.errors.attribute_names.any? { |name| name.start_with?('custom_permissions') }

        record.errors.clear
        self.class.changed_meanwhile(record)
      end

      def pending?(record)
        record.new_record? || record.changed? || record.marked_for_destruction?
      end
    end
  end
end
