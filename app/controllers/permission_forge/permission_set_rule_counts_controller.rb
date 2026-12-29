module PermissionForge
  # The Rules tab's count of the records a stored rule lets through, among
  # those the acting admin can read: the rule builder's count
  # (Admin::RuleMatchCountOption, Services::RuleMatchCount) for a rule as it
  # is stored. Offered where the builder offers its count
  # (config.admin_rule_match_count); else a missing page, before anything is
  # looked up. A count changes nothing, so a lock does not refuse it and the
  # change hook is not asked.
  #
  # A rule that compares the current user is counted for a person who holds
  # the rule's Permission Set (`as_user_id`), chosen from the people list
  # (Admin::PeopleDirectory#pick); the person changes the compared value,
  # never the rows counted. An id that names anybody else is a missing page,
  # the same as one that names nobody. Recorded as admin.rule_match_counted
  # (Audit::AuditedViews), the chosen person as its subject.
  #
  # @api private
  class PermissionSetRuleCountsController < ApplicationController
    # How many holders the picker lists at once; the search narrows them.
    PICKER_LIMIT = 8

    before_action { pf_not_found unless rule_count_option.offered? }
    before_action :set_rule

    def create
      @holder = chosen_holder
      @rule_count = count_rule
      @people = people_directory.pick(query: @query, limit: PICKER_LIMIT, holding: @permission_set) if picker?
      return render(partial: 'panel', locals: panel_locals) if pf_fragment?

      render :create
    end

    private

    # The rule under the Permission Set and the Resource the path names. A
    # Muting Permission Set adds no record rule: nothing to count there.
    def set_rule
      @permission_set = PermissionForge::PermissionSet.find(params[:permission_set_id])
      @resource = @permission_set.resources.find_by!(name: params[:resource_model])
      @rule = @resource.permission_set_rules.find(params[:rule_id])
      pf_not_found if @permission_set.is_muting
    end

    # The person to count for: nil without one (or while searching), else a
    # holder of the set in the people list, or a missing page.
    def chosen_holder
      @query = PermissionForge::Admin::PeopleDirectory.search_text(pf_text_param(:q))
      return if params[:search].present? || params[:as_user_id].blank?

      people_directory.holder(@permission_set, params[:as_user_id]) || pf_not_found
    end

    # The count, kept on the request for the audit event.
    def count_rule
      result = rule_count_option.count_rule(controller: self, rule: @rule, viewer: pf_current_admin, as: @holder)
      request.env[PermissionForge::Audit::AuditedViews::Requests::RULE_COUNT] = { resource: @resource, result: result, person: @holder }
      result
    end

    # The holders are offered for a rule that depends on the person, once
    # the count says so or has counted for one of them.
    def picker?
      per_person = PermissionForge::Operators::ValueTyping.current_user?(@rule.operator, @rule.field_value)
      per_person && (@holder || @rule_count.status == :per_person)
    end

    def panel_locals
      { url: permission_forge.permission_set_resource_rule_count_path(@permission_set, @resource.name, @rule),
        rule: @rule, count: @rule_count, holder: @holder, people: @people, query: @query }
    end
    helper_method :panel_locals

    def rule_count_option
      @rule_count_option ||= PermissionForge::Admin::RuleMatchCountOption.new
    end

    def people_directory
      @people_directory ||= PermissionForge::Admin::PeopleDirectory.new
    end
  end
end
