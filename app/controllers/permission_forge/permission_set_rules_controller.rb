module PermissionForge
  # Record rules (row-level filters) for a Resource, built as sentences.
  #
  # @api private
  class PermissionSetRulesController < ApplicationController
    # The count route while the option does not offer it: a missing page,
    # before the Resource is looked up or its lock asked (no lock refusal,
    # no event).
    before_action(only: :count) { pf_not_found unless rule_count_offered? }
    before_action :set_resource
    before_action :set_rule, only: %i[edit update destroy confirm_destroy toggle]
    pf_lock_check :reject_locked
    pf_authorize_changes create: :create, update: :update, toggle: :update, destroy: :destroy, confirm_destroy: :destroy
    pf_change_rereads :rule_form, :new_rule
    helper_method :rule_builder, :rule_count_offered?

    def new
      @form = build_rule_form
    end

    def create
      save_rule(:new, 'created')
    end

    def edit
      @form = build_rule_form(rule: @rule)
    end

    def update
      save_rule(:edit, 'updated')
    end

    # Re-renders the builder after a relationship/field/operator change; for
    # a stored rule, offering its own operator as the edit page does. Under
    # config.admin_rule_operators an operator the field does not offer shows
    # as the first one it offers (the save still takes the posted one).
    def refresh
      @rule = @resource.permission_set_rules.find_by(id: params[:rule_id])
      @form = build_rule_form(params: rule_params, rule: @rule).move_to_an_offered_operator
      render(@rule ? :edit : :new)
    end

    # The rule being built as the save would answer it (Admin::RulePreview:
    # the first error the save would show, else the sentence the Rules tab
    # draws): the fragment pf_admin.js fetches as the value inputs change;
    # without JS a page of its own. Changes nothing.
    def preview
      stored = @resource.permission_set_rules.find_by(id: params[:rule_id]) if params[:rule_id].present?
      @form = build_rule_form(params: rule_params, rule: stored)
      @preview = PermissionForge::Admin::RulePreview.new(form: @form, resource: @resource, stored: stored)
    end

    # How many records the rule being built lets through, among those the
    # acting admin can read (Admin::RuleMatchCountOption,
    # Services::RuleMatchCount). Only while config.admin_rule_match_count
    # offers it; else a missing page. The builder's count button posts here:
    # pf_admin.js fills the count panel with the fragment; without JS the
    # builder is drawn again with the count. Recorded as
    # admin.rule_match_counted (Audit::AuditedViews). Changes nothing.
    def count
      @rule = @resource.permission_set_rules.find_by(id: params[:rule_id]) if params[:rule_id].present?
      @form = build_rule_form(params: rule_params, rule: @rule)
      @rule_count = count_rule
      return render(partial: 'count', locals: { count: @rule_count }) if pf_fragment?

      render(@rule ? :edit : :new)
    end

    def toggle
      pf_change_save do
        @rule.is_active = !@rule.is_active
        pf_change_ask!(@rule)
        @rule.save!
      end
      return if performed?

      key = @rule.is_active ? 'turned_on' : 'turned_off'
      redirect_to rules_path, notice: t("permission_forge.flash.rules.#{key}", rule: pf_record_name(@rule))
    end

    def confirm_destroy; end

    def destroy
      name = pf_change_save(ask_first: true) do
        pf_record_name(@rule).tap { @rule.destroy! }
      end
      return if performed?

      redirect_to rules_path, notice: t('permission_forge.flash.rules.deleted', rule: name)
    end

    private

    # What the builder page draws: built here, read by the template.
    def rule_builder
      @rule_builder ||= PermissionForge::Admin::RuleBuilder.new(form: @form, resource: @resource, model_errors: @model_errors,
                                                                rule: @rule)
    end

    # The rule the form holds, as the save would answer it (Admin::RulePreview).
    def rule_preview
      PermissionForge::Admin::RulePreview.new(form: @form, resource: @resource, stored: @rule)
    end

    # Whether the builder shows the count button (config.admin_rule_match_count).
    def rule_count_offered? = rule_count_option.offered?

    def rule_count_option
      @rule_count_option ||= PermissionForge::Admin::RuleMatchCountOption.new
    end

    # The count for the form's rule, kept on the request for the audit event.
    def count_rule
      result = rule_count_option.count(controller: self, preview: rule_preview, viewer: pf_current_admin)
      request.env[PermissionForge::Audit::AuditedViews::Requests::RULE_COUNT] = { resource: @resource, result: result }
      result
    end

    def set_resource
      @permission_set = PermissionForge::PermissionSet.find(params[:permission_set_id])
      @resource = @permission_set.resources.find_by!(name: params[:resource_model])
    end

    def set_rule
      @rule = @resource.permission_set_rules.find(params[:id])
    end

    # The rule's chain (rule, Resource, Permission Set), or the Resource's for a new rule.
    def reject_locked
      pf_reject_locked!(@rule || @resource, rules_path)
    end

    # admin_change_authorization (ChangeAuthorization): a new rule as the
    # form would save it; a switch of is_active also asks :toggle.
    def pf_change_requests(action)
      case action_name
      when 'create' then [[:create, pf_change_copy(new_rule)]]
      when 'toggle' then [[:update, @rule], [:toggle, @rule]]
      when 'update' then [[:update, @rule], *pf_toggle_requests(@rule, rule_form.attributes.stringify_keys)]
      else [[action, @rule]]
      end
    end

    # The posted form, read once for the change hook and the save.
    def rule_form
      @rule_form ||= build_rule_form(params: rule_params, rule: @rule)
    end

    # The builder's form, offering the operators the host allows (#rule_operators).
    def build_rule_form(**)
      PermissionForge::Admin::RuleForm.new(resource: @resource, operators: rule_operators, **)
    end

    # config.admin_rule_operators for this request: nil (every operator) or
    # the operator names the builder may offer. A callable is asked once per
    # request, here: the answer lives as long as this controller.
    def rule_operators
      return @rule_operators if defined?(@rule_operators)

      option = PermissionForge.configuration.admin_rule_operators
      @rule_operators = option.respond_to?(:call) ? asked_rule_operators(option) : option
    end

    # A callable's answer, checked as a list set in the initializer is. It
    # receives a read-only copy of the Resource: the request saves through
    # @resource, which the callable never holds.
    def asked_rule_operators(option)
      resource = @resource.class.find(@resource.id).tap(&:readonly!).freeze
      PermissionForge::Configuration::AdminUiSettings.rule_operators(
        option.call(self, resource), 'the callable of admin_rule_operators must answer nil or an Array of operator names'
      )
    end

    # The rule the form creates, built once with what the save writes: the
    # change hook is asked about a frozen copy of it, and #create saves this
    # same object.
    def new_rule
      @new_rule ||= @resource.permission_set_rules.build(permission_set: @permission_set).tap do |rule|
        rule.assign_attributes(rule_form.attributes)
      end
    end

    def pf_change_refused_path = rules_path

    def rules_path
      permission_forge.permission_set_resource_path(@permission_set, @resource.name, tab: 'rules')
    end

    def rule_params
      pf_hash_param(:rule).permit(:name, :field_name, :operator, :value, :values_text, :value_from, :value_to,
                                  :current_user, :include_nulls, :failure_message, :join, :is_active, :remove_step,
                                  path: [], values: [])
    end

    def save_rule(template, flash_key)
      saved = pf_change_save { save_rule_form(template) }
      return if performed?

      if saved == :invalid
        @people_count = pf_people_count(@permission_set)
        return render(template, status: :unprocessable_entity)
      end

      if saved # an unchanged rule is not saved (SaveNotice)
        redirect_to rules_path, **pf_save_flash(@rule) { t("permission_forge.flash.rules.#{flash_key}", rule: pf_record_name(@rule)) }
      else
        @model_errors = @rule.errors
        render template, status: :unprocessable_entity
      end
    end

    # The form and the rule (read again under a save's lock, ChangeAuthorization),
    # then the save: :invalid when the form refuses the values.
    def save_rule_form(template)
      @form = rule_form
      @rule = new_rule if template == :new
      return :invalid unless @form.valid?

      pf_save_asked(@rule, @form.attributes, &:save)
    end
  end
end
