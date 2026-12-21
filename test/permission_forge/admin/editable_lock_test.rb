# frozen_string_literal: true

require 'test_helper'

module PermissionForge
  module Admin
    class EditableLockTest < ActiveSupport::TestCase
      setup do
        @set = create_permission_set
        @resource = create_resource(permission_set: @set, edit_access: true)
        # A full grant of the field, and an inactive rule: a locked set with an
        # active rule, or a field row less than a full grant, freezes its
        # holders both ways (see the restricts-its-holders tests below); these
        # tests are about the direction alone.
        @field = create_resource_field(resource: @resource, name: 'email', edit_access: true)
        @rule = create_permission_set_rule(permission_set: @set, resource: @resource, is_active: false)
        @group = create_permission_set_group
      end

      test 'the chain walks up to the permission set, never to the set group' do
        @set.update!(permission_set_group: @group)

        assert_equal [@field, @resource, @set], EditableLock.chain(@field)
        assert_equal [@rule, @resource, @set], EditableLock.chain(@rule)
        assert_equal [@set], EditableLock.chain(@set)
        assert_equal [], EditableLock.chain(nil)
      end

      test 'a new child of a locked parent is locked' do
        @set.update!(is_editable: false)

        assert_equal @set, EditableLock.locked_record(@resource.resource_fields.build(name: 'phone'))
        assert_equal @set, EditableLock.locked_record(nil, [@field])
        assert_nil EditableLock.locked_record(create_permission_set)
      end

      # "Locked" has one definition, the chain: a view's pf_locked? and a controller's refusal agree.
      test 'locked? walks the chain; flagged? is the record alone' do
        @set.update!(is_editable: false)

        assert EditableLock.locked?(@field)
        assert EditableLock.locked?(@rule)
        assert EditableLock.locked?(@resource.resource_fields.build(name: 'phone'))
        assert_not EditableLock.flagged?(@field)
        assert EditableLock.flagged?(@set)
        assert_not EditableLock.locked?(nil)
        assert_not EditableLock.locked?(create_permission_set)
      end

      # The one table the controllers' refusals and the views' "show or disable" read.
      test 'permits? refuses what changes a locked record, lets a copy, a review and narrowing through' do
        assignment = create_permission_set_user(user: create_user, permission_set: @set)
        assert EditableLock.permits?(@field, :edit)
        @set.update!(is_editable: false)

        %i[edit add toggle sync acknowledge apply_recommendation].each do |action|
          assert_not EditableLock.permits?(@field, action), action
          assert_not EditableLock.permits?(@resource, action), action
        end
        assert_not EditableLock.permits?(@rule, :delete)
        assert EditableLock.permits?(@set, :duplicate)
        assert EditableLock.permits?(assignment, :review)
        assert EditableLock.permits?(assignment, :revoke), 'removing a holder of a granting set narrows'
        assert_not EditableLock.permits?(assignment, :grant)
        assert_not EditableLock.permits?(@set, :grant)
        assert EditableLock.permits?(assignment, :change_expiry, from: nil, to: 1.day.from_now), 'setting an end date narrows'
        assert_not EditableLock.permits?(assignment, :change_expiry, from: 1.day.from_now, to: nil)
      end

      test 'permits? flips the holder direction for a Muting Permission Set and asks the container for :delete' do
        muting = create_permission_set(name: 'No exports', is_muting: true, is_editable: false)
        held = create_permission_set_user(user: create_user, permission_set: muting)

        assert EditableLock.permits?(muting, :grant)
        assert_not EditableLock.permits?(held, :revoke)
        assert EditableLock.permits?(held, :change_expiry, from: 1.day.from_now, to: nil), 'keeping a holder longer narrows'

        @set.update!(permission_set_group: @group)
        assert EditableLock.permits?(@set, :delete)
        @group.update!(is_editable: false)

        assert_not EditableLock.permits?(@set, :delete), 'deleting changes the locked group\'s list of sets'
        assert EditableLock.permits?(@set, :edit), 'the set itself is editable'
      end

      test 'a group move is locked when either group is' do
        other = create_permission_set_group(name: 'Other')
        @group.update!(is_editable: false)

        assert_equal @group, EditableLock.locked_group_for_move(from: nil, to: @group.id.to_s)
        assert_equal @group, EditableLock.locked_group_for_move(from: @group.id, to: '')
        assert_equal @group, EditableLock.locked_group_for_move(from: @group.id, to: { 'x' => 1 })
        assert_nil EditableLock.locked_group_for_move(from: @group.id, to: @group.id.to_s)
        assert_nil EditableLock.locked_group_for_move(from: nil, to: other.id)
      end

      test 'expiry_direction compares at the column precision (microseconds)' do
        day = Time.zone.parse('2026-10-20').end_of_day # nanoseconds: .999999999
        stored = day.floor(6) # what the column keeps: .999999

        assert_equal 0, EditableLock.expiry_direction(from: stored, to: day)
        assert_equal 1, EditableLock.expiry_direction(from: stored, to: day + 1.second)
        assert_equal 1, EditableLock.expiry_direction(from: stored, to: nil)
        assert_equal(-1, EditableLock.expiry_direction(from: nil, to: day))
        assert_equal(-1, EditableLock.expiry_direction(from: stored, to: day - 1.day))
        assert_equal 0, EditableLock.expiry_direction(from: nil, to: nil)
      end

      # WEB-N1: a granting set gives its holders access, a muting set takes
      # it away — the same change to the holders goes the other way.
      test 'widens_access? depends on whether the set mutes' do
        muting = create_permission_set(name: 'Mute', is_muting: true)
        later = { from: 1.day.from_now, to: 30.days.from_now }
        earlier = { from: 30.days.from_now, to: 1.day.from_now }

        assert EditableLock.widens_access?(@set, :grant)
        assert_not EditableLock.widens_access?(@set, :revoke)
        assert EditableLock.widens_access?(@set, :change_expiry, **later)
        assert_not EditableLock.widens_access?(@set, :change_expiry, **earlier)

        assert_not EditableLock.widens_access?(muting, :grant)
        assert EditableLock.widens_access?(muting, :revoke)
        assert_not EditableLock.widens_access?(muting, :change_expiry, **later)
        assert EditableLock.widens_access?(muting, :change_expiry, **earlier)
        assert_not EditableLock.widens_access?(muting, :change_expiry, from: 1.day.from_now, to: nil) # cleared: narrows
        assert_not EditableLock.widens_access?(muting, :change_expiry, from: nil, to: nil)
        assert_raises(KeyError) { EditableLock.widens_access?(@set, :unknown) }
      end

      test 'widening_lock names the locked set only for a widening change' do
        muting = create_permission_set(name: 'Mute', is_muting: true, is_editable: false)
        @set.update!(is_editable: false)

        assert_equal @set, EditableLock.widening_lock(@set, :grant)
        assert_nil EditableLock.widening_lock(@set, :revoke)
        assert_equal muting, EditableLock.widening_lock(muting, :revoke)
        assert_nil EditableLock.widening_lock(muting, :grant)
        assert_nil EditableLock.widening_lock(create_permission_set(name: 'Open', is_muting: true), :revoke)
      end

      # b-admin-ui #118: the menu offered end dates the lock then refused.
      test 'expiry_choices offers only what the lock lets through, in the set\'s direction' do
        today = Date.new(2026, 10, 15)
        user = create_user
        granting = create_permission_set_user(user: user, permission_set: @set,
                                              expires_at: (today + 14).in_time_zone.end_of_day)
        all = ExpiryPresets::CHANGE_KEYS

        assert_equal all, EditableLock.expiry_choices(granting, today: today)

        @set.update!(is_editable: false)
        assert_equal %w[1w], EditableLock.expiry_choices(granting.reload, today: today) # eom: 31 Oct, later

        muting_set = create_permission_set(name: 'Mute', is_muting: true)
        muting = create_permission_set_user(user: user, permission_set: muting_set,
                                            expires_at: (today + 14).in_time_zone.end_of_day)
        muting_set.update!(is_editable: false)
        assert_equal %w[30d eom never], EditableLock.expiry_choices(muting.reload, today: today)

        @rule.update!(is_active: true)
        assert_empty EditableLock.expiry_choices(granting.reload, today: today), 'a locked rule set offers nothing'
        open_ended = create_permission_set_user(user: create_user, permission_set: @set)
        assert_empty EditableLock.expiry_choices(open_ended, today: today), 'not even "never" to a holder with no end date'
        assert_equal %w[30d eom never], EditableLock.expiry_choices(muting.reload, today: today)
      end

      RULE_STATES = %i[no_rule active inactive_rule inactive_resource view_all].freeze

      # A set (granting or muting) with a Customer Resource and a rule in one
      # of RULE_STATES; :active and :view_all (a View All row: a Muting set
      # can take the bypass away) restrict a granting set's holders.
      def set_in(state, muting:, locked:)
        set = create_permission_set(name: "#{state} #{muting} #{locked} #{SecureRandom.hex(2)}", is_muting: muting)
        resource = create_resource(permission_set: set, read_access: !muting, view_all: state == :view_all && !muting)
        create_permission_set_rule(permission_set: set, resource: resource, is_active: state != :inactive_rule) unless state == :no_rule
        resource.update!(is_active: false) if state == :inactive_resource
        set.update!(is_editable: false) if locked
        PermissionForge::PermissionSet.find(set.id)
      end

      # The changes to who holds a set, with their direction (+1 more, -1 less, 0 none).
      def holder_changes
        soon = 3.days.from_now.end_of_day
        later = 30.days.from_now.end_of_day
        { grant: [[:grant, {}], 1], revoke: [[:revoke, {}], -1],
          later: [[:change_expiry, { from: soon, to: later }], 1], cleared: [[:change_expiry, { from: soon, to: nil }], 1],
          sooner: [[:change_expiry, { from: later, to: soon }], -1], set: [[:change_expiry, { from: nil, to: soon }], -1],
          same: [[:change_expiry, { from: soon, to: soon }], 0] }
      end

      test 'widens_access? counts holding a granting set less as widening only when the set restricts its holders' do
        [false, true].each do |locked|
          [false, true].each do |muting|
            RULE_STATES.each do |state|
              set = set_in(state, muting: muting, locked: locked)
              holder_changes.each do |name, ((change, expiry), direction)|
                label = "locked=#{locked} muting=#{muting} #{state} #{name}"
                widens = if muting then direction.negative?
                         else direction.positive? || (direction.negative? && %i[active view_all].include?(state))
                         end

                assert_equal widens, EditableLock.widens_access?(set, change, **expiry), label
                lock = EditableLock.widening_lock(set, change, **expiry)
                locked && widens ? assert_equal(set, lock, label) : assert_nil(lock, label)
                assert_equal !(locked && widens), EditableLock.permits?(set, change, **expiry), label
              end
            end
          end
        end
      end

      test 'widening_lock asks about rules only for a locked granting set held less' do
        queries = lambda do |set, change, **expiry|
          count = 0
          counter = ->(*, payload) { count += 1 unless payload[:name] == 'SCHEMA' || payload[:cached] }
          ActiveSupport::Notifications.subscribed(counter, 'sql.active_record') { EditableLock.widening_lock(set, change, **expiry) }
          count
        end
        soon = 3.days.from_now.end_of_day

        assert_equal 0, queries.call(set_in(:active, muting: false, locked: false), :revoke), 'an unlocked set'
        assert_equal 0, queries.call(set_in(:active, muting: false, locked: true), :grant), ':grant on a locked set'
        assert_equal 0, queries.call(set_in(:active, muting: true, locked: true), :revoke), 'a locked Muting Permission Set'
        assert_equal 0, queries.call(set_in(:active, muting: false, locked: true), :change_expiry, from: soon, to: soon), 'no change'
        locked = set_in(:active, muting: false, locked: true)
        assert_equal 1, queries.call(locked, :revoke), 'a locked granting set held less: one query'
        assert_equal 0, queries.call(locked, :change_expiry, from: nil, to: soon), 'asked once per set instance'
        PermissionForge::PermissionSetRule.where(permission_set_id: locked.id).find_each { |rule| rule.update!(is_active: false) }
        assert_equal locked, EditableLock.widening_lock(locked, :revoke), 'the answer is kept for the instance'
        assert_nil EditableLock.widening_lock(locked.reload, :revoke), 'reload forgets it'
      end

      # A locked granting set with no rule and one field row on its Customer Resource.
      # `written:` is stored past the validations (as by another application).
      def set_with_field(resource_active: true, written: {}, **row)
        set = create_permission_set(name: "Field #{SecureRandom.hex(3)}")
        resource = create_resource(permission_set: set, read_access: true, edit_access: true)
        field = create_resource_field(resource: resource, name: 'email', label: 'Email', **row)
        field.update_columns(written) if written.any?
        resource.update!(is_active: false) unless resource_active
        set.update!(is_editable: false)
        PermissionForge::PermissionSet.find(set.id)
      end

      test 'restricts_holders? counts a field row less than a plain full grant, in the same one query' do
        restricting = {
          'Hidden' => { read_access: false, edit_access: false },
          'Hidden, with Edit written past the validations' => { read_access: false, written: { edit_access: true } },
          'read-only' => { read_access: true, edit_access: false },
          'masked' => { read_access: true, edit_access: true, mask_access: true },
          'masked, any strategy' => { read_access: true, edit_access: true, mask_access: true, mask_strategy: 'email' }
        }
        granting = {
          'Edit, unmasked' => { read_access: true, edit_access: true, mask_access: false },
          'Edit, another strategy unused' => { read_access: true, edit_access: true, mask_access: false, mask_strategy: 'email' },
          'an inactive Hidden row' => { read_access: false, is_active: false },
          'a Hidden row on an inactive Resource' => { read_access: false, resource_active: false }
        }
        { true => restricting, false => granting }.each do |restricts, rows|
          rows.each do |name, row|
            set = set_with_field(**row)
            count = 0
            counter = ->(*, payload) { count += 1 unless payload[:name] == 'SCHEMA' || payload[:cached] }
            ActiveSupport::Notifications.subscribed(counter, 'sql.active_record') do
              assert_equal restricts, EditableLock.restricts_holders?(set), name
            end
            assert_equal 1, count, "#{name}: one query"
            lock = EditableLock.widening_lock(set, :revoke)
            restricts ? assert_equal(set, lock, name) : assert_nil(lock, name)
          end
        end
      end

      test 'the kept answer: a copy forgets it, and a Muting Permission Set asked directly restricts nothing' do
        set = set_in(:active, muting: false, locked: true)
        assert EditableLock.restricts_holders?(set)
        PermissionForge::PermissionSetRule.where(permission_set_id: set.id).find_each { |rule| rule.update!(is_active: false) }

        assert EditableLock.restricts_holders?(set), 'kept for the instance'
        assert_not EditableLock.restricts_holders?(set.dup), 'a copy asks again'

        muting = set_in(:active, muting: true, locked: true)
        count = 0
        counter = ->(*, payload) { count += 1 unless payload[:name] == 'SCHEMA' || payload[:cached] }
        ActiveSupport::Notifications.subscribed(counter, 'sql.active_record') { assert_not EditableLock.restricts_holders?(muting) }
        assert_equal 0, count, 'its rules are never read'
      end

      test 'widening_lock raises for a :change_expiry without from: and to:, locked or not' do
        [false, true].each do |locked|
          set = set_in(:no_rule, muting: false, locked: locked)

          assert_raises(ArgumentError, "locked=#{locked}") { EditableLock.widening_lock(set, :change_expiry) }
          assert_raises(KeyError, "locked=#{locked}") { EditableLock.widening_lock(set, :unknown) }
        end
      end

      # A locked Permission Set Group freezes its members both ways: a
      # holder change on a membership raised NoMethodError (no is_muting).
      test 'permits? answers for a group membership: refused both ways while the group is locked' do
        member = PermissionForge::PermissionSetGroupUser.create!(uuid: SecureRandom.uuid, user: create_user, permission_set_group: @group)

        %i[grant revoke change_expiry].each do |change|
          expiry = change == :change_expiry ? { from: nil, to: 1.day.from_now } : {}

          assert EditableLock.permits?(member, change, **expiry), change
          assert EditableLock.permits?(@group, change, **expiry), change
        end
        @group.update!(is_editable: false)

        %i[grant revoke].each do |change|
          assert_not EditableLock.permits?(member.reload, change), change
          assert_not EditableLock.permits?(@group, change), change
        end
      end

      test 'ChangeSet skips a move into a locked group' do
        @group.update!(is_editable: false)

        changes = ChangeSet.new(permission_set: @set, params: { set: { permission_set_group_id: @group.id.to_s, name: 'Renamed' } }).apply!

        assert_equal %w[name], changes.map(&:attribute)
        assert_nil @set.reload.permission_set_group_id
      end
    end
  end
end
