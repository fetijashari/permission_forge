# frozen_string_literal: true

# Custom permissions (declaration) — the declared custom permissions are read
# in one place, PermissionForge.custom_permissions (G4 needle): every other
# path asks it, never the configuration's registry directly, so the later
# grant, check and admin code all see the same frozen registry.
module OneDefinition
  CUSTOM_PERMISSIONS = [
    { name: 'the declared custom permissions (PermissionForge.custom_permissions)',
      needle: /\bcustom_permission_registry\b/,
      canonical: %w[lib/permission_forge.rb lib/permission_forge/configuration/custom_permission_settings.rb],
      allowlist: [],
      fixture: 'PermissionForge.configuration.custom_permission_registry.declared?(key)' }
  ].freeze
end
