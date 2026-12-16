# frozen_string_literal: true

# Custom permissions (declaration) — the declared custom permissions are read
# in one place, PermissionForge.custom_permissions (G4 needle): every other
# path asks it, never CustomPermissions.registry directly, so the later
# grant, check and admin code all see the same frozen registry.
module OneDefinition
  CUSTOM_PERMISSIONS = [
    { name: 'the declared custom permissions (PermissionForge.custom_permissions)',
      needle: /\bCustomPermissions\.registry\b/,
      canonical: %w[lib/permission_forge.rb],
      allowlist: [],
      fixture: 'PermissionForge::CustomPermissions.registry.declared?(key)' }
  ].freeze
end
