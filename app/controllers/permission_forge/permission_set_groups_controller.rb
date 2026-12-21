module PermissionForge
  # Permission Set Groups: purely organisational. Membership never grants
  # access; changes here save immediately and never change anyone's access.
  #
  # @api private
  class PermissionSetGroupsController < ApplicationController
    include PermissionForge::CopyRefusal

    before_action :set_group, except: %i[index create]
    pf_lock_check :reject_locked, only: %i[update destroy confirm_destroy add_set remove_set]
    pf_authorize_changes create: :create, update: :update, duplicate: :clone, destroy: :destroy, confirm_destroy: :destroy,
                         add_set: :update, remove_set: :update

    def index
      load_index
      @new_open = params[:new].present?
    end

    def create
      @group = new_group
      return render_blank_name if @group.name.blank?

      pf_change_save do
        pf_change_ask!(@group)
        @group.save!
      end
      return if performed?

      redirect_to permission_forge.group_path(@group), notice: t('permission_forge.flash.groups.created', name: pf_record_name(@group))
    end

    def show
      @sets = @group.permission_sets.order(:name)
      @other_sets = PermissionForge::PermissionSet.where.not(id: @sets.select(:id)).includes(:permission_set_group).order(:name)
      @members = @group.permission_set_group_users.includes(:user).order(:created_at)
      @candidates = PermissionForge.configuration.assignable_users(exclude_ids: @members.map(&:user_id))
      @people_counts = PermissionForge::PermissionSetUser.active_assignments.group(:permission_set_id).count
    end

    # "Group saved. No one's access changed." for a change; an unchanged
    # group is not saved, and says so (SaveNotice).
    def update
      return redirect_to(group_page, alert: t('permission_forge.errors.admin.group_blank')) if blank_name?(group_params)

      saved = save_group
      return if performed?
      return redirect_to(group_page, alert: PermissionForge::Admin::ErrorSentence.first(@group.errors)) unless saved

      redirect_to group_page, **pf_save_flash(@group) { t('permission_forge.flash.groups.updated') }
    end

    def duplicate
      copy = pf_change_save(ask_first: true) do
        PermissionForge::Services::PermissionSetGroupCloner.call(
          permission_set_group: @group, attrs: { name: t('permission_forge.permission_sets.copy_name', name: @group.name), is_editable: true },
          unlock: true
        )
      end
      return if performed?

      redirect_to permission_forge.group_path(copy), notice: t('permission_forge.flash.groups.duplicated', name: pf_record_name(@group))
    rescue ActiveRecord::RecordInvalid => e
      redirect_to permission_forge.group_path(@group), alert: pf_copy_refused_message(e, pf_record_name(@group))
    end

    def confirm_destroy; end

    def destroy
      name = pf_change_save(ask_first: true) do
        pf_record_name(@group).tap { @group.destroy! }
      end
      return if performed?

      redirect_to permission_forge.groups_path, notice: t('permission_forge.flash.groups.deleted', name: name)
    end

    # Moving a set here also changes the list of the group it is in now: a
    # locked one keeps it (EditableLock.locked_group_for_move), as in the
    # set editor and the API.
    def add_set
      set = pf_change_save { set_added }
      return if performed?

      redirect_to permission_forge.group_path(@group), notice: t('permission_forge.flash.groups.set_added', set: pf_record_name(set))
    end

    def remove_set
      set = pf_change_save { set_removed }
      return if performed?

      redirect_to permission_forge.group_path(@group), notice: t('permission_forge.flash.groups.set_removed', set: pf_record_name(set))
    end

    private

    def set_group
      @group = PermissionForge::PermissionSetGroup.find(params[:id])
    end

    def group_page = permission_forge.group_path(@group)

    # The posted values saved, unless unchanged (SaveNotice); read under a
    # save's lock against the group read there (Admin::Prefill).
    def save_group
      pf_change_save { pf_save_asked(@group, group_params, &:save) }
    end

    # add_set's save: the set moved into the group, unless it, or the
    # locked group it leaves, is locked. Answers the set.
    def set_added
      set = PermissionForge::PermissionSet.find(params[:permission_set_id])
      leaving = PermissionForge::Admin::EditableLock.locked_group_for_move(from: set.permission_set_group_id, to: @group.id)
      return if pf_reject_locked!([set, leaving], group_page)

      set.permission_set_group = @group
      pf_change_ask!(set)
      set.tap(&:save!)
    end

    # remove_set's save: the set taken out of the group, unless it is
    # locked. Answers the set.
    def set_removed
      set = @group.permission_sets.find(params[:permission_set_id])
      return if pf_reject_locked!(set, group_page)

      set.permission_set_group = nil
      pf_change_ask!(set)
      set.tap(&:save!)
    end

    # admin_change_authorization (ChangeAuthorization). Moving a set is an
    # :update of the set, then :add_set / :remove_set of the groups; a copy
    # also copies every set; deleting a group is one :destroy.
    def pf_change_requests(action)
      case action_name
      when 'create' then [[:create, pf_change_copy(new_group)]]
      when 'update' then [[:update, @group], *pf_toggle_requests(@group, group_params)]
      when 'duplicate' then pf_group_clone_requests(@group)
      when 'add_set', 'remove_set' then pf_set_move_requests
      else [[action, @group]]
      end
    end

    def pf_set_move_requests
      if action_name == 'add_set'
        set = PermissionForge::PermissionSet.find(params[:permission_set_id])
        [[:update, set], *pf_group_move_requests(set.permission_set_group_id, @group.id)]
      else
        set = @group.permission_sets.find(params[:permission_set_id])
        [[:update, set], [:remove_set, @group]]
      end
    end

    def pf_change_refused_path
      @group&.persisted? ? group_page : permission_forge.groups_path
    end

    def load_index
      @groups = PermissionForge::PermissionSetGroup.includes(:permission_sets, :permission_set_group_users).order(:name)
      @ungrouped = PermissionForge::PermissionSet.where(permission_set_group_id: nil).order(:name)
    end

    # Re-renders the index with the "new group" form open and an error.
    # The group the form creates, built once: the change hook is asked about
    # a frozen copy of it, and #create saves this same object.
    def new_group
      @new_group ||= PermissionForge::PermissionSetGroup.new(name: pf_text_param(:name), is_active: true, is_editable: true)
    end

    def render_blank_name
      @new_error = t('permission_forge.errors.admin.group_blank')
      @new_open = true
      load_index
      render(:index, status: :unprocessable_entity)
    end

    # A blank name over a generated one, or a blank description over none,
    # is no change (Admin::Prefill.posted).
    def group_params
      attrs = pf_require_hash(:group).permit(:name, :description, :is_active).tap { |permitted| strip_name!(permitted) }
      PermissionForge::Admin::Prefill.posted_attributes(@group, attrs, :name, :description)
      pf_boolean_attributes(attrs, :is_active)
    end

    def strip_name!(attrs)
      attrs[:name] = attrs[:name].to_s.strip if attrs.key?(:name)
    end

    # A name was submitted but is empty.
    def blank_name?(attrs)
      attrs.key?(:name) && attrs[:name].blank?
    end

    def reject_locked
      pf_reject_locked!(@group, permission_forge.group_path(@group))
    end
  end
end
