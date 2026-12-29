module PermissionForge
  # A Resource inside a Permission Set: what people can do with one model
  # (CRUD, record scope), its fields, actions and record rules.
  #
  # @api private
  class ResourcesController < ApplicationController
    include PermissionForge::ChangeReview
    include PermissionForge::CacheConfirmation

    TABS = %w[fields actions rules].freeze
    GRANTING_PRESETS = %w[full read nothing].freeze
    MUTING_PRESETS = %w[hide_sensitive block_changes leave].freeze
    # Resource flags each preset starts with (others start off).
    PRESET_FLAGS = {
      'full' => { read_access: true, create_access: true, edit_access: true, delete_access: true },
      'read' => { read_access: true },
      'block_changes' => { create_access: true, edit_access: true, delete_access: true }
    }.freeze
    # Field level each preset gives the model's columns (nil = no fields).
    PRESET_LEVELS = { 'full' => 'edit', 'read' => 'read', 'nothing' => 'hidden', 'hide_sensitive' => 'hide_sensitive' }.freeze
    before_action :set_permission_set
    before_action :set_resource, except: %i[new create]
    pf_lock_check :reject_locked_set, only: %i[new create review apply sync destroy confirm_destroy]
    pf_lock_check :reject_locked_resource, only: %i[review apply sync destroy confirm_destroy]
    pf_authorize_changes create: :create, review: :update, apply: :update, sync: :generate_fields, destroy: :destroy,
                         confirm_destroy: :destroy
    pf_change_rereads :change_set, :new_resource
    pf_change_pages review: -> { change_set.pending_records }

    def new
      load_new_form
    end

    def create
      resource = pf_change_save do
        built = new_resource
        next if @error

        pf_change_ask!(built)
        save_resource(built)
      end
      return if performed?
      return render(:new, status: :unprocessable_entity) if @error

      redirect_to permission_forge.permission_set_resource_path(@permission_set, resource.name),
                  notice: helpers.pf_added_resource_notice(resource, muting: @permission_set.is_muting)
    end

    def show
      @tab = TABS.include?(params[:tab]) ? params[:tab] : 'fields'
      load_page
    end

    def review
      @change_set = change_set
      return redirect_to(resource_path, pf_nothing_to_save_flash(@change_set)) if @change_set.empty?

      load_page
      @changes = @change_set.changes
      render 'permission_forge/permission_sets/review'
    end

    def apply
      outcome = cache_outcome { pf_apply_change_set { change_set } }
      return if performed?

      redirect_to pf_back_or(resource_path), **pf_applied_flash(change_set, outcome)
    rescue PermissionForge::Admin::ChangeSet::Invalid => e
      redirect_to resource_path, alert: t('permission_forge.flash.permission_sets.save_failed', errors: e.message)
    end

    # Sync fields with the model: add new columns at a level, or remove
    # configured fields whose column is gone. All or nothing, so the rows'
    # audit events share one correlation id.
    def sync
      notice = pf_change_save(ask_first: true) do
        rows = PermissionForge::Admin::FieldRows.new(@resource)
        ActiveRecord::Base.transaction do
          params[:op] == 'remove_missing' ? remove_missing_fields(rows) : add_new_columns(rows)
        end
      end
      return if performed?

      redirect_to resource_path, notice: notice
    end

    def confirm_destroy
      @people_count = pf_people_count(@permission_set)
    end

    def destroy
      label = pf_change_save(ask_first: true) do
        helpers.pf_resource_label(@resource).tap { @resource.destroy! }
      end
      return if performed?

      redirect_to permission_forge.permission_set_path(@permission_set),
                  notice: t('permission_forge.flash.resources.removed', resource: label, set: pf_record_name(@permission_set))
    end

    private

    def set_permission_set
      @permission_set = PermissionForge::PermissionSet.find(params[:permission_set_id])
    end

    def set_resource
      @resource = @permission_set.resources.includes(:resource_fields, :resource_actions, :permission_set_rules)
                                 .find_by!(name: params[:model])
    end

    def resource_path
      permission_forge.permission_set_resource_path(@permission_set, @resource.name, tab: pf_tab_param(TABS))
    end

    # admin_change_authorization (ChangeAuthorization). Review and save on a
    # Resource page changes that Resource only (change_set). Sync fields adds
    # rows for new columns or removes the rows of columns that are gone: it
    # asks :generate_fields of the Resource, then :destroy of each row it
    # removes.
    def pf_change_requests(action)
      case action_name
      when 'create'
        [[:create, pf_change_copy(new_resource)]]
      when 'review', 'apply'
        [[:update, @resource], *pf_change_set_requests(change_set)]
      when 'sync'
        removed = params[:op] == 'remove_missing' ? PermissionForge::Admin::FieldRows.new(@resource).missing_fields : []
        [[:generate_fields, @resource], *removed.map { |row| [:destroy, row.field] }]
      else [[action, @resource]]
      end
    end

    def reject_locked_set
      pf_reject_locked!(@permission_set, permission_forge.permission_set_path(@permission_set))
    end

    def reject_locked_resource
      pf_reject_locked!(@resource, resource_path)
    end

    # Only this Resource, its fields and actions: a Resource page never
    # changes the set header or another Resource. Built once per request:
    # the change hook is asked about the object the action saves.
    def change_set
      @change_set ||= PermissionForge::Admin::ChangeSet.new(permission_set: @permission_set, params: pf_hash_param(:pf), resource: @resource)
    end

    def load_page
      @rows = PermissionForge::Admin::FieldRows.new(@resource)
      @people_count = pf_people_count(@permission_set)
      @impact_people = []
      @lost = []
      @query = params[:q].to_s.strip
      @filter = params[:filter].presence_in(@rows.filters) || 'all'
      @rules = @resource.permission_set_rules.sort_by(&:created_at)
      @action_rows = PermissionForge::Admin::ActionRows.new(@resource)
    end

    # --- add resource ---------------------------------------------------------

    def remove_missing_fields(rows)
      names = rows.missing_fields.map(&:name)
      @resource.resource_fields.where(name: names).destroy_all
      t('permission_forge.flash.resources.missing_removed', count: names.size)
    end

    def add_new_columns(rows)
      created = create_fields(rows.new_columns, params[:level].to_s)
      t('permission_forge.flash.resources.columns_added', count: created)
    end

    def load_new_form
      load_models
      @sensitive = PermissionForge::SensitiveColumns.new
      @existing = @permission_set.resources.pluck(:name)
      @presets = @permission_set.is_muting ? MUTING_PRESETS : GRANTING_PRESETS
      @preset = preset_param
      @selected = params[:model_name].to_s
    end

    def load_models
      @catalog = PermissionForge::Admin::ModelCatalog.new
      @query = params[:q].to_s.strip.downcase
      @models = @catalog.models
      @shown = @query.empty? ? @models : @models.select { |m| "#{m.name} #{m.label}".downcase.include?(@query) }
    end

    # Listed (protectable), posted by exactly its name, and not yet in this
    # set. A name that only resolves to the model ("::Customer") is refused:
    # what is checked, asked and saved is the one name posted.
    def model_error(model)
      listed = model && model.name == params[:model_name] && @models.any? { |m| m.name == model.name }
      return t('permission_forge.errors.admin.resource_model') unless listed

      t('permission_forge.errors.admin.resource_taken') if @existing.include?(params[:model_name])
    end

    # The Resource the form adds, built once: the change hook is asked about
    # a frozen copy of it, and #save_resource saves this same object. Sets
    # @error (and the form's ivars) as the create reads them.
    def new_resource
      return @new_resource if defined?(@new_resource)

      load_new_form
      @new_model = @catalog.find(params[:model_name])
      @error = model_error(@new_model)
      attrs = { name: @new_model&.name || pf_text_param(:model_name), label: nil, is_active: true, is_editable: true }
      @new_resource = PermissionForge::Resource.new(attrs.merge(PRESET_FLAGS.fetch(@preset, {}), permission_set: @permission_set))
    end

    def save_resource(resource)
      ActiveRecord::Base.transaction do
        resource.save!
        # Virtual fields get a row too, so a preset decides them like columns
        # instead of leaving them on the implicit grant.
        create_fields(@new_model.managed_field_names, PRESET_LEVELS[@preset], resource: resource)
        PermissionForge.configuration.record_gdpr_pattern_checksum
        resource
      end
    end

    # The preset posted, if this set's direction offers it, else its first.
    def preset_param
      presets = @permission_set.is_muting ? MUTING_PRESETS : GRANTING_PRESETS
      presets.include?(params[:preset]) ? params[:preset] : presets.first
    end

    # Creates ResourceFields for columns and virtual fields at a level, applying
    # privacy defaults (see Admin::ColumnFields: under gdpr_defaults sensitive
    # names start Masked, except at full access).
    def create_fields(columns, level, resource: @resource)
      PermissionForge::Admin::ColumnFields.new(resource, muting: @permission_set.is_muting).create(columns, level)
    end
  end
end
