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
    # the value a mask strategy hands back. A join rule is counted only
    # without a `scope:` (a scope bounds the rule's model, not the rows the
    # join reads): tenancy is off here, so the counts run on every row.
    class RuleMatchCountJoinTest < ActiveSupport::TestCase
      RuleCount = PermissionForge::Services::RuleMatchCount
      ITEM = %w[id title pf_count_owner_id owner_code subject_type subject_id].freeze
      OWNER = %w[id name code].freeze
      NOT_READ = [:unavailable, nil, nil, :path_not_readable].freeze
      STRATEGIES = %i[block warn pass_through mask_all].freeze

      setup do
        PermissionForge.configuration.unconfigured_field_strategy = :block
        PermissionForge.configuration.tenant_model = nil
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

      def count(rule)
        @viewer.regenerate_permissions
        RuleCount.call(rule: rule, viewer: @viewer)
      end

      def numbers(result) = [result.status, result.matching, result.total, result.reason]

      def joined(resource, path)
        rule(resource, join_type: 'joins', field_accessor_path: path, field_name: 'id', operator: 'is_not_null', field_value: '')
      end

      def show(resource, name) = PermissionForge::ResourceField.where(resource: resource, name: name).update_all(read_access: true)

      def hide(resource, name) = PermissionForge::ResourceField.where(resource: resource, name: name).update_all(read_access: false)

      test 'a join rule gives no number through a key the viewer cannot read, on either side of the join' do
        customer = grant('Customer', clear: %w[name domain], hidden: %w[supplier_id])
        supplier = grant('Supplier', clear: %w[id name])
        acme = create_supplier(name: 'Acme')
        globex = create_supplier(name: 'Globex')
        rows = [acme, acme, globex, nil].map { |owner| create_customer(supplier: owner, domain: 'y.example.com') }
        to_acme = rule(customer, join_type: 'joins', field_accessor_path: 'supplier', field_name: 'id', field_value: acme.id.to_s)
        with_y = rule(supplier, join_type: 'joins', field_accessor_path: 'customers', field_name: 'domain', field_value: 'y.example.com')

        assert_equal :field_not_readable, count(rule(customer, field_name: 'supplier_id', field_value: acme.id.to_s)).reason
        answers = -> { [count(to_acme), count(with_y)].map { |result| numbers(result) } }
        before = answers.call
        assert_equal [NOT_READ] * 2, before
        rows.last.update_columns(supplier_id: globex.id) # a value the viewer cannot read
        assert_equal before, answers.call

        PermissionForge::ResourceField.where(name: 'supplier_id').update_all(read_access: true)
        assert_equal [[:counted, 2, 4, nil], [:counted, 2, 2, nil]], answers.call, 'read as stored, the keys are counted'
      end

      test 'a has_many :through rule gives no number unless the viewer reads the join model whole' do
        doc = grant('PfCountDoc', clear: %w[id title])
        grant('PfCountTag', clear: %w[id label])
        docs = Array.new(3) { |index| PfCountDoc.create!(title: "Doc #{index}") }
        tag = PfCountTag.create!(label: 'vip')
        PfCountLink.create!(pf_count_doc_id: docs[0].id, pf_count_tag_id: tag.id)
        tagged = rule(doc, join_type: 'joins', field_accessor_path: 'pf_count_tags', field_name: 'label', field_value: 'vip')

        assert_equal :path_not_readable, count(tagged).reason, 'no entry for the join model'
        link = grant('PfCountLink', clear: %w[id pf_count_tag_id], hidden: %w[pf_count_doc_id])
        assert_equal :path_not_readable, count(tagged).reason, 'a key of the join model is hidden'
        show(link, 'pf_count_doc_id')
        assert_equal [:counted, 1, 3, nil], numbers(count(tagged))

        create_permission_set_rule(permission_set: @set, resource: link, name: 'Pinned', field_name: 'pinned', operator: 'equal',
                                   field_value: 'true', include_nulls: false)
        assert_equal :path_not_readable, count(tagged).reason, 'the join model read through rules of the viewer'
      end

      test 'an association with a scope of its own gives no number' do
        doc = grant('PfCountDoc', clear: %w[id title])
        grant('PfCountLink', clear: %w[id pf_count_doc_id pf_count_tag_id pinned])
        docs = Array.new(3) { |index| PfCountDoc.create!(title: "Doc #{index}") }
        links = docs.map { |each_doc| PfCountLink.create!(pf_count_doc_id: each_doc.id) }
        pinned = joined(doc, 'pinned_links')

        before = numbers(count(pinned))
        assert_equal NOT_READ, before
        links.first.update_columns(pinned: true)
        assert_equal before, numbers(count(pinned))
      end

      test "a joined model's default scope is read like the join: on a column the viewer cannot read, no number" do
        doc = grant('PfCountDoc', clear: %w[id title])
        note = grant('PfCountOpenNote', clear: %w[id pf_count_doc_id], hidden: %w[status])
        docs = Array.new(2) { |index| PfCountDoc.create!(title: "Doc #{index}") }
        PfCountOpenNote.create!(pf_count_doc_id: docs[0].id, status: 'open')
        PfCountOpenNote.create!(pf_count_doc_id: docs[1].id, status: 'closed')
        noted = joined(doc, 'open_notes')

        assert_equal :path_not_readable, count(noted).reason
        show(note, 'status')
        assert_equal [:counted, 1, 2, nil], numbers(count(noted))

        grant('PfCountSqlNote', clear: %w[id pf_count_doc_id status])
        assert_equal :path_not_readable, count(joined(doc, 'sql_notes')).reason, 'a condition written in SQL cannot be judged'
      end

      # Only values matched on the joined model's own columns can be judged:
      # a list of values is counted, a join (its rows are not the ones the
      # viewer reads: an association join drops it), an `or` and a `not` are
      # refused, every column read as stored.
      test "a joined model's default scope that joins, or uses or or not, gives no number; a list of values is counted" do
        doc = grant('PfCountDoc', clear: %w[id title])
        grant('PfCountTag', clear: %w[id label featured])
        %w[PfCountJoinedLink].each { |name| grant(name, clear: %w[id pf_count_doc_id pf_count_tag_id pinned]) }
        %w[PfCountOrNote PfCountNotNote PfCountListNote].each { |name| grant(name, clear: %w[id pf_count_doc_id status]) }
        docs = Array.new(3) { |index| PfCountDoc.create!(title: "Doc #{index}") }
        PfCountLink.create!(pf_count_doc_id: docs[0].id, pf_count_tag_id: PfCountTag.create!(label: 'vip').id)
        PfCountLink.create!(pf_count_doc_id: docs[1].id)
        PfCountListNote.unscoped.create!(pf_count_doc_id: docs[0].id, status: 'open')
        PfCountListNote.unscoped.create!(pf_count_doc_id: docs[1].id, status: 'closed')

        answers = %w[joined_links or_notes not_notes list_notes].to_h { |path| [path, numbers(count(joined(doc, path)))] }
        assert_equal({ 'joined_links' => NOT_READ, 'or_notes' => NOT_READ, 'not_notes' => NOT_READ,
                       'list_notes' => [:counted, 1, 3, nil] }, answers)
      end

      # An association join takes a joined model's default scope's conditions
      # and joins only: with a limit, an offset, a group, a having (alone
      # too), a FROM or a WITH of its own, the join would compare rows the
      # joined model does not read. `distinct` and `select` choose no other
      # rows.
      test "a joined model's default scope with a limit, an offset, a group, a having, a FROM or a WITH gives no number" do
        doc = grant('PfCountDoc', clear: %w[id title])
        PF_COUNT_SHAPED_NOTES.each_key { |shape| grant("PfCount#{shape.camelize}Note", clear: %w[id pf_count_doc_id status]) }
        docs = Array.new(3) { |index| PfCountDoc.create!(title: "Doc #{index}") }
        PfCountListNote.unscoped.create!(pf_count_doc_id: docs[0].id, status: 'open')
        PfCountListNote.unscoped.create!(pf_count_doc_id: docs[1].id, status: 'closed')
        PfCountListNote.unscoped.create!(pf_count_doc_id: docs[1].id, status: 'open')

        answers = PF_COUNT_SHAPED_NOTES.keys.to_h { |shape| [shape, numbers(count(joined(doc, "#{shape}_notes")))] }
        refused = PF_COUNT_SHAPED_NOTES.keys - %w[distinct select]
        assert_equal(refused.index_with { NOT_READ }.merge('distinct' => [:counted, 2, 3, nil], 'select' => [:counted, 2, 3, nil]), answers)
        assert_includes refused, 'with' if ActiveRecord::Relation.method_defined?(:with)
      end

      # A select written in SQL (`DISTINCT ...`, an aggregate, `DISTINCT ON`)
      # can fold the joined model's rows; an association join leaves it out.
      test "a joined model's default scope with a select written in SQL gives no number; a select of column names is counted" do
        doc = grant('PfCountDoc', clear: %w[id title])
        shapes = PF_COUNT_SQL_SELECT_NOTES.keys + ['select']
        shapes.each { |shape| grant("PfCount#{shape.camelize}Note", clear: %w[id pf_count_doc_id status]) }
        docs = Array.new(3) { |index| PfCountDoc.create!(title: "Doc #{index}") }
        PfCountListNote.unscoped.create!(pf_count_doc_id: docs[0].id, status: 'open')
        PfCountListNote.unscoped.create!(pf_count_doc_id: docs[1].id, status: 'closed')
        PfCountListNote.unscoped.create!(pf_count_doc_id: docs[1].id, status: 'open')

        answers = shapes.to_h { |shape| [shape, numbers(count(joined(doc, "#{shape}_notes")))] }
        assert_equal(PF_COUNT_SQL_SELECT_NOTES.keys.index_with { NOT_READ }.merge('select' => [:counted, 2, 3, nil]), answers)
      end

      test 'a mask strategy that hands back its input still gives no number' do
        PermissionForge.configuration.custom_mask_strategies = { 'digits' => ->(value) { value.match?(/\d/) ? value.gsub(/\d/, '#') : value } }
        ticket = grant('PfStiTicket', clear: %w[title status], masked: { 'email' => 'digits' })
        PfStiTicket.create!(title: 'a', status: 'open', email: 'a1@example.com')
        PfStiTicket.create!(title: 'b', status: 'open', email: 'b2@example.com')

        assert_equal 'probe', PermissionForge::Services::MaskValue.call('probe', strategy: 'digits'), 'the strategy hands the probe back'
        assert_equal :field_not_readable, count(rule(ticket, field_name: 'email', field_value: 'a1@example.com')).reason
      end

      # An unconfigured field is read as stored only where the strategy hands
      # the value back as it is.
      test 'an unconfigured field is counted under pass_through and warn, never under block or mask_all' do
        ticket = grant('PfStiTicket', clear: %w[status])
        PfStiTicket.create!(title: 'a', status: 'open', email: 'a@example.com')
        PfStiTicket.create!(title: 'b', status: 'open', email: 'b@example.com')
        probe = rule(ticket, field_name: 'email', field_value: 'a@example.com')

        answers = STRATEGIES.index_with do |strategy|
          PermissionForge.configuration.unconfigured_field_strategy = strategy
          numbers(count(probe))
        end
        assert_equal({ block: [:unavailable, nil, nil, :field_not_readable], warn: [:counted, 1, 2, nil],
                       pass_through: [:counted, 1, 2, nil], mask_all: [:unavailable, nil, nil, :field_not_readable] }, answers)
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
        assert_equal :field_not_readable, count(aliased).reason
      end

      test 'an operator that is not built in gives no number' do
        ticket = grant('PfStiTicket', clear: %w[title status])
        PfStiTicket.create!(title: 'a', status: 'open')

        assert_equal :custom_operator, count(rule(ticket, field_name: 'title', operator: 'sounds_like', field_value: 'a')).reason
      end

      test 'a Resource that names no model, and a model without a single-column key, give no number' do
        ghost = create_resource(permission_set: @set, name: 'NoSuchModel', read_access: true)
        assert_equal :no_model, count(rule(ghost, field_name: 'title', field_value: 'a')).reason

        ticket = grant('PfStiTicket', clear: %w[title status])
        replace_singleton_method(PfStiTicket, :primary_key) { %w[id type] }
        assert_equal :no_key, count(rule(ticket, field_name: 'title', field_value: 'a')).reason
      ensure
        PfStiTicket.singleton_class.send(:remove_method, :primary_key) if PfStiTicket.singleton_class.method_defined?(:primary_key, false)
      end

      # A link joined on two columns is a list of columns, not one the guard
      # can be asked about: refused whatever the viewer reads.
      test 'a link joined on more than one column gives no number' do
        version = grant('PfCountVersion', clear: %w[id pf_count_doc_id number title])
        page = grant('PfCountPage', clear: %w[id doc_ref heading], hidden: %w[version_number])
        PfCountVersion.create!(pf_count_doc_id: 1, number: 1, title: 'v1')
        PfCountVersion.create!(pf_count_doc_id: 1, number: 2, title: 'v2')
        PfCountPage.create!(doc_ref: 1, version_number: 1, heading: 'Scope')
        paged = joined(version, 'pages')

        assert_equal NOT_READ, numbers(count(paged)), 'the second key column is hidden'
        show(page, 'version_number')
        assert_equal NOT_READ, numbers(count(paged)), 'every column read as stored'
      end

      # The join starts from the model the path is followed from: its own key
      # column, never that of the class that declared the association (an
      # abstract parent, or a parent with a table of its own). Under every
      # unconfigured-field strategy: refused with the key hidden, before and
      # after a row moves to a value the viewer cannot read; counted with every
      # column clear.
      def inherited_answers(model, path:, key:, row:, moved:)
        STRATEGIES.index_with do |strategy|
          PermissionForge.configuration.unconfigured_field_strategy = strategy
          stored = row.read_attribute_before_type_cast(key)
          hidden = inherited_count(model, path, key) do |probe|
            [numbers(count(probe)), row.update_columns(key => moved) && numbers(count(probe))]
          end
          row.update_columns(key => stored)
          hidden + inherited_count(model, path, nil) { |probe| [numbers(count(probe))] }
        end
      end

      def inherited_count(model, path, hidden)
        PermissionForge::Resource.where(permission_set: @set).destroy_all
        resource = grant(model.name, clear: ITEM - [hidden], hidden: [hidden].compact)
        grant('PfCountItem', clear: ITEM) unless model == PfCountItem
        grant('PfCountOwner', clear: OWNER)
        yield rule(resource, join_type: 'joins', field_accessor_path: path, field_name: 'id', field_value: @acme.id.to_s)
      end

      def owners = (@acme, @globex = [%w[Acme AC], %w[Globex GL]].map { |name, code| PfCountOwner.create!(name: name, code: code) })

      test 'a model that inherits an association from an abstract parent gives no number through a key it hides' do
        owners
        items = [@acme, @acme, @globex, nil].map { |owner| PfCountItem.create!(title: 't', pf_count_owner_id: owner&.id) }

        assert_equal STRATEGIES.index_with { [NOT_READ, NOT_READ, [:counted, 2, 4, nil]] },
                     inherited_answers(PfCountItem, path: 'pf_count_owner', key: 'pf_count_owner_id', row: items.last, moved: @acme.id)
      end

      test 'a model with a table of its own gives no number through an inherited key it hides, its parent reading it' do
        owners
        archived = %w[AC AC GL].map { |code| PfCountArchivedItem.create!(title: 't', owner_code: code) }

        assert_equal STRATEGIES.index_with { [NOT_READ, NOT_READ, [:counted, 2, 3, nil]] },
                     inherited_answers(PfCountArchivedItem, path: 'coded_owner', key: 'owner_code', row: archived.last, moved: 'AC')
      end

      # PfStiArchivedTicket inherits :owner from PfStiTicket, which the
      # reflection names as its class; its rows are its own table's.
      test "an association a parent declares is judged on the subclass's own key, for a subclass with a table of its own" do
        grant('User', clear: %w[id email])
        grant('PfStiTicket', clear: %w[id title owner_id])
        archived = grant('PfStiArchivedTicket', clear: %w[id title], hidden: %w[owner_id])
        owner = create_user
        rows = [owner, owner, nil].map { |person| PfStiArchivedTicket.create!(title: 'old', owner_id: person&.id) }
        to_owner = rule(archived, join_type: 'joins', field_accessor_path: 'owner', field_name: 'id', field_value: owner.id.to_s)

        assert_equal PfStiTicket, PfStiArchivedTicket._reflect_on_association(:owner).active_record, 'the reflection names the parent'
        before = numbers(count(to_owner))
        rows.last.update_columns(owner_id: owner.id) # a value the viewer cannot read
        assert_equal [NOT_READ, NOT_READ], [before, numbers(count(to_owner))]
        show(archived, 'owner_id')
        assert_equal [:counted, 3, 3, nil], numbers(count(to_owner))
      end

      # A subclass's rows are found by its type column, which the join then
      # compares too: counted when the viewer reads it as stored, refused
      # when it is hidden, whatever the hidden values are.
      test 'a join to a single-table subclass is counted when its type column is read as stored, and refused when it is hidden' do
        doc = grant('PfCountDoc', clear: %w[id title])
        ticket = grant('PfStiTicket', clear: %w[id title status owner_id type])
        docs = Array.new(2) { |index| PfCountDoc.create!(title: "Doc #{index}") }
        PfStiBugTicket.create!(title: 'bug', status: 'open', owner_id: docs[0].id)
        plain = PfStiTicket.create!(title: 'plain', status: 'open', owner_id: docs[1].id)
        bugs = joined(doc, 'bug_tickets')

        assert_equal [:counted, 1, 2, nil], numbers(count(bugs))
        hide(ticket, 'type')
        before = numbers(count(bugs))
        plain.update_columns(type: 'PfStiBugTicket') # a value the viewer cannot read
        assert_equal [NOT_READ, NOT_READ], [before, numbers(count(bugs))]
      end

      # Its rows are the subclass's: the entries along its own chain decide
      # (a base that says nothing about the key leaves it to them).
      test 'a single-table subclass is judged on its own entries for a key it inherits from its base' do
        grant('User', clear: %w[id email])
        bug = grant('PfStiBugTicket', clear: %w[id title status owner_id type])
        grant('PfStiTicket', clear: %w[id title status type])
        owner = create_user
        2.times { PfStiBugTicket.create!(title: 'bug', status: 'open', owner_id: owner.id) }
        PfStiBugTicket.create!(title: 'bug', status: 'open')
        PfStiTicket.create!(title: 'plain', status: 'open', owner_id: owner.id)
        to_owner = rule(bug, join_type: 'joins', field_accessor_path: 'owner', field_name: 'id', field_value: owner.id.to_s)

        assert_equal [:counted, 2, 3, nil], numbers(count(to_owner)), 'its own entry reads the key'
        hide(bug, 'owner_id')
        assert_equal NOT_READ, numbers(count(to_owner)), 'its own entry hides the key'
      end

      # A row of the joined table may be read as any loaded subclass, with
      # that subclass's entries: every one of them is read whole.
      test 'a join to a model gives no number while a loaded single-table subclass of it is read through rules of the viewer' do
        doc = grant('PfCountDoc', clear: %w[id title])
        grant('PfStiTicket', clear: %w[id title status owner_id type])
        bug = grant('PfStiBugTicket', clear: %w[id title status owner_id type])
        docs = Array.new(2) { |index| PfCountDoc.create!(title: "Doc #{index}") }
        PfStiBugTicket.create!(title: 'bug', status: 'closed', owner_id: docs[0].id)
        tickets = joined(doc, 'tickets')
        assert_equal [:counted, 1, 2, nil], numbers(count(tickets))

        create_permission_set_rule(permission_set: @set, resource: bug, name: 'Open bugs', field_name: 'status', operator: 'equal',
                                   field_value: 'open', include_nulls: false)
        assert_equal NOT_READ, numbers(count(tickets))
      end

      test 'a has_many as: link gives no number when its type column is hidden' do
        acme, globex = %w[Acme Globex].map { |name| PfCountOwner.create!(name: name) }
        PfCountItem.create!(title: 't', subject_type: 'PfCountOwner', subject_id: acme.id)
        other = PfCountItem.create!(title: 'u', subject_type: 'Other', subject_id: globex.id)
        owner = grant('PfCountOwner', clear: OWNER)
        item = grant('PfCountItem', clear: ITEM - %w[subject_type], hidden: %w[subject_type])
        subjects = joined(owner, 'subject_items')

        answers = [numbers(count(subjects))]
        other.update_columns(subject_type: 'PfCountOwner') # a value the viewer cannot read
        answers << numbers(count(subjects))
        assert_equal [NOT_READ] * 2, answers
        show(item, 'subject_type')
        assert_equal [:counted, 2, 2, nil], numbers(count(subjects))
      end

      test 'a :through whose source has a scope of its own gives no number' do
        doc = grant('PfCountDoc', clear: %w[id title])
        grant('PfCountLink', clear: %w[id pf_count_doc_id pf_count_tag_id pinned])
        grant('PfCountTag', clear: %w[id label], hidden: %w[featured])
        docs = Array.new(2) { |index| PfCountDoc.create!(title: "Doc #{index}") }
        tags = Array.new(2) { |index| PfCountTag.create!(label: "T#{index}", featured: index.zero?) }
        docs.zip(tags).each { |each_doc, tag| PfCountLink.create!(pf_count_doc_id: each_doc.id, pf_count_tag_id: tag.id) }
        featured = joined(doc, 'featured_tags')

        answers = [numbers(count(featured))]
        tags.last.update_columns(featured: true) # a value the viewer cannot read
        answers << numbers(count(featured))
        assert_equal [NOT_READ] * 2, answers
      end

      test 'a joined model whose default scope cannot be evaluated gives no number, and raises nothing' do
        doc = grant('PfCountDoc', clear: %w[id title])
        grant('PfCountGuardedNote', clear: %w[id pf_count_doc_id status])
        PfCountGuardedNote.create!(pf_count_doc_id: PfCountDoc.create!(title: 'D').id, status: 'open')
        guarded = joined(doc, 'guarded_notes')
        @viewer.regenerate_permissions

        Thread.current[:pf_count_guarded_notes] = true
        assert_equal NOT_READ, numbers(RuleCount.call(rule: guarded, viewer: @viewer))
      ensure
        Thread.current[:pf_count_guarded_notes] = nil
      end

      test 'a has_and_belongs_to_many path gives no number: its join model is no Resource a set holds' do
        doc = grant('PfCountDoc', clear: %w[id title])
        grant('PfCountTag', clear: %w[id label featured])
        PfCountDoc.create!(title: 'D').labels << PfCountTag.create!(label: 'T')

        assert_equal NOT_READ, numbers(count(joined(doc, 'labels')))
      end

      SLOT = %w[id pf_count_rack_id rank label holder_type holder_id].freeze
      PIN = %w[id pf_count_slot_id serial].freeze

      test 'a key or a type column named as an alias of another column gives no number' do
        rack = grant('PfCountRack', clear: %w[id name])
        grant('PfCountShadowSlot', clear: SLOT - %w[pf_count_rack_id], hidden: %w[pf_count_rack_id])
        grant('PfCountShadowTypeSlot', clear: SLOT - %w[label], hidden: %w[label])
        held = PfCountRack.create!(name: 'R')
        row = PfCountSlot.create!(pf_count_rack_id: held.id, holder_id: held.id, label: 'PfCountRack')
        answers = -> { [joined(rack, 'shadow_slots'), joined(rack, 'shadow_type_slots')].map { |each| numbers(count(each)) } }

        before = answers.call
        row.update_columns(pf_count_rack_id: nil, label: 'Other') # the columns the joins compare, hidden
        assert_equal [[NOT_READ] * 2] * 2, [before, answers.call]
      end

      if defined?(PfCountDistinctSlot)
        test 'a joined model whose default scope uses distinct_on gives no number, and raises nothing' do
          rack = grant('PfCountRack', clear: %w[id name])
          grant('PfCountDistinctSlot', clear: SLOT)
          PfCountSlot.create!(pf_count_rack_id: PfCountRack.create!(name: 'R').id, label: 'x')

          assert_equal NOT_READ, numbers(count(joined(rack, 'distinct_slots')))
        end
      end

      if PF_COUNT_PER_RECORD
        # Two slots on one rack, the first by rank labelled x; the answers
        # before and after that slot's rank (hidden) moves it behind.
        def top_answers(model, path)
          rack = grant(model, clear: %w[id name])
          grant('PfCountRankedSlot', clear: SLOT - %w[rank], hidden: %w[rank])
          held = PfCountRack.create!(name: 'R')
          first, = [[1, 'x'], [2, 'y']].map { |rank, label| PfCountSlot.create!(pf_count_rack_id: held.id, rank: rank, label: label) }
          top_x = rule(rack, join_type: 'joins', field_accessor_path: path, field_name: 'label', field_value: 'x')
          before = numbers(count(top_x))
          first.update_columns(rank: 3)
          [before, numbers(count(top_x))]
        end

        test 'a has_one that limits per record gives no number: the row it joins follows an order column' do
          assert_equal [NOT_READ] * 2, top_answers('PfCountRack', 'top_slot')
        end

        test 'a model that limits every association per record gives no number through its has_one' do
          assert_equal [NOT_READ] * 2, top_answers('PfCountWideRack', 'ranked_slot')
        end

        test 'a :through whose through link limits per record gives no number' do
          rack = grant('PfCountRack', clear: %w[id name])
          grant('PfCountRankedSlot', clear: SLOT - %w[rank], hidden: %w[rank])
          grant('PfCountPin', clear: PIN)
          held = PfCountRack.create!(name: 'R')
          first, second = [1, 2].map { |rank| PfCountSlot.create!(pf_count_rack_id: held.id, rank: rank) }
          PfCountPin.create!(pf_count_slot_id: first.id, serial: 'A')
          PfCountPin.create!(pf_count_slot_id: second.id, serial: 'B')
          pin_a = rule(rack, join_type: 'joins', field_accessor_path: 'top_slot_pins', field_name: 'serial', field_value: 'A')

          answers = [numbers(count(pin_a))]
          first.update_columns(rank: 3) # a value the viewer cannot read
          answers << numbers(count(pin_a))
          assert_equal [NOT_READ] * 2, answers
        end

        test 'a :through whose source limits per record gives no number' do
          rack = grant('PfCountRack', clear: %w[id name])
          grant('PfCountSlot', clear: SLOT)
          grant('PfCountRankedPin', clear: PIN - %w[serial], hidden: %w[serial])
          slot = PfCountSlot.create!(pf_count_rack_id: PfCountRack.create!(name: 'R').id)
          first, = %w[A B].map { |serial| PfCountPin.create!(pf_count_slot_id: slot.id, serial: serial) }
          first_pin = rule(rack, join_type: 'joins', field_accessor_path: 'slot_top_pins', field_name: 'id', field_value: first.id.to_s)

          answers = [numbers(count(first_pin))]
          first.update_columns(serial: 'Z') # a value the viewer cannot read
          answers << numbers(count(first_pin))
          assert_equal [NOT_READ] * 2, answers
        end
      end
    end
  end
end
