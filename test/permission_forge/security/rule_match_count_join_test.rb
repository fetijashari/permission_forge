require 'test_helper'
require_relative '../sti_models'
require_relative '../rule_count_join_models'

module PermissionForge
  module Security
    # A join rule compares more than its compared column: the join's ON
    # clause compares the keys of every link, a `has_many :through` reads its
    # join model, an association's own scope and a joined model's default
    # scope add their conditions. Services::RuleMatchCount answers a join
    # rule only when the viewer reads every one of those as stored; else a
    # question refused as a filter rule would be answered as a join rule.
    # The attribute guard's own decision says what is read as stored, never
    # the value a mask strategy hands back.
    class RuleMatchCountJoinTest < ActiveSupport::TestCase
      RuleCount = PermissionForge::Services::RuleMatchCount

      setup do
        PermissionForge.configuration.unconfigured_field_strategy = :block
        @viewer = create_user
        @set = create_permission_set
        create_permission_set_user(user: @viewer, permission_set: @set)
      end

      def grant(model, clear: [], hidden: [], masked: {})
        resource = create_resource(permission_set: @set, name: model, read_access: true)
        clear.each { |name| create_resource_field(resource: resource, name: name, label: name, read_access: true) }
        hidden.each { |name| create_resource_field(resource: resource, name: name, label: name, read_access: false) }
        masked.each do |name, strategy|
          create_resource_field(resource: resource, name: name, label: name, read_access: true, mask_access: true, mask_strategy: strategy)
        end
        resource
      end

      def rule(resource, **attrs)
        PermissionForge::PermissionSetRule.new({ resource: resource, permission_set: @set, name: 'Probe', operator: 'equal',
                                                 include_nulls: false }.merge(attrs))
      end

      def count(rule, scope)
        @viewer.regenerate_permissions
        RuleCount.call(rule: rule, viewer: @viewer, scope: scope)
      end

      def numbers(result) = [result.status, result.matching, result.total, result.reason]

      test 'a join rule gives no number through a key the viewer cannot read, on either side of the join' do
        customer = grant('Customer', clear: %w[name domain], hidden: %w[supplier_id])
        supplier = grant('Supplier', clear: %w[id name])
        acme = create_supplier(name: 'Acme')
        globex = create_supplier(name: 'Globex')
        rows = [acme, acme, globex, nil].map { |owner| create_customer(supplier: owner, domain: 'y.example.com') }
        to_acme = rule(customer, join_type: 'joins', field_accessor_path: 'supplier', field_name: 'id', field_value: acme.id.to_s)
        with_y = rule(supplier, join_type: 'joins', field_accessor_path: 'customers', field_name: 'domain', field_value: 'y.example.com')

        assert_equal :field_not_readable, count(rule(customer, field_name: 'supplier_id', field_value: acme.id.to_s), Customer.all).reason
        answers = -> { [count(to_acme, Customer.all), count(with_y, Supplier.all)].map { |result| numbers(result) } }
        before = answers.call
        assert_equal [[:unavailable, nil, nil, :path_not_readable]] * 2, before
        rows.last.update_columns(supplier_id: globex.id) # a value the viewer cannot read
        assert_equal before, answers.call

        PermissionForge::ResourceField.where(name: 'supplier_id').update_all(read_access: true)
        assert_equal [[:counted, 2, 4, nil], [:counted, 2, 2, nil]], answers.call, 'read as stored, the keys are counted'
      end

      test 'a has_many :through rule gives no number unless the viewer reads the join model whole' do
        doc = grant('PfCountDoc', clear: %w[id title])
        grant('PfCountTag', clear: %w[id label])
        docs = Array.new(3) { |index| PfCountDoc.create!(title: "D#{index}") }
        tag = PfCountTag.create!(label: 'vip')
        PfCountLink.create!(pf_count_doc_id: docs[0].id, pf_count_tag_id: tag.id)
        tagged = rule(doc, join_type: 'joins', field_accessor_path: 'pf_count_tags', field_name: 'label', field_value: 'vip')

        assert_equal :path_not_readable, count(tagged, PfCountDoc.all).reason, 'no entry for the join model'
        link = grant('PfCountLink', clear: %w[id pf_count_tag_id], hidden: %w[pf_count_doc_id])
        assert_equal :path_not_readable, count(tagged, PfCountDoc.all).reason, 'a key of the join model is hidden'
        PermissionForge::ResourceField.where(resource: link, name: 'pf_count_doc_id').update_all(read_access: true)
        assert_equal [:counted, 1, 3, nil], numbers(count(tagged, PfCountDoc.all))

        create_permission_set_rule(permission_set: @set, resource: link, name: 'Pinned', field_name: 'pinned', operator: 'equal',
                                   field_value: 'true', include_nulls: false)
        assert_equal :path_not_readable, count(tagged, PfCountDoc.all).reason, 'the join model read through rules of the viewer'
      end

      test 'an association with a scope of its own gives no number' do
        doc = grant('PfCountDoc', clear: %w[id title])
        grant('PfCountLink', clear: %w[id pf_count_doc_id pf_count_tag_id pinned])
        docs = Array.new(3) { |index| PfCountDoc.create!(title: "D#{index}") }
        links = docs.map { |each_doc| PfCountLink.create!(pf_count_doc_id: each_doc.id) }
        pinned = rule(doc, join_type: 'joins', field_accessor_path: 'pinned_links', field_name: 'id', operator: 'is_not_null', field_value: '')

        before = numbers(count(pinned, PfCountDoc.all))
        assert_equal [:unavailable, nil, nil, :path_not_readable], before
        links.first.update_columns(pinned: true)
        assert_equal before, numbers(count(pinned, PfCountDoc.all))
      end

      test "a joined model's default scope is read like the join: on a column the viewer cannot read, no number" do
        doc = grant('PfCountDoc', clear: %w[id title])
        note = grant('PfCountOpenNote', clear: %w[id pf_count_doc_id], hidden: %w[status])
        docs = Array.new(2) { |index| PfCountDoc.create!(title: "D#{index}") }
        PfCountOpenNote.create!(pf_count_doc_id: docs[0].id, status: 'open')
        PfCountOpenNote.create!(pf_count_doc_id: docs[1].id, status: 'closed')
        noted = rule(doc, join_type: 'joins', field_accessor_path: 'open_notes', field_name: 'id', operator: 'is_not_null', field_value: '')

        assert_equal :path_not_readable, count(noted, PfCountDoc.all).reason
        PermissionForge::ResourceField.where(resource: note, name: 'status').update_all(read_access: true)
        assert_equal [:counted, 1, 2, nil], numbers(count(noted, PfCountDoc.all))

        grant('PfCountSqlNote', clear: %w[id pf_count_doc_id status])
        in_sql = rule(doc, join_type: 'joins', field_accessor_path: 'sql_notes', field_name: 'id', operator: 'is_not_null', field_value: '')
        assert_equal :path_not_readable, count(in_sql, PfCountDoc.all).reason, 'a condition written in SQL cannot be judged'
      end

      test 'a mask strategy that hands back its input still gives no number' do
        PermissionForge.configuration.custom_mask_strategies = { 'digits' => ->(value) { value.match?(/\d/) ? value.gsub(/\d/, '#') : value } }
        ticket = grant('PfStiTicket', clear: %w[title status], masked: { 'email' => 'digits' })
        PfStiTicket.create!(title: 'a', status: 'open', email: 'a1@example.com')
        PfStiTicket.create!(title: 'b', status: 'open', email: 'b2@example.com')

        assert_equal 'probe', PermissionForge::Services::MaskValue.call('probe', strategy: 'digits'), 'the strategy hands the probe back'
        assert_equal :field_not_readable, count(rule(ticket, field_name: 'email', field_value: 'a1@example.com'), PfStiTicket.all).reason
      end

      test "a column the rule's query names through a join alias that cannot be told gives no number" do
        customer = grant('Customer', clear: %w[id name supplier_id], masked: { 'email' => 'email' })
        grant('Supplier', clear: %w[id name])
        acme = create_supplier(name: 'Acme')
        create_customer(supplier: acme, email: 'a@example.com')
        create_customer(supplier: acme, email: 'b@example.com')
        aliased = rule(customer, join_type: 'joins', field_accessor_path: 'supplier.customers', field_name: 'customers_suppliers.email',
                                 field_value: 'a@example.com')

        assert PermissionForge::Operators::RuleColumn.for_rule(aliased).equal?(PermissionForge::Operators::RuleColumn::UNKNOWN)
        assert_equal :field_not_readable, count(aliased, Customer.all).reason
      end

      test 'an operator that is not built in gives no number' do
        ticket = grant('PfStiTicket', clear: %w[title status])
        PfStiTicket.create!(title: 'a', status: 'open')

        assert_equal :custom_operator, count(rule(ticket, field_name: 'title', operator: 'sounds_like', field_value: 'a'), PfStiTicket.all).reason
      end

      test 'a Resource that names no model, and a model without a single-column key, give no number' do
        ghost = create_resource(permission_set: @set, name: 'NoSuchModel', read_access: true)
        assert_equal :no_model, count(rule(ghost, field_name: 'title', field_value: 'a'), nil).reason

        ticket = grant('PfStiTicket', clear: %w[title status])
        replace_singleton_method(PfStiTicket, :primary_key) { %w[id type] }
        assert_equal :no_key, count(rule(ticket, field_name: 'title', field_value: 'a'), PfStiTicket.all).reason
      ensure
        PfStiTicket.singleton_class.send(:remove_method, :primary_key) if PfStiTicket.singleton_class.method_defined?(:primary_key, false)
      end
    end
  end
end
