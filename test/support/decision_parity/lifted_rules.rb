# frozen_string_literal: true

# The record rules a removal lifts (the Remove confirmation, the bulk revoke
# confirmation: Admin::LiftedRules) and the editable lock's reading of a set
# that restricts its holders (Admin::HolderRestriction, EditableLock) are
# one reading. Reopens PermissionForge::ReleaseReadiness::DecisionParityTest
# (which loads this file); see it for the convention.
module PermissionForge
  module ReleaseReadiness
    class DecisionParityTest
      LIFTED_RULE_ACTIONS = { read_access: true, create_access: true, edit_access: true, delete_access: true }.freeze

      # Every combination of the states the lock reads for a rule: the rule's
      # and its Resource's active flags, the Resource's View All (not read:
      # a Muting Permission Set can take it away). Expected written out here,
      # not read from the code, so a second reading turns this red.
      def lifted_rule_states
        [true, false].product([true, false], [true, false]).map do |rule_active, resource_active, view_all|
          { rule_active: rule_active, resource_active: resource_active, view_all: view_all,
            expected: rule_active && resource_active }
        end
      end

      def lifted_rule_set(state)
        set = parity_set('Lifted')
        resource = create_resource(permission_set: set, is_active: state[:resource_active], view_all: state[:view_all], **LIFTED_RULE_ACTIONS)
        rule = create_permission_set_rule(permission_set: set, resource: resource, is_active: state[:rule_active])
        [PermissionForge::PermissionSet.find(set.id), rule]
      end

      test 'the confirmation lists a rule exactly when the lock reads the set as restricting its holders' do
        lifted_rule_states.each do |state|
          set, rule = lifted_rule_set(state)
          listed = Admin::LiftedRules.for(set)
          label = state.except(:expected).inspect

          assert_equal(state[:expected] ? [rule.id] : [], listed.map(&:id), label)
          assert_equal Admin::HolderRestriction.restricting_rules(set).ids, listed.map(&:id), "#{label}: the lock's rules"
          # A plain model, every action, no field row: the rule is the only thing the lock could read.
          assert_equal listed.any?, Admin::EditableLock.restricts_holders?(set), "#{label}: the lock agrees"
        end
      end

      test 'a set the lock reads as restricting for another reason lists no rule, and a listed rule always restricts' do
        hidden = parity_set('Hidden field')
        resource = create_resource(permission_set: hidden, **LIFTED_RULE_ACTIONS)
        create_resource_field(resource: resource, name: 'email', read_access: false, edit_access: false, mask_access: false)
        hidden = PermissionForge::PermissionSet.find(hidden.id)

        assert Admin::EditableLock.restricts_holders?(hidden), 'a hiding field row restricts its holders'
        assert_empty Admin::LiftedRules.for(hidden), 'but no rule is lifted'

        set, = lifted_rule_set(rule_active: true, resource_active: true, view_all: false)
        create_resource_field(resource: set.resources.first, name: 'email', read_access: false, edit_access: false, mask_access: false)
        assert_not_empty Admin::LiftedRules.for(set)
        assert Admin::EditableLock.restricts_holders?(PermissionForge::PermissionSet.find(set.id))
      end

      test 'a Muting Permission Set and a set that is not active list no rule' do
        muting = parity_set('Muting', muting: true)
        stored = create_permission_set_rule(permission_set: muting, resource: create_resource(permission_set: muting, delete_access: true))
        assert stored.is_active, 'a Muting set can store an active rule on an active Resource'
        assert_empty Admin::LiftedRules.for(muting)

        set, = lifted_rule_set(rule_active: true, resource_active: true, view_all: false)
        set.update!(is_active: false)
        assert_not_empty Admin::HolderRestriction.restricting_rules(set), 'the lock still reads the rule (it ignores the active flag)'
        assert_empty Admin::LiftedRules.for(set), 'removing a set that is not active lifts nothing now'
      end
    end
  end
end
