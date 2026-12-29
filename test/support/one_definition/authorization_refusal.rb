# frozen_string_literal: true

# A refusal from an authorization hook (PermissionForge.refusal) is told from
# a yes in one place, PermissionForge::HookAnswer (G4 needle): every option
# that answers yes or no reads its hook's answer there, so no option tests a
# refusal object's truthiness on its own and reads it as yes.
module OneDefinition
  AUTHORIZATION_REFUSAL = [
    { name: 'a refusal is told from a yes in one place (HookAnswer)',
      needle: /\bAuthorizationRefusal\b/,
      canonical: %w[lib/permission_forge/hook_answer.rb lib/permission_forge/authorization_refusal.rb lib/permission_forge.rb],
      allowlist: [],
      fixture: 'return false if answer.is_a?(PermissionForge::AuthorizationRefusal)' }
  ].freeze
end
