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

    TABS = %w[resources custom_permissions assignments conditions audit].freeze

    pf_exports %i[csv], only: :show # the audit tab
    before_action :set_permission_set, except: %i[index new create]
    pf_lock_check :reject_locked, only: %i[review apply destroy confirm_destroy switch_mode confirm_switch_mode conditions]
    pf_lock_check :reject_locked_group_move, only: %i[create review apply]
    pf_authorize_changes create: :create, review: :update, apply: :update, duplicate: :clone, destroy: :destroy,
                         confirm_destroy: :destroy, switch_mode: :update, confirm_switch_mode: :update, conditions: :update
    pf_change_rereads :change_set, :new_set_request
    pf_change_pages review: -> { change_set.pending_records },
                    confirm_switch_mode: -> { [PermissionForge::PermissionSet.find(@permission_set.id).tap { |set| set.is_muting = !set.is_muting }] }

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

    def create # rubocop:disable Metrics/AbcSize -- the form, its save under the change hook, then the answer
      @muting = new_set_request.muting
      @name = pf_text_param(:name)
      load_new_form
      created = pf_change_save do
        @error = name_error(@name) || group_error
        next if @error

        pf_change_ask!(new_set_request.new_set)
        new_set_request.save
      end
      return if performed?
      return render(:new, status: :unprocessable_entity) if @error

      redirect_to_created(created)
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
      outcome = cache_outcome { pf_apply_change_set { change_set } }
      return if performed?

      redirect_to back_to_set, **pf_applied_flash(change_set, outcome)
    rescue PermissionForge::Admin::ChangeSet::Invalid => e
      redirect_to back_to_set, alert: t('permission_forge.flash.permission_sets.save_failed', errors: e.message)
    end

    def duplicate # rubocop:disable Metrics/AbcSize -- the copy under the change hook, then the notice naming its group
      copy = pf_change_save(ask_first: true) { PermissionForge::Admin::PermissionSetFactory.duplicate(@permission_set) }
      return if performed?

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
      name = pf_change_save(ask_first: true) do
        pf_record_name(@permission_set).tap { @permission_set.destroy! }
      end
      return if performed?

      redirect_to permission_forge.permission_sets_path, notice: t('permission_forge.flash.permission_sets.deleted', name: name)
    end

    def confirm_switch_mode
      load_switch_impact
    end

    # Granting <-> muting. Field flags are kept; their meaning inverts.
    def switch_mode
      pf_change_save do
        @permission_set.is_muting = !@permission_set.is_muting
        pf_change_ask!(@permission_set)
        @permission_set.save!
      end
      return if performed?

      key = @permission_set.is_muting ? 'switched_muting' : 'switched_granting'
      redirect_to permission_forge.permission_set_path(@permission_set),
                  notice: t("permission_forge.flash.permission_sets.#{key}", name: pf_record_name(@permission_set))
    end

    def conditions
      @conditions_form = PermissionForge::Admin::ConditionsForm.new(params) # the re-render reads it back
      attrs = @conditions_form.attributes
      @condition_errors = @conditions_form.errors
      saved = @condition_errors.empty? && pf_change_save { pf_save_asked(@permission_set, attrs, &:save) }
      return if performed?

      if saved # unchanged: not saved (SaveNotice)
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
    # The lock reads the id with RecordId, as the create (#new_set_request)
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
      when 'create' then new_set_request.change_requests(copy: method(:pf_change_copy))
      when 'review', 'apply' then [[:update, @permission_set], *pf_change_set_requests(change_set)]
      when 'duplicate' then [[:clone, @permission_set], *pf_copy_group_requests(@permission_set)]
      when 'switch_mode', 'confirm_switch_mode' then [[:update, @permission_set], [:switch_mode, @permission_set]]
      when 'conditions' then [[:update, @permission_set], [:change_conditions, @permission_set]]
      else [[action, @permission_set]]
      end
    end

    def pf_change_refused_path
      @permission_set ? permission_forge.permission_set_path(@permission_set) : permission_forge.permission_sets_path
    end

    def back_to_set
      pf_back_or(permission_forge.permission_set_path(@permission_set))
    end

    # The request's change set, built once: the change hook is asked about
    # it (#pf_change_requests) and Review and save shows or saves that same
    # object, so a row added or removed between the two is never saved
    # unasked.
    def change_set
      @change_set ||= PermissionForge::Admin::ChangeSet.new(permission_set: @permission_set, params: pf_hash_param(:pf))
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
      return unless new_set_request.group_invalid?

      PermissionForge::Admin::ErrorSentence.sentence(:permission_set_group,
                                                     t('permission_forge.validations.permission_set.group_missing'))
    end

    # The form's group and source, read once (Admin::NewSetRequest) for the
    # create, its error and admin_change_authorization.
    def redirect_to_created(set)
      redirect_to permission_forge.permission_set_path(set), notice: t('permission_forge.flash.permission_sets.created', name: pf_record_name(set))
    end

    # The set the create saves is built there once: the change hook is asked
    # about a frozen copy of it, and #create saves that same object.
    def new_set_request
      @new_set_request ||= PermissionForge::Admin::NewSetRequest.new(params, name: pf_text_param(:name))
    end
  end
end
