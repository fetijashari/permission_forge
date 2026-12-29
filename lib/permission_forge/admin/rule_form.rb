# frozen_string_literal: true

module PermissionForge
  module Admin
    # Form object behind the rule builder: turns the sentence-style inputs
    # (relationship path, field, operator, adaptive value, "the current user",
    # include empty, join choice) into PermissionSetRule attributes, and lists
    # the choices offered at each step from model reflection (the operators
    # also kept to the ones the host allows: config.admin_rule_operators).
    class RuleForm
      ARITY = {
        'equal' => :one, 'not_equal' => :one, 'less_than' => :one, 'greater_than' => :one,
        'less_than_or_equal' => :one, 'greater_than_or_equal' => :one, 'in' => :list, 'not_in' => :list,
        'contains' => :one, 'not_contains' => :one, 'starts_with' => :one, 'ends_with' => :one,
        'between' => :range, 'is_null' => :none, 'is_not_null' => :none
      }.freeze
      USER_OPERATORS = %w[equal not_equal in not_in is_null is_not_null].freeze
      # The operators whose strategy adds the NULL rows ("or empty").
      NULLABLE = PermissionForge::Operators::Registry::NULL_INCLUDING
      JOINS = %w[auto joins left_joins].freeze
      CURRENT_USER = 'current_user'
      VALUE_ERRORS = { one: :value, list: :list, range: :range }.freeze

      attr_reader :name, :path, :field_name, :operator, :value, :values, :value_from, :value_to,
                  :current_user, :include_nulls, :failure_message, :join, :is_active, :errors

      # @param rule [PermissionSetRule, nil] the stored rule: the inputs with
      #   no params; with params, what a blank name or blocked message is
      #   compared with (Prefill.posted: blank over generated text keeps it),
      #   and the operator it keeps (#operators)
      # @param operators [Array<String>, nil] the operators the host lets the
      #   builder offer (config.admin_rule_operators, read for the request);
      #   nil: every one
      def initialize(resource:, params: nil, rule: nil, catalog: ModelCatalog.new, operators: nil)
        @resource = resource
        @catalog = catalog
        @allowed_operators = operators
        # As stored: an operator assigned to the rule since is not its own.
        @stored_operator = rule.attribute_in_database(:operator).presence if rule&.persisted?
        @errors = {}
        if params
          assign_inputs(RuleFormInput.from_params(normalize(params)))
        else
          assign_inputs(RuleFormInput.from_rule(rule))
          move_to_an_offered_operator if rule.nil?
        end
        # What the save stores: as posted, or the stored generated text a
        # blank leaves as it is (Prefill.posted); the builder keeps showing
        # the inputs as posted.
        @saved_name = Prefill.posted(rule, :name, @name)
        @saved_failure_message = Prefill.posted(rule, :failure_message, @failure_message)
      end

      # --- choices ----------------------------------------------------------------

      def root_model
        @root_model ||= @catalog.find(@resource.name)
      end

      # [[ModelInfo, Association selected or nil], ...] for each path step, plus
      # the model the field is read from.
      def path_steps
        model = root_model
        steps = []
        @path.each do |assoc_name|
          break unless model

          assoc = model.association(assoc_name)
          steps << [model, assoc]
          model = assoc && @catalog.find(assoc.class_name)
        end
        @target_model = model
        steps
      end

      def target_model
        path_steps unless defined?(@target_model)
        @target_model
      end

      # The columns a rule may compare (Operators::RuleColumn.names_for: every
      # column of the table, as the validation accepts them) — not the
      # fields that get rows: a column config.ignored_fields leaves out
      # (`id`) is offered, flagged (#ignored_field?); a virtual field never.
      # A column holding a secret (PermissionForge::SecretColumns) or
      # ciphertext (an attribute declared with `encrypts`:
      # Operators::RuleColumn.encrypted?) is not offered — the model refuses
      # a rule on one — except the one the rule already names, so a rule
      # stored before stays editable as it is.
      def field_options
        @field_options ||= target_model ? build_field_options : []
      end

      # Whether the column gets no field row (config.ignored_fields).
      def ignored_field?(column)
        target_model.ignored_column_names.include?(column.name)
      end

      def column
        field_options.find { |option| option.name == @field_name }
      end

      # The operators the builder offers for the field, in this order: those
      # the column takes (USER_OPERATORS for a column that refers to the user
      # model, else every one), kept to the ones the host allows
      # (`operators:`), plus the stored rule's own operator while the column
      # takes it, so a rule stored before stays editable as it is (as for its
      # column, #field_options). Empty when none is left: #valid? then
      # refuses every operator, and the builder says why.
      def operators
        taken = column&.user_reference? ? USER_OPERATORS : ARITY.keys
        return taken unless @allowed_operators

        taken.select { |operator| @allowed_operators.include?(operator) || operator == @stored_operator }
      end

      # Under a list (`operators:`), an operator the field does not offer
      # becomes the first one it offers: what a new rule starts on ("equal"
      # while it is offered), and what a refresh of the builder shows after
      # the field changes. Nothing when the field offers none, and nothing
      # without a list. Only for a page: a save and the preview take the
      # operator as posted, and #valid? refuses one that is not offered.
      #
      # @return [self]
      def move_to_an_offered_operator
        offered = @allowed_operators && operators
        @operator = offered.first unless offered.blank? || offered.include?(@operator)
        self
      end

      def arity
        ARITY.fetch(@operator, :one)
      end

      def nullable?
        NULLABLE.include?(@operator)
      end

      def user_field?
        column&.user_reference? || false
      end

      def enum_values
        column&.enum_values
      end

      def input_type
        case column&.type
        when :integer, :decimal, :float, :bigint then 'number'
        when :date then 'date'
        when :datetime, :timestamp then 'datetime-local'
        else 'text'
        end
      end

      def follows_relationship?
        @path.any?
      end

      # --- persistence --------------------------------------------------------------

      def valid?
        @errors = {}
        @errors[:name] = :name_blank if @saved_name.blank?
        @errors[:field] = :field if column.nil?
        @errors[:operator] = :operator unless operators.include?(@operator)
        validate_value
        @errors.empty?
      end

      def attributes
        {
          name: @saved_name, field_name: @field_name, operator: @operator, field_value: field_value,
          field_accessor_path: @path.any? ? @path.join('.') : nil, join_type: join_type,
          include_nulls: nullable? && @include_nulls,
          failure_message: @saved_failure_message.presence,
          is_active: @is_active
        }
      end

      def field_value
        case arity
        when :none then nil
        when :list then @values.join(',')
        when :range then [@value_from, @value_to].join(',')
        else @current_user ? CURRENT_USER : @value
        end
      end

      # Rules without a relationship are filter rules (join_type nil).
      def join_type
        return nil if @path.empty?
        return @join if %w[joins left_joins].include?(@join)

        @include_nulls ? 'left_joins' : 'joins'
      end

      def auto_join
        @include_nulls ? 'left_joins' : 'joins'
      end

      private

      # The columns are compared with the database once, by the catalog's
      # model (ModelInfo#column_names, memoized for this form); the builder's
      # list then reads them without asking again.
      def build_field_options
        target_model.column_names
        names = PermissionForge::Operators::RuleColumn.names_for(target_model.klass, verify: false)
        names.reject { |name| name != @field_name && refused_column?(name) }.map { |name| target_model.column(name) }
      end

      # A column the model refuses a new rule on: a secret or an encrypted one.
      def refused_column?(name)
        @secrets ||= PermissionForge::SecretColumns.new
        @secrets.secret?(name) || PermissionForge::Operators::RuleColumn.encrypted?(target_model.klass, name)
      end

      def normalize(params)
        (params.respond_to?(:to_unsafe_h) ? params.to_unsafe_h : params.to_h).deep_stringify_keys
      end

      # Sets the reader ivars (@name, @path, ...) from RuleFormInput.
      def assign_inputs(inputs)
        inputs.each { |key, value| instance_variable_set(:"@#{key}", value) }
      end

      def validate_value
        @errors[:value] = VALUE_ERRORS[arity] if value_missing?
      end

      def value_missing?
        case arity
        when :one then !@current_user && @value.blank?
        when :list then @values.empty?
        when :range then @value_from.blank? || @value_to.blank?
        else false
        end
      end
    end
  end
end
