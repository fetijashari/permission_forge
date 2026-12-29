require 'test_helper'
require_relative '../sti_models'

module PermissionForge
  module Security
    # A count of the records a rule lets through is a value oracle: with
    # `email equal 'x'` an admin would learn whether a row holds that value,
    # one probe per guess. Services::RuleMatchCount therefore answers only
    # what the viewer could count by reading: the rows their own access lets
    # them read, compared on values the gem's own reads hand them as stored.
    # The property test proves the numbers are right; the differential test
    # proves nothing the viewer cannot read changes them.
    class RuleMatchCountAccessTest < ActiveSupport::TestCase
      SEED = 20_261_221
      COUNT = 60
      FIELDS = %w[title status email owner_id].freeze
      OPERATORS = %w[equal not_equal in not_in is_null is_not_null contains starts_with greater_than less_than].freeze
      TEXTS = %w[alpha beta open closed a@example.com b@example.com al].freeze
      LISTS = ['alpha, beta', 'open', 'closed, open', 'b@example.com'].freeze
      KINDS = %i[no_read own_rules masked hidden view_all own_current_user].freeze

      RuleCount = PermissionForge::Services::RuleMatchCount

      setup do
        PermissionForge.configuration.unconfigured_field_strategy = :block
        @owner = create_user
        @stranger = create_user
        @viewers = KINDS.to_h { |kind| [kind, viewer(kind)] }
        seed_rows
      end

      # A viewer, with the access the kind names, on PfStiTicket.
      def viewer(kind)
        user = create_user
        set = create_permission_set
        create_permission_set_user(user: user, permission_set: set)
        resource = create_resource(permission_set: set, name: 'PfStiTicket', read_access: kind != :no_read, view_all: kind == :view_all)
        field_rows(resource, kind)
        own_rules(set, resource, kind, user)
        user.regenerate_permissions
        user
      end

      def field_rows(resource, kind)
        create_resource_field(resource: resource, name: 'title', label: 'Title', read_access: kind != :hidden)
        create_resource_field(resource: resource, name: 'status', label: 'Status', read_access: true)
        create_resource_field(resource: resource, name: 'owner_id', label: 'Owner', read_access: true)
        create_resource_field(resource: resource, name: 'email', label: 'Email', read_access: true,
                              mask_access: kind == :masked, mask_strategy: 'email')
      end

      def own_rules(set, resource, kind, user)
        case kind
        when :own_rules, :view_all
          create_permission_set_rule(permission_set: set, resource: resource, name: 'Open', field_name: 'status',
                                     operator: 'equal', field_value: 'open', include_nulls: false)
        when :own_current_user
          create_permission_set_rule(permission_set: set, resource: resource, name: 'Own', field_name: 'owner_id',
                                     operator: 'equal', field_value: 'current_user', include_nulls: false)
          @own_current_user = user
        end
      end

      def seed_rows
        owners = [@owner.id, @stranger.id, nil, @viewers[:own_current_user].id]
        [['alpha', 'open', 'a@example.com'], ['beta', 'closed', 'b@example.com'], [nil, 'open', nil],
         ['alpha', nil, 'b@example.com'], ['al', 'open', 'a@example.com']].each_with_index do |(title, status, email), index|
          PfStiTicket.create!(title: title, status: status, email: email, owner_id: owners[index % owners.size], secret: "s#{index}")
        end
      end

      # Generated rules, the same for every run (SEED).
      def self.rules
        random = Random.new(SEED)
        Array.new(COUNT) do
          operator = OPERATORS.sample(random: random)
          field = FIELDS.sample(random: random)
          { field_name: field, operator: operator, field_value: value_for(operator, field, random),
            include_nulls: random.rand(2).zero? }
        end
      end

      def self.value_for(operator, field, random)
        return '' if %w[is_null is_not_null].include?(operator)
        return %w[1 50000 current_user].sample(random: random) if field == 'owner_id' && !%w[in not_in].include?(operator)
        return field == 'owner_id' ? '1, 50000' : LISTS.sample(random: random) if %w[in not_in].include?(operator)

        TEXTS.sample(random: random)
      end

      def any_resource(viewer)
        set = PermissionForge::PermissionSetUser.find_by!(user_id: viewer.id).permission_set
        set.resources.find_by!(name: 'PfStiTicket')
      end

      def count(viewer, attrs, as: nil)
        rule = PermissionForge::PermissionSetRule.new(resource: any_resource(viewer), name: 'Probe', **attrs)
        rule.permission_set = rule.resource.permission_set
        RuleCount.call(rule: rule, viewer: viewer, as: as, scope: PfStiTicket.all)
      end

      # --- the reference: what the viewer could count by reading ---------------------

      # How each operator compares a value read as stored, in Ruby (LIKE is
      # case-insensitive on every database the suite runs on).
      ORDER = ->(value, target, op) { value.is_a?(Integer) ? value.public_send(op, Integer(target)) : value.to_s.public_send(op, target.to_s) }
      COMPARE = {
        'equal' => ->(value, target) { value.to_s == target.to_s },
        'not_equal' => ->(value, target) { value.to_s != target.to_s },
        'in' => ->(value, target) { target.to_s.split(',').map(&:strip).include?(value.to_s) },
        'not_in' => ->(value, target) { !target.to_s.split(',').map(&:strip).include?(value.to_s) },
        'contains' => ->(value, target) { value.to_s.downcase.include?(target.to_s.downcase) },
        'starts_with' => ->(value, target) { value.to_s.downcase.start_with?(target.to_s.downcase) },
        'greater_than' => ->(value, target) { ORDER.call(value, target, :>) },
        'less_than' => ->(value, target) { ORDER.call(value, target, :<) }
      }.freeze

      # nil when the viewer could not count it by reading (no Read, or a value
      # read as something else than stored), else [matching, total] counted in
      # Ruby over the records permission_scoped hands the viewer under the
      # strict read settings, compared on the values the masked readers hand
      # them.
      def reference(viewer, attrs, as: nil)
        config = PermissionForge.configuration
        config.nil_user_strategy = :deny
        config.no_read_access_strategy = :deny
        return if RecordReadAccess.denied?(viewer, PfStiTicket)

        read = values_read_by(viewer, attrs[:field_name])
        [read.values.count { |value| matches?(attrs, value, as) }, read.size] if read == stored_values(read.keys, attrs[:field_name])
      end

      # id => the value the viewer reads, for every record permission_scoped hands them.
      def values_read_by(viewer, field)
        Current.user = viewer
        PfStiTicket.permission_scoped.to_a.to_h { |record| [record.id, record.public_send(field)] }
      ensure
        Current.user = nil
      end

      def stored_values(ids, field)
        PermissionForge.without_permission_scope { PfStiTicket.unscoped.where(id: ids).pluck(:id, field).to_h }
      end

      def matches?(attrs, value, person)
        operator = attrs[:operator]
        target = attrs[:field_value] == 'current_user' ? person&.id : attrs[:field_value]
        nulls = attrs[:include_nulls] && %w[equal not_equal in not_in].include?(operator)
        return operator == 'is_null' || nulls if value.nil?
        return operator == 'is_not_null' if %w[is_null is_not_null].include?(operator)

        COMPARE.fetch(operator).call(value, target)
      end

      def usable?(attrs)
        attrs[:field_name] != 'owner_id' || !%w[contains starts_with].include?(attrs[:operator])
      end

      # --- the proof ----------------------------------------------------------------

      test 'the answer equals what the viewer could count by reading' do
        outcomes = Hash.new(0)
        mismatches = []
        @viewers.each do |kind, viewer|
          self.class.rules.select { |attrs| usable?(attrs) }.each do |attrs|
            person = attrs[:field_value] == 'current_user' ? @owner : nil
            result = count(viewer, attrs, as: person)
            expected = reference(viewer, attrs, as: person)
            outcomes[result.status] += 1
            if result.counted?
              mismatches << [kind, attrs, :numbers, [result.matching, result.total], expected] unless [result.matching, result.total] == expected
            elsif expected
              mismatches << [kind, attrs, :refused_a_readable_count, result.reason]
            end
          end
        end

        assert_empty mismatches, mismatches.map(&:inspect).join("\n")
        assert_operator outcomes[:counted], :>=, 100, outcomes.inspect
        assert_operator outcomes[:unavailable], :>=, 40, outcomes.inspect
      end

      # Each mutation is out of the viewer's sight: rows their own rules do not
      # let them read, and values of fields they do not read as stored.
      UNSEEN_FIELDS = { no_read: %w[title status email owner_id], own_rules: %w[secret], masked: %w[email secret],
                        hidden: %w[title secret], view_all: %w[secret], own_current_user: %w[secret] }.freeze

      def mutate_unseen(kind)
        unseen = UNSEEN_FIELDS.fetch(kind)
        PfStiTicket.find_each do |ticket|
          ticket.update_columns(unseen.to_h { |field| [field, unseen_value(field, ticket)] })
        end
        add_unseen_rows(kind)
      end

      def unseen_value(field, ticket)
        field == 'owner_id' ? @owner.id : "#{field}-#{ticket.id}-changed"
      end

      def add_unseen_rows(kind)
        case kind
        when :own_rules then 3.times { |i| PfStiTicket.create!(title: 'alpha', status: 'closed', email: "x#{i}@example.com", owner_id: @owner.id) }
        when :own_current_user then 3.times { PfStiTicket.create!(title: 'alpha', status: 'open', owner_id: @stranger.id) }
        when :no_read then 3.times { PfStiTicket.create!(title: 'alpha', status: 'open') }
        end
      end

      test 'rows and values the viewer cannot read do not change the answer' do
        rules = self.class.rules.select { |attrs| usable?(attrs) && attrs[:field_value] != 'current_user' }
        changed = []
        @viewers.each do |kind, viewer|
          before = rules.map { |attrs| count(viewer, attrs) }
          mutate_unseen(kind)
          after = rules.map { |attrs| count(viewer, attrs) }
          rules.each_with_index { |attrs, i| changed << [kind, attrs, before[i], after[i]] unless before[i] == after[i] }
          PfStiTicket.delete_all
          seed_rows
        end

        assert_empty changed, changed.map(&:inspect).join("\n")
      end

      test 'no viewer, no Read, a masked or hidden field, a secret column: no number under the shipped defaults' do
        config = PermissionForge.configuration
        assert_equal :bypass, config.nil_user_strategy
        assert_equal :rules_only, config.no_read_access_strategy

        status = { field_name: 'status', operator: 'equal', field_value: 'open', include_nulls: false }
        rule = PermissionForge::PermissionSetRule.new(resource: any_resource(@viewers[:masked]), name: 'Probe', **status)
        assert_equal :no_viewer, RuleCount.call(rule: rule, viewer: nil, scope: PfStiTicket.all).reason
        assert_equal :no_viewer, RuleCount.call(rule: rule, viewer: Object.new, scope: PfStiTicket.all).reason
        assert_equal :not_readable, count(@viewers[:no_read], status).reason
        assert_equal :field_not_readable, count(@viewers[:masked], status.merge(field_name: 'email', field_value: 'a@example.com')).reason
        assert_equal :field_not_readable, count(@viewers[:hidden], status.merge(field_name: 'title', field_value: 'alpha')).reason
        assert_equal :secret_column, count(@viewers[:view_all], status.merge(field_name: 'secret', field_value: 's1')).reason

        config.rule_secret_column_patterns = []
        assert_equal :field_not_readable, count(@viewers[:masked], status.merge(field_name: 'secret', field_value: 's1')).reason,
                     'with the secret patterns off, an unconfigured column is still not read as stored'
      end

      test 'a field a loaded single-table subclass hides gives no number' do
        viewer = @viewers[:masked]
        set = PermissionForge::PermissionSetUser.find_by!(user_id: viewer.id).permission_set
        bug = create_resource(permission_set: set, name: 'PfStiBugTicket', read_access: true)
        create_resource_field(resource: bug, name: 'title', label: 'Title', read_access: false)
        viewer.regenerate_permissions

        title = { field_name: 'title', operator: 'equal', field_value: 'alpha', include_nulls: false }
        assert_equal :field_not_readable, count(viewer, title).reason

        bug.update!(read_access: false)
        viewer.regenerate_permissions
        assert_equal :not_readable, count(viewer, title.merge(field_name: 'status', field_value: 'open')).reason
      end

      # A join rule is counted only without a scope (a scope bounds the
      # rule's model, not the rows the join reads): tenancy off here.
      test 'a join rule is counted only when every model on its path is readable and unrestricted for the viewer' do
        PermissionForge.configuration.tenant_model = nil
        user = create_user
        set = create_permission_set
        create_permission_set_user(user: user, permission_set: set)
        customer = create_resource(permission_set: set, name: 'Customer', read_access: true)
        create_resource_field(resource: customer, name: 'supplier_id', label: 'Supplier', read_access: true)
        acme = create_supplier(name: 'Acme')
        globex = create_supplier(name: 'Globex')
        [acme, acme, globex, nil].each { |supplier| create_customer(supplier: supplier) }
        rule = PermissionForge::PermissionSetRule.new(resource: customer, permission_set: set, name: 'Acme', join_type: 'joins',
                                                      field_accessor_path: 'supplier', field_name: 'name', operator: 'equal',
                                                      field_value: 'Acme', include_nulls: false)
        counted = -> { user.regenerate_permissions && RuleCount.call(rule: rule, viewer: user) }

        assert_equal :path_not_readable, counted.call.reason, 'no Supplier entry'
        supplier = create_resource(permission_set: set, name: 'Supplier', read_access: false)
        assert_equal :path_not_readable, counted.call.reason, 'Supplier not readable'
        supplier.update!(read_access: true)
        create_resource_field(resource: supplier, name: 'id', label: 'Id', read_access: true)
        rule_on_path = create_permission_set_rule(permission_set: set, resource: supplier, name: 'Own', field_name: 'owner_id',
                                                  operator: 'equal', field_value: 'current_user', include_nulls: false)
        assert_equal :path_not_readable, counted.call.reason, 'Supplier read through rules of the viewer'
        rule_on_path.destroy!
        name = create_resource_field(resource: supplier, name: 'name', label: 'Name', read_access: true, mask_access: true, mask_strategy: 'full')
        assert_equal :field_not_readable, counted.call.reason, 'the compared field is masked on the path'
        name.update!(mask_access: false)

        result = counted.call
        assert_equal [:counted, 2, 4], [result.status, result.matching, result.total]
      end

      test 'with a tenant model, a count needs a scope and a current tenant' do
        assert PermissionForge.configuration.tenant_enabled?
        rule = PermissionForge::PermissionSetRule.new(resource: any_resource(@viewers[:masked]), name: 'Probe', field_name: 'status',
                                                      operator: 'equal', field_value: 'open', include_nulls: false)
        viewer = @viewers[:masked]
        assert_equal :tenant_missing, RuleCount.call(rule: rule, viewer: viewer).reason

        previous = ActsAsTenant.test_tenant
        ActsAsTenant.test_tenant = nil
        ActsAsTenant.without_tenant do
          assert_equal :tenant_missing, RuleCount.call(rule: rule, viewer: viewer, scope: PfStiTicket.all).reason
        end
      ensure
        ActsAsTenant.test_tenant = previous
      end

      test 'without tenancy the scope defaults to every row of the model, default scopes kept' do
        PermissionForge.configuration.tenant_model = nil
        rule = PermissionForge::PermissionSetRule.new(resource: any_resource(@viewers[:masked]), name: 'Probe', field_name: 'status',
                                                      operator: 'equal', field_value: 'open', include_nulls: false)
        result = RuleCount.call(rule: rule, viewer: @viewers[:masked])
        assert_equal [:counted, 3, 5], [result.status, result.matching, result.total]
      end
    end
  end
end
