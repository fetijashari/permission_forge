module PermissionForge
  # Permission Sets: list, create (granting or muting), and the one-page
  # editor (resources matrix, assignments, conditions, audit).
  #
  # @api private
  class PermissionSetsController < ApplicationController
    include PermissionSetEditor
    include PermissionForge::ChangeReview
    include PermissionForge::AuditLogGate
    include PermissionForge::CopyRefusal
    include PermissionForge::CacheConfirmation

    TABS = %w[resources assignments conditions audit].freeze

    pf_exports %i[csv], only: :show # the audit tab
    before_action :set_permission_set, except: %i[index new create]
    before_action :reject_locked, only: %i[review apply destroy confirm_destroy switch_mode confirm_switch_mode conditions]
    before_action :reject_locked_group_move, only: %i[create review apply]
    pf_authorize_changes create: :create, review: :update, apply: :update, duplicate: :clone, destroy: :destroy,
                         confirm_destroy: :destroy, switch_mode: :update, confirm_switch_mode: :update, conditions: :update

    def index
      @list = PermissionForge::Admin::PermissionSetList.new(query: pf_text_param(:q), filter: pf_text_param(:filter))
    end

    # One set's Resources by model family or one by one: a page of its own,
    # and the fragment the list opens in place under the set's row.
    def overview
      @overview = PermissionForge::Admin::SetOverview.new(@permission_set, view: pf_text_param(:view),
                                                                           only: pf_text_param(:only))
    end

    def new
      @muting = params[:type] == 'muting'
      @name = params[:name].to_s
      load_new_form
    end

    def create
      @muting = params[:type] == 'muting'
      @name = pf_text_param(:name)
      load_new_form
      @error = name_error(@name) || group_error
      return render(:new, status: :unprocessable_entity) if @error

      set = build_set
      redirect_to permission_forge.permission_set_path(set), notice: t('permission_forge.flash.permission_sets.created', name: pf_record_name(set))
    rescue ActiveRecord::RecordInvalid => e
      @error = pf_copy_refused_message(e, @name)
      render :new, status: :unprocessable_entity
    end

    def show
      # The CSV is the audit tab's export, whatever tab the link came from.
      @tab = if request.format.csv?
               'audit'
             else
               (TABS.include?(params[:tab]) ? params[:tab] : 'resources')
             end
      load_editor
      return pf_refuse_audit_tab unless pf_audit_tab_allowed?

      send("load_#{@tab}_tab")
      respond_to do |format|
        format.html
        format.csv { send_audit_csv }
      end
    end

    # "Review and save": lists every pending change and who it affects.
    def review
      @change_set = change_set
      if @change_set.empty?
        return redirect_to(pf_back_or(permission_forge.permission_set_path(@permission_set)),
                           pf_nothing_to_save_flash(@change_set))
      end

      load_editor
      @changes = @change_set.changes
      render :review
    end

    def apply
      applied = change_set
      outcome = cache_outcome { applied.apply! }
      redirect_to back_to_set, **pf_applied_flash(applied, outcome)
    rescue PermissionForge::Admin::ChangeSet::Invalid => e
      redirect_to back_to_set, alert: t('permission_forge.flash.permission_sets.save_failed', errors: e.message)
    end

    def duplicate
      copy = PermissionForge::Admin::PermissionSetFactory.duplicate(@permission_set)
      group = @permission_set.permission_set_group
      key = group && copy.permission_set_group_id.nil? ? 'duplicated_outside_group' : 'duplicated'
      redirect_to permission_forge.permission_set_path(copy),
                  notice: t("permission_forge.flash.permission_sets.#{key}", name: pf_record_name(@permission_set),
                                                                             group: (pf_record_name(group) if group))
    rescue ActiveRecord::RecordInvalid => e
      redirect_to permission_forge.permission_set_path(@permission_set), alert: pf_copy_refused_message(e, pf_record_name(@permission_set))
    end

    def confirm_destroy
      load_impact
    end

    def destroy
      name = pf_record_name(@permission_set)
      @permission_set.destroy!
      redirect_to permission_forge.permission_sets_path, notice: t('permission_forge.flash.permission_sets.deleted', name: name)
    end

    def confirm_switch_mode
      load_impact
    end

    # Granting <-> muting. Field flags are kept; their meaning inverts.
    def switch_mode
      @permission_set.update!(is_muting: !@permission_set.is_muting)
      key = @permission_set.is_muting ? 'switched_muting' : 'switched_granting'
      redirect_to permission_forge.permission_set_path(@permission_set),
                  notice: t("permission_forge.flash.permission_sets.#{key}", name: pf_record_name(@permission_set))
    end

    def conditions
      @conditions_form = PermissionForge::Admin::ConditionsForm.new(params) # the re-render reads it back
      attrs = @conditions_form.attributes
      @condition_errors = @conditions_form.errors
      if @condition_errors.empty? && pf_save_changed(@permission_set, attrs, &:save) # unchanged: not saved (SaveNotice)
        return redirect_to permission_forge.permission_set_path(@permission_set, tab: 'conditions'),
                           **pf_save_flash(@permission_set) { t('permission_forge.flash.permission_sets.conditions_saved') }
      end

      render_conditions_refused
    end

    private

    def set_permission_set
      @permission_set = PermissionForge::PermissionSet.find(params[:id])
    end

    # Deleting the set also changes its group's list of sets: a locked group
    # refuses it (EditableLock.container_of).
    def reject_locked
      container = PermissionForge::Admin::EditableLock.container_of(@permission_set) if action_name.include?('destroy')
      pf_reject_locked!([@permission_set, container], permission_forge.permission_set_path(@permission_set))
    end

    # A set created in, or moved into or out of, a locked Permission Set
    # Group changes that group's list of sets: refused, as on the group page.
    # The lock reads the id with RecordId, as the create (#requested_group)
    # and the set editor (ChangeSet::SetAttrs) write it.
    def reject_locked_group_move
      requested = @permission_set ? pf_hash_param(:pf)[:set] : params
      return unless requested.respond_to?(:key?) && requested.key?(:permission_set_group_id)

      locked = PermissionForge::Admin::EditableLock.locked_group_for_move(
        from: @permission_set&.permission_set_group_id, to: requested[:permission_set_group_id]
      )
      back = @permission_set ? permission_forge.permission_set_path(@permission_set) : permission_forge.permission_sets_path
      pf_reject_locked!(locked, back) if locked
    end

    # admin_change_authorization (ChangeAuthorization): the base action on
    # the set, then what the change implies. Review and save passes the set;
    # the per-row detail is in the change set (controller.params[:pf]).
    def pf_change_requests(action)
      case action_name
      when 'create' then pf_create_requests
      when 'review', 'apply' then [[:update, @permission_set], *pf_change_set_requests(@permission_set, pf_hash_param(:pf))]
      when 'duplicate' then [[:clone, @permission_set], *pf_copy_group_requests(@permission_set)]
      when 'switch_mode', 'confirm_switch_mode' then [[:update, @permission_set], [:switch_mode, @permission_set]]
      when 'conditions' then [[:update, @permission_set], [:change_conditions, @permission_set]]
      else [[action, @permission_set]]
      end
    end

    # A new set (in a group: :add_set; started from another: :clone of it).
    def pf_create_requests
      muting = params[:type] == 'muting'
      group_id = PermissionForge::Admin::RecordId.cast(params[:permission_set_group_id])
      new_set = pf_change_new(PermissionForge::PermissionSet, name: pf_text_param(:name), is_muting: muting,
                                                              permission_set_group_id: group_id)
      source_id = PermissionForge::Admin::RecordId.cast(params[muting ? :start_from_muting : :start_from_granting])
      source = PermissionForge::PermissionSet.find_by(id: source_id, is_muting: muting) if source_id
      [[:create, new_set], *pf_group_move_requests(nil, group_id), *([[:clone, source]] if source)]
    end

    def pf_change_refused_path
      @permission_set ? permission_forge.permission_set_path(@permission_set) : permission_forge.permission_sets_path
    end

    def back_to_set
      pf_back_or(permission_forge.permission_set_path(@permission_set))
    end

    def change_set
      PermissionForge::Admin::ChangeSet.new(permission_set: @permission_set, params: pf_hash_param(:pf))
    end

    # --- create / duplicate -----------------------------------------------------

    def load_new_form
      @groups = PermissionForge::PermissionSetGroup.order(:name)
      @sources = PermissionForge::PermissionSet.order(:name).to_a
      @start_from = params[@muting ? :start_from_muting : :start_from_granting].to_s
      @group_id = params[:permission_set_group_id].to_s
    end

    def name_error(name)
      return t('permission_forge.errors.admin.set_name_blank') if name.blank?
      return t('permission_forge.errors.admin.set_name_taken') if PermissionForge::Admin::PermissionSetFactory.name_taken?(name)

      nil
    end

    # A group that is chosen but not one id of an existing group ("1abc",
    # which the database would read as 1 while the lock reads it as no
    # group; an id that names nothing) is refused, never read as no group.
    def group_error
      return if requested_group_id.nil? || requested_group

      PermissionForge::Admin::ErrorSentence.sentence(:permission_set_group,
                                                     t('permission_forge.validations.permission_set.group_missing'))
    end

    # The posted group id, cast once with RecordId (as the lock casts it):
    # nil when blank, false when it is not an id.
    def requested_group_id
      return @requested_group_id if defined?(@requested_group_id)

      value = params[:permission_set_group_id]
      @requested_group_id = value.blank? ? nil : (PermissionForge::Admin::RecordId.cast(value) || false)
    end

    # The group the id the lock judged names, or nil.
    def requested_group
      @requested_group ||= requested_group_id && PermissionForge::PermissionSetGroup.find_by(id: requested_group_id)
    end

    def build_set
      group = requested_group
      source = @sources.find { |ps| ps.id.to_s == @start_from && ps.is_muting == @muting }
      PermissionForge::Admin::PermissionSetFactory.create({ name: @name, is_muting: @muting, permission_set_group: group },
                                                          source: source)
    end
  end
end
