# frozen_string_literal: true

# The record rules a granting set applies to its holders have one reading,
# Admin::HolderRestriction (.restricting_rules, and the lock's own EXISTS
# over the same scope): the lock decides with it that a set restricts its
# holders, and the Remove and bulk revoke confirmations list its rules
# (Admin::LiftedRules). Any other file that selects the active rules asks a
# different question, named in the allow-list (G4 needle).
module OneDefinition
  LIFTED_RULES = [
    { name: 'the rules a granting set applies to its holders (Admin::HolderRestriction.restricting_rules)',
      needle: /PermissionSetRule\.active\b/,
      canonical: %w[lib/permission_forge/admin/holder_restriction.rb],
      allowlist: [
        ['lib/permission_forge/admin/attention_items.rb', /PermissionSetRule\.active\.where\(resource_id: enforced\)/,
         'Home: the rules applied right now, View All\'s skipped ones left out, for the rule cards'],
        ['lib/permission_forge/admin/attention_items.rb', /PermissionSetRule\.active\.where\(resource_id: resource_ids\)/,
         'Home: how many rules the app\'s query scoping leaves unenforced, per Resource'],
        ['lib/permission_forge/services/rls_policy_generator.rb', /PermissionSetRule\.active\.where\(resource_id: resources\.select\(:id\)\)/,
         'the database policies compile every rule in effect'],
        ['lib/permission_forge/services/security_audit/rule_check.rb', /PermissionSetRule\.active/,
         'the security audit inspects every stored rule']
      ],
      fixture: 'rules = PermissionForge::PermissionSetRule.active.where(resource_id: set.resources.active.select(:id))' }
  ].freeze
end
