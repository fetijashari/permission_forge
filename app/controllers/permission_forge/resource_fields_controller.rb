module PermissionForge
  # Field detail (drawer or page) for one column of a Resource — configured or
  # not yet configured. Saves apply immediately (with an impact line).
  #
  # @api private
  class ResourceFieldsController < ApplicationController
    include PermissionForge::ActingAdmin
    include PermissionForge::CacheConfirmation
    include PermissionForge::ChangeReview

    before_action :load_field
    pf_lock_check :reject_locked, only: %i[update acknowledge apply_recommendation]
    pf_authorize_changes update: :update, acknowledge: :update, apply_recommendation: :update
    pf_change_rereads :field_change_set

    def show
      row = @rows.row(@key)
      @detail = PermissionForge::Admin::FieldDetail.new(
        resource: @resource, row: row, rows: @rows,
        rules: field_rules, across: PermissionForge::Admin::FieldAcrossSets.call(@resource.name, @key),
        people_count: pf_people_count(@permission_set), explain_people: explain_candidates,
        explain: (explain(params[:explain_user_id]) if params[:explain_user_id].present?),
        explain_user_id: params[:explain_user_id]
      )
    end

    def update
      applied = nil
      outcome = cache_outcome { applied = pf_apply_change_set { field_change_set } }
      return if performed?

      redirect_to pf_back_or(resource_path), **pf_applied_flash(applied, outcome)
    rescue PermissionForge::Admin::ChangeSet::Invalid => e
      redirect_to field_path, alert: t('permission_forge.flash.permission_sets.save_failed', errors: e.message)
    end

    # Privacy audit: "This is intended" — stop flagging this unmasked field.
    # Records who acknowledged it (sensitive_acknowledged_by_id, when the
    # column exists) through a normal update: one field.sensitive_acknowledged event.
    def acknowledge
      pf_change_save do
        attrs = acknowledgement_attributes
        @field.assign_attributes(attrs) if attrs
        pf_change_ask!(*([@field] if attrs))
        @field.audit_as('field.sensitive_acknowledged') { @field.save! } if attrs
      end
      return if performed?

      redirect_to pf_back_or(field_path), notice: t('permission_forge.flash.fields.acknowledged', field: @key)
    end

    # Applies the recommended mask for a sensitive column.
    def apply_recommendation
      return redirect_to(field_path) unless recommendation

      applied = pf_apply_change_set { field_change_set }
      return if performed?

      redirect_to pf_back_or(field_path),
                  **pf_save_flash(applied.changes.any?) { t('permission_forge.flash.fields.recommendation_applied', field: @key) }
    end

    private

    # What Acknowledge writes, nil when there is nothing to acknowledge (no
    # stored row, or no acknowledgement columns).
    def acknowledgement_attributes
      return unless @field && PermissionForge::Admin::AttentionItems.acknowledgement_supported?

      attrs = { sensitive_acknowledged_at: Time.current }
      attrs[:sensitive_acknowledged_by_id] = pf_acting_admin_record&.id if @field.has_attribute?(:sensitive_acknowledged_by_id)
      attrs
    end

    def load_field
      load_resource
      @key = params[:key].to_s
      @field = @resource.resource_fields.find { |field| field.name == @key }
      @rows = PermissionForge::Admin::FieldRows.new(@resource)
      pf_not_found unless @field || @rows.row(@key)
    end

    def load_resource
      @permission_set = PermissionForge::PermissionSet.find(params[:permission_set_id])
      @resource = @permission_set.resources.includes(:resource_fields, :permission_set_rules).find_by!(name: params[:resource_model])
    end

    # The change set this request applies, built once: the change hook is
    # asked about its new row (a column with no row) and the action saves
    # that same object. An unconfigured column is created at the level, with
    # the label, description and mask strategy posted with it.
    #
    # @return [PermissionForge::Admin::ChangeSet]
    def field_change_set
      @field_change_set ||= begin
        attrs = field_save_attributes
        change_params = @field ? { fields: { @field.id.to_s => attrs } } : new_field_params(attrs['level'])
        PermissionForge::Admin::ChangeSet.new(permission_set: @permission_set, params: change_params)
                                         .tap { |change_set| finish_new_fields(change_set, attrs) }
      end
    end

    # What the request saves: the drawer's attributes (update), or the
    # recommended mask (apply_recommendation).
    def field_save_attributes
      return field_params if action_name == 'update'

      { 'level' => @permission_set.is_muting ? 'mask' : 'masked', 'mask_strategy' => recommendation&.strategy }
    end

    def recommendation
      @recommendation ||= PermissionForge::SensitiveColumns.new.match(@key)
    end

    # Filter rules (no relationship) on this field.
    def field_rules
      @resource.permission_set_rules.select { |rule| rule.field_name == @key && rule.field_accessor_path.blank? }
    end

    # The field's chain (field, Resource, Permission Set), or the Resource's for a column with no row.
    def reject_locked
      pf_reject_locked!(@field || @resource, field_path)
    end

    # admin_change_authorization (ChangeAuthorization). A column with no row:
    # its save creates the row (:create of the new field, at the posted
    # level). "This is intended" is an :update, then :acknowledge.
    def pf_change_requests(_action)
      return pf_new_field_requests unless @field
      return [[:update, @field], [:acknowledge, @field]] if action_name == 'acknowledge'
      return [[:update, @field]] unless action_name == 'update'

      [[:update, @field], *pf_toggle_requests(@field, field_params)]
    end

    # The row the save creates: the change set's own new record (privacy
    # defaults and the posted label, description and mask strategy
    # included), handed over as a frozen copy; nothing when the level makes
    # no row.
    def pf_new_field_requests
      return [] if action_name == 'acknowledge' # nothing to acknowledge, nothing changes

      new_fields(field_change_set).map { |field| [:create, pf_change_copy(field)] }
    end

    def new_fields(change_set)
      change_set.changes.select { |change| change.kind == :new_field }.map(&:record)
    end

    # The drawer's attributes, read once (is_active by ParamShapes) for the
    # change hook and the save.
    def field_params
      @field_params ||= pf_boolean_attributes(pf_require_hash(:field).permit(:level, :mask_strategy, :label, :description, :is_active).to_h,
                                              :is_active).freeze
    end

    def new_field_params(level)
      { new_fields: { @resource.id.to_s => { @key => { 'level' => level } } } }
    end

    def pf_change_refused_path = field_path

    def resource_path
      permission_forge.permission_set_resource_path(@permission_set, @resource.name)
    end

    def field_path
      permission_forge.permission_set_resource_field_path(@permission_set, @resource.name, @key)
    end

    # The new row's label and description, and its mask strategy when it
    # masks, assigned before it is saved: one insert, the hook asked about it.
    def finish_new_fields(change_set, attrs)
      return if @field

      extra = attrs.slice('label', 'description').compact_blank
      new_fields(change_set).each do |field|
        field.assign_attributes(extra)
        field.mask_strategy = attrs['mask_strategy'] if attrs['mask_strategy'].present? && field.mask_access
      end
    end

    # People holding a set with this Resource, or one of the STI bases its
    # records answer to (ResourceChain: a base's rows reach the subclass).
    def explain_candidates
      set_ids = PermissionForge::Resource.where(name: chain_names).select(:permission_set_id)
      user_ids = PermissionForge::PermissionSetUser.active_assignments.where(permission_set_id: set_ids)
                                                   .distinct.limit(200).pluck(:user_id)
      PermissionForge::Admin::PeopleDirectory.new.find_all(user_ids)
    end

    def explain(user_id)
      user = PermissionForge::Admin::PeopleDirectory.new.find(user_id)
      return nil unless user

      outcome = nearest_outcome(PermissionForge::Admin::EffectiveAccess.call(user: user))
      { user: user, field: outcome&.fields&.find { |field| field.name == @key } }
    end

    def chain_names
      PermissionForge::ResourceChain.names_for(@resource.name).map(&:to_s)
    end

    # The person's outcome for this model: its own entry, else the nearest
    # base's (a subclass without an entry of its own is its base).
    def nearest_outcome(outcomes)
      chain_names.each do |name|
        outcome = outcomes.find { |r| r.name == name }
        return outcome if outcome
      end
      nil
    end
  end
end
