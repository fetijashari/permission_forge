# frozen_string_literal: true

require 'test_helper'
require_relative 'definitions_fixture'
require_relative '../tenancy/tenancy_test_helper'

module PermissionForge
  module Definitions
    class PlanTest < ActiveSupport::TestCase
      include DefinitionsFixture
      include PermissionForge::Tenancy::TenancyTestHelper

      NEW_SET = 'b0000000-0000-4000-8000-0000000000ff'
      NEW_RESOURCE = 'c0000000-0000-4000-8000-0000000000ff'
      # Every method of the cache store that writes or removes.
      CACHE_WRITERS = %i[write write_permanent write_many delete delete_many expunge expunge_many clear clear_entries
                         purge_entries].freeze

      setup do
        build_definitions
        @document = Definitions.export
      end

      test 'a file of the stored definitions plans every record as unchanged' do
        plan = Definitions.plan(@document)

        assert_not plan.changes?
        assert_equal 12, plan.unchanged.size
        assert_equal({ added: 0, changed: 0, unchanged: 12, absent: 0, conflict: 0 }, plan.counts)
        assert_equal %i[group set set resource resource resource field field action rule custom_permission custom_permission],
                     plan.entries.map(&:kind)
      end

      test 'the dry run lists what is added, what changed in which columns, and what is here but not in the file' do
        document = changed_document(@document) do |definitions|
          sales = definitions['sets'].find { |set| set['uuid'] == UUIDS[:sales] }
          sales['description'] = 'Sales and support'
          sales['group_uuid'] = nil
          customer = sales['resources'].find { |resource| resource['uuid'] == UUIDS[:customer] }
          customer['fields'].reject! { |field| field['uuid'] == UUIDS[:email_field] }
          customer['rules'].first['field_value'] = 'owner'
          customer['rules'].first['is_active'] = false
          definitions['sets'] << new_set
        end
        plan = Definitions.plan(document)

        assert_equal([[:set, NEW_SET], [:resource, NEW_RESOURCE]], plan.added.map { |entry| [entry.kind, entry.uuid] })
        assert_equal NEW_SET, plan.added.last.parent_uuid
        changes = plan.changed.to_h { |entry| [entry.uuid, entry.changes] }
        assert_equal({ 'description' => ['Sales reps', 'Sales and support'], 'group_uuid' => [UUIDS[:group], nil] },
                     changes[UUIDS[:sales]])
        assert_equal({ 'field_value' => %w[current_user owner], 'is_active' => [true, false] }, changes[UUIDS[:own_rule]])
        assert_equal([[:field, UUIDS[:email_field], UUIDS[:customer], 'email']],
                     plan.absent.map { |entry| [entry.kind, entry.uuid, entry.parent_uuid, entry.name] })
        assert plan.changes?
      end

      test 'a stored group or set the file does not hold is absent; the records under it are not listed' do
        document = changed_document(@document) { |definitions| definitions['sets'].reject! { |set| set['uuid'] == UUIDS[:lockdown] } }
        plan = Definitions.plan(document)

        assert_equal([[:set, UUIDS[:lockdown]]], plan.absent.map { |entry| [entry.kind, entry.uuid] })
      end

      test 'a uuid stored under another parent is a conflict, never a move' do
        document = changed_document(@document) do |definitions|
          sales = definitions['sets'].find { |set| set['uuid'] == UUIDS[:sales] }
          customer, supplier = sales['resources'].partition { |resource| resource['uuid'] == UUIDS[:customer] }.map(&:first)
          supplier['fields'] << customer['fields'].shift
        end
        plan = Definitions.plan(document)

        conflict = plan.conflicts.sole
        assert_equal [:field, :other_parent, UUIDS[:supplier]], [conflict.kind, conflict.reason, conflict.parent_uuid]
      end

      test 'the dry run writes nothing' do
        file = changed_file(@document) { |root| root['definitions']['sets'] << new_set }
        before = row_counts
        audit = AuditEvent.unscoped.count
        version = PermissionForge.permissions_cache_version
        writes = []
        statements = []
        subscriber = ->(*, payload) { statements << payload[:sql] if payload[:sql].match?(/\A\s*(INSERT|UPDATE|DELETE|REPLACE|MERGE)\b/i) }

        watching_cache_writes(writes) do
          ActiveSupport::Notifications.subscribed(subscriber, 'sql.active_record') do
            plan = Definitions.plan(Definitions.parse(file))
            assert_equal 2, plan.added.size
          end
        end

        assert_empty statements
        assert_empty writes
        assert_equal before, row_counts
        assert_equal audit, AuditEvent.unscoped.count
        assert_equal version, PermissionForge.permissions_cache_version
      end

      test 'a uuid of another tenant plans exactly as a uuid that exists nowhere' do
        file = changed_file(@document) { |root| root['definitions']['sets'] << new_set }
        nowhere = Definitions.plan(Definitions.parse(file)).entries

        other = Account.create!(name: 'Other tenant')
        within(other) do
          set = create_permission_set(uuid: NEW_SET, name: 'Partners', description: 'Something else')
          create_resource(permission_set: set, uuid: NEW_RESOURCE, name: 'Customer')
        end
        theirs = Definitions.plan(Definitions.parse(file)).entries

        assert_equal nowhere, theirs
        assert_equal %i[added added], theirs.select { |entry| [NEW_SET, NEW_RESOURCE].include?(entry.uuid) }.map(&:status)
      end

      test "another tenant's records are never absent, changed or matched" do
        other = Account.create!(name: 'Other tenant')
        within(other) { create_resource(permission_set: create_permission_set(name: 'Theirs'), name: 'Customer') }

        assert_not Definitions.plan(@document).changes?
      end

      test 'a Resource or rule name in a file is data: no constant is looked up' do
        file = changed_file(@document) do |root|
          set = new_set
          set['resources'].first['name'] = 'Kernel'
          set['resources'] << resource_record('c0000000-0000-4000-8000-0000000000fe', 'NoSuch::Model')
          set['resources'].last['rules'] << rule_record('Object')
          root['definitions']['sets'] << set
        end
        looked_up = []

        recording_constant_lookups(looked_up) do
          Definitions.plan(Definitions.parse(file))
        end

        assert_empty looked_up & %w[Kernel NoSuch::Model Object]
        assert_empty looked_up.grep(/Kernel|NoSuch/)
      end

      # The static half: no line of the definitions code looks up a constant
      # or calls a method by a name it is given.
      test 'the definitions code never resolves a name: no const_get, constantize, send or eval' do
        needle = /\b(?:const_get|constantize|safe_constantize|send|public_send|__send__|instance_variable_get|
                      eval|instance_eval|class_eval|module_eval)\b/x
        root = File.expand_path('../../../lib/permission_forge', __dir__)
        files = [File.join(root, 'definitions.rb'), *Dir[File.join(root, 'definitions', '*.rb')]]
        found = files.flat_map do |file|
          File.readlines(file).each_with_index.filter_map do |line, index|
            "#{File.basename(file)}:#{index + 1}: #{line.strip}" if line.sub(/#.*/, '').match?(needle)
          end
        end

        assert_operator files.size, :>=, 9
        assert_empty found
      end

      test 'the dry run reads one query per kind, whatever the number of rows' do
        small = queries { Definitions.plan(@document) }
        3.times do |index|
          set = create_permission_set(name: "More #{index}")
          resource = create_resource(permission_set: set, name: 'Customer')
          2.times { |field| create_resource_field(resource: resource, name: "field_#{field}") }
        end
        large = queries { Definitions.plan(@document) }

        assert_equal Format::KINDS.size, large.size, large.join("\n")
        assert_equal small.size, large.size
      end

      test 'plan takes a Document' do
        assert_raises(ArgumentError) { Definitions.plan(@document.to_json) }
      end

      test 'an entry is frozen and names its status' do
        plan = Definitions.plan(@document)

        assert plan.frozen?
        assert plan.entries.frozen?
        assert(plan.entries.all? { |entry| entry.changes.frozen? })
        assert_raises(ArgumentError) { plan.with_status(:moved) }
      end

      private

      def new_set
        {
          'uuid' => NEW_SET, 'name' => 'Partners', 'description' => nil, 'is_active' => true, 'is_editable' => true,
          'is_muting' => false, 'requires_session_flag' => nil, 'allowed_ips' => nil, 'allowed_hours_start' => nil,
          'allowed_hours_end' => nil, 'group_uuid' => UUIDS[:group], 'custom_permissions' => [],
          'resources' => [resource_record(NEW_RESOURCE, 'Customer')]
        }
      end

      def resource_record(uuid, name)
        {
          'uuid' => uuid, 'name' => name, 'label' => nil, 'description' => nil, 'is_active' => true, 'is_editable' => true,
          'read_access' => true, 'create_access' => false, 'edit_access' => false, 'delete_access' => false,
          'view_all' => false, 'modify_all' => false, 'fields' => [], 'actions' => [], 'rules' => []
        }
      end

      def rule_record(field_name)
        {
          'uuid' => 'f0000000-0000-4000-8000-0000000000fe', 'name' => 'Odd', 'failure_message' => nil, 'join_type' => nil,
          'field_name' => field_name, 'field_value' => 'Object', 'field_accessor_path' => nil, 'operator' => 'equal',
          'include_nulls' => false, 'is_active' => true, 'is_editable' => true
        }
      end

      def row_counts
        connection = ActiveRecord::Base.connection
        connection.tables.sort.to_h { |table| [table, connection.select_value("SELECT COUNT(*) FROM #{connection.quote_table_name(table)}").to_i] }
      end

      def watching_cache_writes(writes)
        cache = PermissionForge.cache
        CACHE_WRITERS.each do |name|
          original = cache.method(name)
          cache.define_singleton_method(name) do |*args, **options, &block|
            writes << name
            original.call(*args, **options, &block)
          end
        end
        yield
      ensure
        CACHE_WRITERS.each { |name| cache.singleton_class.send(:remove_method, name) if cache.singleton_class.method_defined?(name, false) }
      end

      # Records every name looked up as a constant (the inflector,
      # const_get) or as a model (ModelLookup) inside the block.
      def recording_constant_lookups(looked_up, &)
        recording_inflector(looked_up) { recording_const_get(looked_up) { recording_model_lookups(looked_up, &) } }
      end

      # const_get on the namespaces a name could be looked up from.
      def recording_const_get(looked_up)
        owners = [Object, PermissionForge, PermissionForge::Definitions, ActiveRecord::Base]
        owners.each do |owner|
          owner.define_singleton_method(:const_get) { |name, *rest| (looked_up << name.to_s) && super(name, *rest) }
        end
        yield
      ensure
        owners.each { |owner| owner.singleton_class.send(:remove_method, :const_get) if owner.singleton_class.method_defined?(:const_get, false) }
      end

      def recording_inflector(looked_up)
        inflector = ActiveSupport::Inflector
        names = %i[constantize safe_constantize]
        names.each do |name|
          original = inflector.method(name)
          inflector.define_singleton_method(name) { |text, *rest| (looked_up << text.to_s) && original.call(text, *rest) }
        end
        yield
      ensure
        names.each { |name| inflector.singleton_class.send(:remove_method, name) if inflector.singleton_class.method_defined?(name, false) }
      end

      def recording_model_lookups(looked_up)
        model_for = ModelLookup.method(:model_for)
        replace_singleton_method(ModelLookup, :model_for) { |text| (looked_up << text.to_s) && model_for.call(text) }
        yield
      ensure
        replace_singleton_method(ModelLookup, :model_for, model_for)
      end

      def queries(&)
        statements = []
        subscriber = ->(*, payload) { statements << payload[:sql] unless payload[:name] == 'SCHEMA' }
        ActiveSupport::Notifications.subscribed(subscriber, 'sql.active_record', &)
        statements
      end
    end
  end
end
