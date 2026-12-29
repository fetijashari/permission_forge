# frozen_string_literal: true

require 'test_helper'

module PermissionForge
  # PermissionForge::PendingChange: what config.admin_change_authorization
  # is handed as a fourth argument when it declares one, and the rule that
  # decides whether it does.
  class PendingChangeTest < ActiveSupport::TestCase
    # Answers #call with four parameters.
    class FourParameters
      def call(_controller, _action, _record, _change) = true
    end

    # Answers #call with three parameters.
    class ThreeParameters
      def call(_controller, _action, _record) = true
    end

    # Answers #call through method_missing, and says so.
    class Forwarding
      def method_missing(name, *args)
        name == :call ? args.size.positive? : super
      end

      def respond_to_missing?(name, include_private = false)
        name == :call || super
      end
    end

    # Answers #call through method_missing without saying so.
    class Unannounced
      def method_missing(name, *args) # rubocop:disable Style/MissingRespondToMissing -- the case under test
        name == :call ? args.size.positive? : super
      end
    end

    VIEW = ->(record) { record.class.find(record.id_in_database).tap(&:readonly!).freeze }

    setup do
      @resource = create_resource(permission_set: create_permission_set(name: 'Sales rep'), read_access: true)
      @field = create_resource_field(resource: @resource, name: 'email', label: nil, read_access: true) # a generated label
    end

    test 'a callable opts in by a fourth positional parameter' do
      table = {
        'a lambda with three parameters' => [->(_controller, _action, _record) { true }, false],
        'a lambda with four' => [->(_controller, _action, _record, _change) { true }, true],
        'a lambda with an optional fourth' => [->(_controller, _action, _record, _change = nil) { true }, true],
        'a proc with four' => [proc { |_controller, _action, _record, _change| true }, true],
        'a proc with three' => [proc { |_controller, _action, _record| true }, false],
        'a method object with four' => [method(:four_parameters?), true],
        'a method object with three' => [method(:three_parameters?), false],
        'a method object made a proc' => [method(:four_parameters?).to_proc, true],
        'an object whose call takes four' => [FourParameters.new, true],
        'an object whose call takes three' => [ThreeParameters.new, false],
        'an object answering call through method_missing' => [Forwarding.new, false],
        'an object answering call without saying so' => [Unannounced.new, false],
        'a bare splat' => [->(*_args) { true }, false],
        'three and a splat' => [->(_controller, _action, _record, *_rest) { true }, false],
        'a keyword-only fourth' => [->(_controller, _action, _record, change:) { change }, false],
        'a curried lambda of four' => [->(_controller, _action, _record, _change) { true }.curry, false],
        'Symbol#to_proc' => [:itself.to_proc, false],
        'no hook' => [nil, false]
      }

      table.each do |name, (hook, expected)|
        assert_equal expected, PermissionForge::PendingChange.taken_by?(hook), name
      end
    end

    test 'a save asks its hook once' do
      save = PermissionForge::Admin::ChangeSave.new
      asked = 0

      assert save.ask?
      save.ask([@field]) { asked += 1 }

      assert_not save.ask?, 'a second question of the same save asks nothing'
      assert_equal 1, asked
      assert_equal [@field], save.records
    end

    test 'a pending change is frozen; its copy is read-only and frozen' do
      @field.name = 'phone'
      change = pending_for(:update, @field)

      assert change.frozen?
      assert change.changes.frozen?
      assert change.changes.all?(&:frozen?)
      assert change.pending.frozen? && change.pending.readonly?
      assert_raises(FrozenError) { change.pending.name = 'mobile' }
      assert_raises(FrozenError, ActiveRecord::ReadOnlyRecord) { change.pending.save }
      assert_raises(FrozenError) { change.changes.first.to << 'x' }
      assert_raises(FrozenError) { change.changes << change.changes.first }
    end

    test 'the copy is not the object the request saves through, which is left as it was' do
      @field.name = 'phone'
      change = pending_for(:update, @field)

      assert_not_same @field, change.pending
      assert_equal 'email', @field.label, 'the label the save itself will write'
      assert_equal 'phone', change.pending.label, 'as the save will store it'
      assert_equal 'phone', change.pending.name
      assert_equal({ 'name' => 'phone' }, @field.changes_to_save.transform_values(&:last))
    end

    test 'the pending copy is the row as the save stores it, and the changes are what the save changes' do
      @field.name = 'phone'
      change = pending_for(:update, @field)
      @field.save!

      stored = PermissionForge::ResourceField.find(@field.id)
      assert_equal stored.attributes.except(*saved_by_the_save), change.pending.attributes.except(*saved_by_the_save)
      assert_equal([%w[name email phone], %w[label email phone]],
                   change.changes.map { |entry| [entry.attribute, entry.from, entry.to] })
      assert(change.changes.all? { |entry| entry.record.id == @field.id && entry.record.frozen? })
    end

    test 'a deletion has no pending copy' do
      change = pending_for(:destroy, @field, records: [])

      assert_nil change.pending
      assert_empty change.changes
      assert_equal @field.id, change.record.id
    end

    test 'a stored record the save does not change is its own pending copy' do
      group = create_permission_set_group(name: 'Ops')
      view = VIEW.call(group)
      pending = PermissionForge::Admin::PendingChanges.new([@field.tap { |f| f.name = 'phone' }], view: VIEW, originals: {}, locked: false)
      change = pending.for(:add_set, view)

      assert_same view, change.pending
      assert_equal :add_set, change.action
      assert_not change.locked?
      assert_equal %w[name label], change.changes.map(&:attribute)
    end

    test 'a new row lists every value it will be stored with, each from nil' do
      new_field = @resource.resource_fields.build(name: 'phone', read_access: true)
      copy = new_field.dup.tap(&:readonly!).freeze
      originals = { copy => new_field }.compare_by_identity
      change = PermissionForge::Admin::PendingChanges.new([new_field], view: VIEW, originals: originals, locked: true)
                                                     .for(:create, copy)

      assert_same copy, change.record
      assert change.pending.new_record? && change.pending.frozen?
      assert_equal 'phone', change.pending.label, 'the generated label the save stores'
      listed = change.changes.to_h { |entry| [entry.attribute, entry.to] }
      assert_equal({ 'name' => 'phone', 'label' => 'phone', 'read_access' => true, 'resource_id' => @resource.id },
                   listed.slice('name', 'label', 'read_access', 'resource_id'))
      assert(change.changes.all? { |entry| entry.from.nil? && entry.record.equal?(change.pending) })
      assert_empty listed.keys & %w[id uuid created_at updated_at created_by_id updated_by_id]
      assert change.locked?

      new_field.save!
      stored = PermissionForge::ResourceField.find(new_field.id)
      assert_equal stored.attributes.except(*saved_by_the_save), change.pending.attributes.except(*saved_by_the_save)
    end

    test 'entries compare by what they say' do
      first = pending_for(:update, @field.tap { |f| f.name = 'phone' })
      second = pending_for(:update, PermissionForge::ResourceField.find(@field.id).tap { |f| f.name = 'phone' })

      assert_equal first.changes, second.changes
      assert_equal first.changes.first.hash, second.changes.first.hash
    end

    private

    def four_parameters?(_controller, _action, _record, _change) = true

    def three_parameters?(_controller, _action, _record) = true

    def saved_by_the_save = %w[id uuid created_at updated_at created_by_id updated_by_id]

    def pending_for(action, record, records: [record])
      PermissionForge::Admin::PendingChanges.new(records, view: VIEW, originals: {}, locked: true).for(action, VIEW.call(record))
    end
  end
end
