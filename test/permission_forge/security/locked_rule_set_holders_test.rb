# frozen_string_literal: true

require 'test_helper'
require_relative 'shipped_api_authorization'
require_relative '../virtual_field_models'
require_relative '../sti_models'
require_relative '../sti_base_models'

module PermissionForge
  module Security
    # The record rules of every granting set a person holds apply together
    # (PermissionRuleApplier combines them with AND), so holding a granting
    # set that carries an active rule less — removed, or an earlier end date —
    # lifts the rule for anybody who keeps Read on the model through another
    # set. On a locked set that is a widening change, and the lock refuses it
    # (Admin::EditableLock.widening_lock): such a set's holders are frozen
    # both ways, in the admin screens and the JSON API. "Remove all access"
    # still removes every granting assignment together, in one transaction.
    class LockedRuleSetHoldersTest < ActionDispatch::IntegrationTest
      include ShippedApiAuthorization

      ROOT = '/permission_forge'
      FROZEN_ALERT = 'permission_forge.flash.locked_widening_rules'
      class SecondDestroyFailed < StandardError; end

      # Every way the admin and the API offer to hold a set less: what the
      # request does to the assignment when it passes (:page renders a
      # confirmation and changes nothing yet), and the end date the
      # assignment starts with.
      WAYS = {
        'Remove (confirmation page)' => [:page, nil, ->(a, _set) { get "#{ROOT}/assignments/#{a.id}/remove" }],
        'Remove' => [:removed, nil, ->(a, _set) { delete "#{ROOT}/assignments/#{a.id}" }],
        'bulk revoke (confirmation page)' => [:page, nil, lambda { |a, set|
          get "#{ROOT}/permission_sets/#{set.id}/bulk_assignment/revoke", params: { user_ids: [a.user_id] }
        }],
        'bulk revoke' => [:removed, nil, lambda { |a, set|
          delete "#{ROOT}/permission_sets/#{set.id}/bulk_assignment/revoke", params: { user_ids: [a.user_id] }
        }],
        'Undo of an assign' => [:removed, nil, ->(a, _set) { post "#{ROOT}/assignments/undo", params: { ids: [a.id] } }],
        'an end date set' => [:shortened, nil, ->(a, _set) { patch "#{ROOT}/assignments/#{a.id}", params: { expiry: '1w' } }],
        'an end date moved earlier' => [:shortened, 90, ->(a, _set) { patch "#{ROOT}/assignments/#{a.id}", params: { expiry: '1w' } }],
        'API DELETE …/users/:uuid' => [:removed, nil, lambda { |a, set|
          delete "#{ROOT}/api/permission_sets/#{set.uuid}/users/#{a.uuid}"
        }],
        'API bulk revoke' => [:removed, nil, lambda { |a, set|
          post "#{ROOT}/api/permission_sets/#{set.uuid}/users/bulk", params: { user_ids: [a.user_id], bulk_action: 'revoke' }
        }]
      }.freeze

      setup do
        @old_forgery = ActionController::Base.allow_forgery_protection
        ActionController::Base.allow_forgery_protection = false
        @open = create_customer(name: 'Open')
        @closed = create_customer(name: 'Closed')
        # Read on Customer with no rule: the person keeps Read when the rule set goes.
        @reader = create_permission_set(name: 'Customer reader')
        create_resource(permission_set: @reader, name: 'Customer', read_access: true)
      end

      teardown do
        ActionController::Base.allow_forgery_protection = @old_forgery
        Current.user = nil
      end

      # A granting set with Read on Customer and a rule "name is Open", in one
      # of five states: :active (the rule applies), :no_rule, :inactive_rule,
      # :inactive_resource, :view_all (the row also has View All, which a
      # Muting Permission Set can take away: the set still restricts).
      def rule_set(state = :active, locked: true)
        set = create_permission_set(name: PermissionForge::PermissionSet.unique_name("Open accounts #{state}"))
        resource = create_resource(permission_set: set, name: 'Customer', read_access: true, view_all: state == :view_all)
        unless state == :no_rule
          create_permission_set_rule(permission_set: set, resource: resource, name: 'Open only', field_name: 'name',
                                     field_value: 'Open', operator: 'equal', include_nulls: false,
                                     is_active: state != :inactive_rule)
        end
        resource.update!(is_active: false) if state == :inactive_resource
        set.update!(is_editable: false) if locked
        set
      end

      # A person who holds `set` (with an end date `days` ahead, or none) and @reader.
      def holder_of(set, days)
        person = create_user(name: 'Pat Person')
        create_permission_set_user(user: person, permission_set: @reader)
        assignment = create_permission_set_user(user: person, permission_set: set,
                                                expires_at: days && days.days.from_now.end_of_day)
        [person, assignment]
      end

      # The Customer ids the person reads, through a fresh instance (no memo).
      def rows_for(person)
        Current.user = User.find(person.id)
        Customer.permission_scoped.order(:id).pluck(:id)
      ensure
        Current.user = nil
      end

      def lock_refusals(set)
        PermissionForge::AuditEvent.where(event: 'admin.lock_refused').for_record(set).count
      end

      def perform(way, assignment, set)
        instance_exec(assignment, set, &WAYS.fetch(way).last)
      end

      def api?(way) = way.start_with?('API')

      def assert_refused(way, set)
        if api?(way)
          assert_response :forbidden, way
        else
          assert_response :redirect, way
          assert_equal I18n.t(FROZEN_ALERT), flash[:alert], way
        end
        assert_equal 1, lock_refusals(set), way
      end

      test 'every way to hold a locked rule set less is refused, and the person reads the same rows after' do
        WAYS.each do |way, (_effect, days, _request)|
          set = rule_set
          person, assignment = holder_of(set, days)
          before = rows_for(person)
          assert_equal [@open.id], before, "#{way}: the rule set limits the person to the open account"

          perform(way, assignment, set)

          assert_refused(way, set)
          kept = PermissionForge::PermissionSetUser.find_by(id: assignment.id)
          assert kept, "#{way}: the assignment stays"
          assert_equal assignment.expires_at&.floor(6)&.iso8601(6).to_s, kept.expires_at&.iso8601(6).to_s, "#{way}: the end date stays"
          assert_equal before, rows_for(person), "#{way}: the person reads the same rows"
        end
      end

      # An ended assignment applies nothing (PermissionSetUser.active_assignments),
      # so its removal gives nobody anything, and the lock lets it go.
      test 'an ended assignment of a locked rule set can be removed, and the person reads the same rows' do
        set = rule_set
        assert PermissionForge::Admin::EditableLock.restricts_holders?(set)
        ['Remove (confirmation page)', 'Remove', 'API DELETE …/users/:uuid'].each do |way|
          person, assignment = holder_of(set, nil)
          assignment.update_columns(expires_at: 2.days.ago)
          before = rows_for(person)
          assert PermissionForge::Admin::EditableLock.permits?(assignment.reload, :revoke), "#{way}: Remove is offered"

          perform(way, assignment, set)

          assert_equal 0, lock_refusals(set), way
          way == 'Remove (confirmation page)' ? assert_response(:success) : assert_not(PermissionForge::PermissionSetUser.exists?(assignment.id), way)
          assert_equal before, rows_for(person), "#{way}: the same rows"
        end
        _person, current = holder_of(set, 3)
        assert_not PermissionForge::Admin::EditableLock.permits?(current, :revoke), 'an assignment that has not ended stays frozen'
      end

      test 'the same changes pass on a locked granting set with no rule, an inactive rule or a rule on an inactive Resource' do
        %i[no_rule inactive_rule inactive_resource].each do |state|
          WAYS.each do |way, (effect, days, _request)|
            set = rule_set(state)
            _person, assignment = holder_of(set, days)
            label = "#{state}: #{way}"

            perform(way, assignment, set)

            assert_equal 0, lock_refusals(set), label
            kept = PermissionForge::PermissionSetUser.find_by(id: assignment.id)
            case effect
            when :page then assert_response :success, label
            when :removed then assert_nil kept, label
            when :shortened then assert_operator kept.expires_at, :<, 8.days.from_now, label
            end
          end
        end
      end

      # Whether a rule is skipped is read from the person's merged entry: a
      # Muting Permission Set that takes View All away makes the rule of a
      # View All row apply, so such a set restricts its holders too.
      test 'a locked set whose row has View All still keeps its holders when a Muting set takes View All away' do
        %w[Remove API].each do |way|
          set = rule_set(:view_all)
          person, assignment = holder_of(set, nil)
          muting = create_permission_set(name: "No View All #{way}", is_muting: true)
          create_resource(permission_set: muting, name: 'Customer', read_access: false, view_all: true)
          create_permission_set_user(user: person, permission_set: muting)
          before = rows_for(person)
          assert_equal [@open.id], before, "#{way}: the mute lets the rule apply"

          if way == 'API'
            delete "#{ROOT}/api/permission_sets/#{set.uuid}/users/#{assignment.uuid}"
            assert_response :forbidden
          else
            delete "#{ROOT}/assignments/#{assignment.id}"
            assert_equal I18n.t(FROZEN_ALERT), flash[:alert]
          end

          assert_equal 1, lock_refusals(set), way
          assert PermissionForge::PermissionSetUser.exists?(assignment.id), way
          assert_equal before, rows_for(person), way
        end
      end

      test 'a locked rule in an unlocked set does not freeze the set\'s holders' do
        set = rule_set(:active, locked: false)
        set.resources.each { |resource| resource.update!(is_editable: false) }
        set.permission_set_rules.each { |rule| rule.update!(is_editable: false) }
        person, assignment = holder_of(set, nil)
        _other, api_assignment = holder_of(set, nil)

        delete "#{ROOT}/assignments/#{assignment.id}"
        delete "#{ROOT}/api/permission_sets/#{set.uuid}/users/#{api_assignment.uuid}"

        assert_response :ok
        assert_equal 0, lock_refusals(set)
        assert_not PermissionForge::PermissionSetUser.exists?(permission_set_id: set.id)
        assert_equal [@open.id, @closed.id], rows_for(person), 'holders belong to the set: its lock decides'
      end

      test 'Remove all access removes the locked rule set with every other granting set and keeps a locked Muting Permission Set' do
        set = rule_set
        person, = holder_of(set, nil)
        muting = create_permission_set(name: 'No exports', is_muting: true)
        create_resource(permission_set: muting, name: 'Customer', read_access: false, edit_access: true)
        muting.update!(is_editable: false)
        kept = create_permission_set_user(user: person, permission_set: muting)

        get "#{ROOT}/people/#{person.id}/remove_all"
        assert_response :success
        delete "#{ROOT}/people/#{person.id}/remove_all"

        assert_response :redirect
        assert_equal 0, lock_refusals(set)
        assert_equal [kept.id], PermissionForge::PermissionSetUser.where(user_id: person.id).pluck(:id),
                     'every granting set goes together, so no rule is lifted while a grant stays'
      end

      test 'Remove all access is all or nothing' do
        set = rule_set
        person, = holder_of(set, nil)
        before = PermissionForge::PermissionSetUser.where(user_id: person.id).order(:id).pluck(:id)
        destroyed = 0
        original = PermissionForge::PermissionSetUser.instance_method(:destroy!)
        replace_method(PermissionForge::PermissionSetUser, :destroy!) do
          destroyed += 1
          raise SecondDestroyFailed if destroyed == 2

          original.bind_call(self)
        end

        assert_raises(SecondDestroyFailed) { delete "#{ROOT}/people/#{person.id}/remove_all" }

        assert_equal 2, destroyed
        assert_equal before, PermissionForge::PermissionSetUser.where(user_id: person.id).order(:id).pluck(:id)
        assert_equal [@open.id], rows_for(person)
      ensure
        PermissionForge::PermissionSetUser.send(:remove_method, :destroy!) if PermissionForge::PermissionSetUser.method_defined?(:destroy!, false)
      end

      # A field row restricts the person as a rule does: the merged answer of
      # a field is read and edit OR-ed, the mask AND-ed with the first
      # masking row's strategy, and a row in any set replaces a declared
      # extra field's implicit grant (ExtraFieldDefaults). A locked granting
      # set with no rule, Read and Edit on `model` and one field row `field`.
      def field_set(model, field, resource_active: true, **row)
        set = create_permission_set(name: PermissionForge::PermissionSet.unique_name("Fields #{model}"))
        resource = create_resource(permission_set: set, name: model, read_access: true, edit_access: true)
        create_resource_field(resource: resource, name: field, label: field.humanize, **row)
        resource.update!(is_active: false) unless resource_active
        set.update!(is_editable: false)
        set
      end

      # A person who holds `set`, then `other` (the older set's mask strategy wins).
      def field_holder_of(set, other)
        person = create_user(name: 'Pat Person')
        assignment = create_permission_set_user(user: person, permission_set: set)
        create_permission_set_user(user: person, permission_set: other)
        [person, assignment]
      end

      # A granting set with Read and Edit on `model`, and the given field row if any.
      def other_set(model, field = nil, **row)
        set = create_permission_set(name: PermissionForge::PermissionSet.unique_name("Other #{model}"))
        resource = create_resource(permission_set: set, name: model, read_access: true, edit_access: true)
        create_resource_field(resource: resource, name: field, label: field.humanize, **row) if field
        set
      end

      # The person's merged entry for the field, through a fresh instance.
      def field_entry(person, model, field)
        User.find(person.id).permissions_hash.dig(:permissions, :resources, model.to_sym, :fields, field.to_sym)
      end

      def remove_holder(way, assignment, set)
        if api?(way)
          delete "#{ROOT}/api/permission_sets/#{set.uuid}/users/#{assignment.uuid}"
        else
          delete "#{ROOT}/assignments/#{assignment.id}"
        end
      end

      # Removing the holder through the admin and the API is refused, and the
      # person's field answer is the same after.
      def assert_field_frozen(model, field, setup)
        %w[Remove API].each do |way|
          set, other = setup.call
          person, assignment = field_holder_of(set, other)
          before = field_entry(person, model, field)
          yield before, way

          remove_holder(way, assignment, set)

          assert_refused(way, set)
          assert PermissionForge::PermissionSetUser.exists?(assignment.id), "#{way}: the assignment stays"
          assert_equal before, field_entry(person, model, field), "#{way}: the field answer stays"
        end
      end

      test 'a locked set that hides a declared extra field keeps its holders, and the field stays hidden' do
        assert_equal :grant, PermissionForge.configuration.extra_fields_default_access.to_sym
        setup = lambda do
          [field_set('PfVirtualAccount', 'full_address', read_access: false, edit_access: false), other_set('PfVirtualAccount')]
        end

        assert_field_frozen('PfVirtualAccount', 'full_address', setup) do |before, way|
          assert_equal false, before[:read_access], "#{way}: the locked set hides the field"
        end
      end

      test 'a locked set whose masked field decides the mask strategy keeps its holders' do
        setup = lambda do
          [field_set('Customer', 'email', read_access: true, edit_access: true, mask_access: true, mask_strategy: 'full'),
           other_set('Customer', 'email', read_access: true, edit_access: true, mask_access: true, mask_strategy: 'email')]
        end

        assert_field_frozen('Customer', 'email', setup) do |before, way|
          assert_equal [true, 'full'], before.values_at(:mask_access, :mask_strategy), "#{way}: the locked set's strategy"
        end
      end

      test 'a locked set that makes a declared extra field read-only keeps its holders' do
        setup = lambda do
          [field_set('PfVirtualAccount', 'full_address', read_access: true, edit_access: false), other_set('PfVirtualAccount')]
        end

        assert_field_frozen('PfVirtualAccount', 'full_address', setup) do |before, way|
          assert_equal [true, false], before.values_at(:read_access, :edit_access), "#{way}: readable, not editable"
        end
      end

      test 'a locked set whose field rows only grant, or whose hiding row is inactive or on an inactive Resource, lets its holders go' do
        cases = {
          'Edit, unmasked' => -> { field_set('Customer', 'email', read_access: true, edit_access: true, mask_access: false) },
          'Edit on an extra field' => -> { field_set('PfVirtualAccount', 'full_address', read_access: true, edit_access: true) },
          'an inactive Hidden row' => -> { field_set('PfVirtualAccount', 'full_address', read_access: false, is_active: false) },
          'a Hidden row on an inactive Resource' => lambda {
            field_set('PfVirtualAccount', 'full_address', read_access: false, resource_active: false)
          }
        }
        cases.each do |name, build|
          %w[Remove API].each do |way|
            set = build.call
            _person, assignment = field_holder_of(set, other_set('Customer'))

            remove_holder(way, assignment, set)

            assert_equal 0, lock_refusals(set), "#{name}: #{way}"
            assert_not PermissionForge::PermissionSetUser.exists?(assignment.id), "#{name}: #{way}: removed"
          end
        end
      end

      test 'Remove all access removes a locked set that hides or masks a field with every other granting set' do
        hiding = field_set('PfVirtualAccount', 'full_address', read_access: false, edit_access: false)
        masking = field_set('Customer', 'email', read_access: true, mask_access: true)
        person, = field_holder_of(hiding, masking)
        create_permission_set_user(user: person, permission_set: @reader)

        delete "#{ROOT}/people/#{person.id}/remove_all"

        assert_response :redirect
        assert_equal 0, lock_refusals(hiding) + lock_refusals(masking)
        assert_not PermissionForge::PermissionSetUser.exists?(user_id: person.id)
      end

      # The seed pattern of the docs: every action and a row for every
      # column, the timestamps read-only. Such rows do not count, so the
      # lock lets the set's holders go.
      test 'a locked set made with Resource.grant_full_access! lets its holders go' do
        set = create_permission_set(name: 'Admin')
        %w[Customer Supplier].each { |model| PermissionForge::Resource.grant_full_access!(permission_set: set, resource_name: model) }
        set.update!(is_editable: false)
        assert(set.resources.flat_map(&:resource_fields).any? { |field| field.read_access && !field.edit_access }, 'read-only timestamps')

        %w[Remove API].each do |way|
          _person, assignment = holder_of(set, nil)

          remove_holder(way, assignment, set)

          assert_equal 0, lock_refusals(set), way
          assert_not PermissionForge::PermissionSetUser.exists?(assignment.id), "#{way}: removed"
        end
      end

      # A locked set with a row on the subclass PfStiBugTicket (`flags`), and
      # an unlocked one with every action on its base and Edit on `title`.
      def ticket_sets(**flags)
        every = { read_access: true, create_access: true, edit_access: true, delete_access: true }
        narrow = create_permission_set(name: PermissionForge::PermissionSet.unique_name('Bug tickets'))
        create_resource(permission_set: narrow, name: 'PfStiBugTicket', **every.merge(flags))
        narrow.update!(is_editable: false)
        base = create_permission_set(name: PermissionForge::PermissionSet.unique_name('Tickets'))
        tickets = create_resource(permission_set: base, name: 'PfStiTicket', **every)
        create_resource_field(resource: tickets, name: 'title', label: 'Title', read_access: true, edit_access: true)
        [narrow, base]
      end

      # What the person may do with bug tickets and their title, through a fresh instance.
      def bug_ticket_answer(person)
        user = User.find(person.id)
        names = PermissionForge::ResourceChain.names(PfStiBugTicket)
        { readable: PermissionForge::ResourceChain.readable?(user, names),
          edit: PermissionForge::ResourceChain.grants?(user, names, :edit_access),
          delete: PermissionForge::ResourceChain.grants?(user, names, :delete_access),
          title: PermissionForge::ResourceChain.field_permissions(user, names, :title) }
      end

      # A subclass answers with its nearest entry's flags, and is read only
      # when every entry along its chain grants read.
      test 'a locked set whose row on a single-table subclass grants less than every action keeps its holders, one with every action does not' do
        { 'Read only' => { create_access: false, edit_access: false, delete_access: false },
          'Create only' => { read_access: false, edit_access: false, delete_access: false } }.each do |label, flags|
          %w[Remove API].each do |way|
            narrow, base = ticket_sets(**flags)
            person, assignment = field_holder_of(narrow, base)
            before = bug_ticket_answer(person)

            remove_holder(way, assignment, narrow)

            assert_refused(way, narrow)
            assert PermissionForge::PermissionSetUser.exists?(assignment.id), "#{label}: #{way}: the assignment stays"
            assert_equal before, bug_ticket_answer(person), "#{label}: #{way}: the same answer"
          end
        end
        narrow, base = ticket_sets
        _person, assignment = field_holder_of(narrow, base)

        remove_holder('API', assignment, narrow)

        assert_equal 0, lock_refusals(narrow)
        assert_not PermissionForge::PermissionSetUser.exists?(assignment.id), 'every action: removed'
      end

      # A set with a Resource on `model` (every action unless `flags` says
      # otherwise) and the given field rows, locked unless told; the other
      # set has every action on `other` and Edit on `title`.
      def family_sets(model, other, rows: {}, locked: true, **flags)
        every = { read_access: true, create_access: true, edit_access: true, delete_access: true }
        set = create_permission_set(name: PermissionForge::PermissionSet.unique_name("Family #{model}"))
        resource = create_resource(permission_set: set, name: model, **every.merge(flags))
        rows.each { |field, row| create_resource_field(resource: resource, name: field.to_s, label: field.to_s.humanize, **row) }
        set.update!(is_editable: false) if locked
        open = create_permission_set(name: PermissionForge::PermissionSet.unique_name("Family #{other}"))
        granted = create_resource(permission_set: open, name: other, **every)
        create_resource_field(resource: granted, name: 'title', label: 'Title', read_access: true, edit_access: true)
        [set, open]
      end

      # The classes of a single table read through one chain, so a base row
      # without Read, or a read-only row on a column of the base or the
      # subclass, keeps closed what the other set opens on the subclass.
      test 'a locked set on a class that shares its table keeps its holders where its row closes what another set opens on the subclass' do
        read_only = { read_access: true, edit_access: false, mask_access: false }
        {
          'a base row without Read' => ['PfStiTicket', 'PfStiBugTicket', {},
                                        { read_access: false, create_access: false, edit_access: false, delete_access: false }],
          'a read-only title on the base' => ['PfStiTicket', 'PfStiBugTicket', { title: read_only }, {}],
          'a read-only title on the subclass' => ['PfStiBugTicket', 'PfStiTicket', { title: read_only }, {}]
        }.each do |label, (model, other, rows, flags)|
          loose, loose_other = family_sets(model, other, rows: rows, locked: false, **flags)
          person, assignment = field_holder_of(loose, loose_other)
          before = bug_ticket_answer(person)
          remove_holder('Remove', assignment, loose)
          assert_not_equal before, bug_ticket_answer(person), "#{label}: leaving an unlocked twin gives more"

          %w[Remove API].each do |way|
            set, open = family_sets(model, other, rows: rows, **flags)
            person, assignment = field_holder_of(set, open)
            before = bug_ticket_answer(person)

            remove_holder(way, assignment, set)

            assert_refused(way, set)
            assert PermissionForge::PermissionSetUser.exists?(assignment.id), "#{label}: #{way}: the assignment stays"
            assert_equal before, bug_ticket_answer(person), "#{label}: #{way}: the same answer"
          end
        end
      end

      # The attributes of a sticky note the person may write, through a fresh instance.
      def note_writable(person)
        Current.user = User.find(person.id)
        params = { 'title' => 'x', 'created_at' => 'x', 'updated_at' => 'x' }
        PermissionForge::Services::PermitsAttributes.call(resource: PfStiStickyNote, permitted_params: params).keys.sort
      ensure
        Current.user = nil
      end

      # Resource.grant_full_access! writes Rails' timestamps read-only, and
      # along a single-table chain the strictest row that configures a field
      # wins: such a set on a base keeps the subclass's timestamps read-only
      # where another set opens them.
      test 'a locked set made with Resource.grant_full_access! on a class that shares its table keeps its holders, its timestamps read-only' do
        generated = lambda do |locked|
          set = create_permission_set(name: PermissionForge::PermissionSet.unique_name('Notes admin'))
          PermissionForge::Resource.grant_full_access!(permission_set: set, resource_name: 'PfStiNote')
          set.update!(is_editable: false) if locked
          set
        end
        sticky = lambda do
          set = create_permission_set(name: PermissionForge::PermissionSet.unique_name('Sticky notes'))
          resource = create_resource(permission_set: set, name: 'PfStiStickyNote', read_access: true, create_access: true,
                                     edit_access: true, delete_access: true)
          %w[title created_at updated_at].each do |field|
            create_resource_field(resource: resource, name: field, label: field.humanize, read_access: true, edit_access: true)
          end
          set
        end
        person, assignment = field_holder_of(generated.call(false), sticky.call)
        assert_equal %w[title], note_writable(person)
        remove_holder('Remove', assignment, assignment.permission_set)
        assert_equal %w[created_at title updated_at], note_writable(person), 'leaving an unlocked twin gives more'

        %w[Remove API].each do |way|
          set = generated.call(true)
          person, assignment = field_holder_of(set, sticky.call)

          remove_holder(way, assignment, set)

          assert_refused(way, set)
          assert PermissionForge::PermissionSetUser.exists?(assignment.id), "#{way}: the assignment stays"
          assert_equal %w[title], note_writable(person), "#{way}: the timestamps stay read-only"
        end
      end

      # A Muting Permission Set subtracts only from an entry the person has,
      # and one that names a subclass reaches that subclass alone: the
      # locked set's every-action row on the subclass is what it acts on.
      # On the shipped :block, where only the subclass's chain is read.
      test 'a locked set on a single-table subclass that grants every action keeps its holders while a Muting set names the subclass' do
        PermissionForge.configuration.unconfigured_field_strategy = :block
        full = { read_access: true, edit_access: true, mask_access: false }
        {
          'a mute of Read' => [{}, { read_access: true }],
          'a mute that forces the mask of the title' => [{ title: full },
                                                         { fields: { 'title' => { read_access: false, edit_access: false, mask_access: true } } }]
        }.each do |label, (rows, muted)|
          build = lambda do |locked|
            set, open = family_sets('PfStiBugTicket', 'PfStiTicket', rows: rows, locked: locked)
            person, assignment = field_holder_of(set, open)
            mute = create_permission_set(name: PermissionForge::PermissionSet.unique_name('Mute bug tickets'), is_muting: true)
            resource = create_resource(permission_set: mute, name: 'PfStiBugTicket', read_access: muted.fetch(:read_access, false))
            muted.fetch(:fields, {}).each { |field, row| create_resource_field(resource: resource, name: field, label: field.humanize, **row) }
            create_permission_set_user(user: person, permission_set: mute)
            [set, person, assignment]
          end
          loose, person, assignment = build.call(false)
          before = bug_ticket_answer(person)
          remove_holder('Remove', assignment, loose)
          assert_not_equal before, bug_ticket_answer(person), "#{label}: leaving an unlocked twin gives more"

          %w[Remove API].each do |way|
            set, person, assignment = build.call(true)
            before = bug_ticket_answer(person)

            remove_holder(way, assignment, set)

            assert_refused(way, set)
            assert PermissionForge::PermissionSetUser.exists?(assignment.id), "#{label}: #{way}: the assignment stays"
            assert_equal before, bug_ticket_answer(person), "#{label}: #{way}: the same answer"
          end
        end
      end

      # Under a strategy that reads a field with no row (here :pass_through),
      # a mute of a field acts only on the person's entry of it: the locked
      # set's row is what the mute hides.
      test 'under a strategy that reads a field with no row, a locked set keeps its holders while a Muting set names its model' do
        PermissionForge.configuration.unconfigured_field_strategy = :pass_through
        record = create_customer(name: 'Open', email: 'pat.person@example.com')
        build = lambda do |locked|
          set = field_set('Customer', 'email', read_access: true, edit_access: true, mask_access: false)
          set.update!(is_editable: true) unless locked
          person, assignment = field_holder_of(set, other_set('Customer', 'name', read_access: true, edit_access: true))
          mute = create_permission_set(name: PermissionForge::PermissionSet.unique_name('Hide the email'), is_muting: true)
          muted = create_resource(permission_set: mute, name: 'Customer', read_access: false)
          create_resource_field(resource: muted, name: 'email', label: 'Email', read_access: true, edit_access: false, mask_access: false)
          create_permission_set_user(user: person, permission_set: mute)
          [set, person, assignment]
        end
        loose, person, assignment = build.call(false)
        assert_nil email_seen(person, record)
        remove_holder('Remove', assignment, loose)
        assert_equal 'pat.person@example.com', email_seen(person, record), 'leaving an unlocked twin shows the email'

        %w[Remove API].each do |way|
          set, person, assignment = build.call(true)

          remove_holder(way, assignment, set)

          assert_refused(way, set)
          assert PermissionForge::PermissionSetUser.exists?(assignment.id), "#{way}: the assignment stays"
          assert_nil email_seen(person, record), "#{way}: the email stays hidden"
        end
      end

      # A mask a Muting Permission Set forces is the full mask, so a row
      # that does not mask decides no style, and a set of such rows can go
      # (on the shipped :block; under a strategy that reads a field with no
      # row, a mute of the model keeps the set's holders, as tested above).
      test 'a locked set whose rows only grant lets its holders go, and a mask a Muting set forces stays the full mask' do
        PermissionForge.configuration.unconfigured_field_strategy = :block
        record = create_customer(name: 'Open', email: 'pat.person@example.com')
        %w[Remove API].each do |way|
          plain = field_set('Customer', 'email', read_access: true, edit_access: true, mask_access: false, mask_strategy: 'full')
          masking = other_set('Customer', 'email', read_access: true, mask_access: true, mask_strategy: 'email')
          person, assignment = field_holder_of(plain, masking)
          mute = create_permission_set(name: "Force the mask #{way}", is_muting: true)
          muted = create_resource(permission_set: mute, name: 'Customer', read_access: false)
          create_resource_field(resource: muted, name: 'email', label: 'Email', read_access: false, edit_access: false, mask_access: true)
          create_permission_set_user(user: person, permission_set: mute)
          assert_equal '********', email_seen(person, record), way

          remove_holder(way, assignment, plain)

          assert_equal 0, lock_refusals(plain), way
          assert_not PermissionForge::PermissionSetUser.exists?(assignment.id), "#{way}: removed"
          assert_equal '********', email_seen(person, record), "#{way}: the same mask after"
        end
      end

      # What the person's request reads from the Customer's email (the masking getter).
      def email_seen(person, record)
        Current.user = User.find(person.id)
        Customer.unscoped.find(record.id).email
      ensure
        Current.user = nil
      end

      test 'the refusal names the frozen holders in en, sq and mk, and the flash and the API show it' do
        set = rule_set
        _person, assignment = holder_of(set, nil)
        sentences = %i[en sq mk].map { |locale| I18n.t(FROZEN_ALERT, locale: locale, raise: true) }

        assert_equal 3, sentences.uniq.size
        delete "#{ROOT}/assignments/#{assignment.id}"
        assert_equal sentences.first, flash[:alert]
        assert_not_equal I18n.t('permission_forge.flash.locked_widening'), flash[:alert]

        delete "#{ROOT}/api/permission_sets/#{set.uuid}/users/#{assignment.uuid}"
        assert_response :forbidden
        assert_equal sentences.first, response.parsed_body.dig('error', 'messages'), 'the API says why too'
      end

      test 'the API refuses an assignment to a locked granting set with the granting sentence' do
        set = create_permission_set(name: PermissionForge::PermissionSet.unique_name('Locked granting'))
        set.update!(is_editable: false)
        person = create_user(name: 'Pat Person')
        url = "#{ROOT}/api/permission_sets/#{set.uuid}/users"
        requests = [[url, { user_id: person.id }], ["#{url}/bulk", { user_ids: [person.id], bulk_action: 'assign' }]]

        requests.each do |path, params|
          post path, params: params

          assert_response :forbidden, path
          assert_equal I18n.t('permission_forge.flash.locked_widening'), response.parsed_body.dig('error', 'messages'), path
        end
        assert_not set.permission_set_users.exists?
        assert_equal requests.size, lock_refusals(set)
      end

      test 'the API refuses a removal from a locked Muting Permission Set with the muting sentence' do
        set = create_permission_set(name: PermissionForge::PermissionSet.unique_name('Locked muting'), is_muting: true)
        set.update!(is_editable: false)
        assignment = create_permission_set_user(user: create_user(name: 'Pat Person'), permission_set: set)
        url = "#{ROOT}/api/permission_sets/#{set.uuid}/users"
        requests = [
          -> { delete "#{url}/#{assignment.uuid}" },
          -> { post "#{url}/bulk", params: { user_ids: [assignment.user_id], bulk_action: 'revoke' } }
        ]

        requests.each do |request|
          request.call

          assert_response :forbidden
          assert_equal I18n.t('permission_forge.flash.locked_widening_muting'), response.parsed_body.dig('error', 'messages')
        end
        assert PermissionForge::PermissionSetUser.exists?(assignment.id)
        assert_equal requests.size, lock_refusals(set)
      end

      test 'bulk revoke refuses an ended assignment of a locked rule set, in the admin and the API' do
        ['bulk revoke', 'API bulk revoke'].each do |way|
          set = rule_set
          _person, assignment = holder_of(set, nil)
          assignment.update_columns(expires_at: 2.days.ago)

          perform(way, assignment, set)

          assert_refused(way, set)
          assert PermissionForge::PermissionSetUser.exists?(assignment.id), way
        end
      end
    end
  end
end
