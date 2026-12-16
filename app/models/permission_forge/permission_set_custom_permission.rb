module PermissionForge
  # One custom permission (PermissionForge.custom_permissions) held by one
  # Permission Set: a row in a granting set grants the key, a row in a
  # Muting Permission Set mutes it. There is no is_permitted flag: the row
  # is the grant (or the mute), `is_active` switches it off.
  #
  # A user's permission hash carries what the rows of their sets add up to
  # (Services::PermissionHashBuilder), which `user.custom_permission?`
  # checks (docs/custom-permissions.md).
  #
  # The key must be well-formed and declared when the row is created. A
  # stored row whose key is no longer declared (an orphan: the declaration
  # was removed) stays loadable, can be switched off and destroyed; the
  # security audit lists it (`undeclared_custom_permissions`). The key, the
  # Permission Set and the tenant are fixed once the row exists: a different
  # permission is another row.
  #
  # Before the migration that creates the table has run, the gem's own
  # paths skip these rows (destroying or copying a set, erasing a person,
  # the security audit, the permission hash, the admin), each asking
  # .table? first. `PermissionSet#custom_permissions` itself does not: read
  # (or, with a tenant current, even built) on a missing table it raises,
  # so code of your own asks .table? before it.
  #
  # @api public
  class PermissionSetCustomPermission < ActiveRecord::Base
    # The table name, with the configured prefix (read on every call, so a prefix set at runtime applies).
    def self.table_name = "#{PermissionForge.table_name_prefix}permission_set_custom_permissions"

    include PermissionForge::Concerns::HasActiveScope
    include PermissionForge::Concerns::HasUuid
    include PermissionForge::Concerns::KeepsCopiedValues
    include PermissionForge::Concerns::ValidatesColumnLengths
    include PermissionForge::Concerns::ValidatesRequiredColumns
    include PermissionForge::Concerns::HasAuditTrail
    include PermissionForge::Concerns::HasTenantScoping
    include PermissionForge::Concerns::HasPermissionSetUsers
    include PermissionForge::Concerns::PermissionsRegenerator
    include PermissionForge::Concerns::RecordsAuditEvents

    # The columns a row keeps from its creation, with the attribute an
    # attempt to change one is reported on (see #fixed_attributes_unchanged).
    FIXED_ATTRIBUTES = { 'key' => :key, 'permission_set_id' => :permission_set }.freeze

    permission_set_user_lookup :direct

    # optional: stated, so the host's belongs_to_required_by_default decides
    # nothing here; the column is NOT NULL (ValidatesRequiredColumns) and the
    # foreign key holds.
    belongs_to :permission_set, class_name: 'PermissionForge::PermissionSet', optional: true

    # A key is checked when the row is created only: it cannot change
    # afterwards, and a stored key nobody declares any more (an orphan) must
    # stay editable and removable. A copy of a Permission Set keeps its
    # original's keys (KeepsCopiedValues: only a copy the copy services make
    # of a stored row), an orphan's too: the copy holds what the original
    # holds, and the audit lists both rows.
    keeps_copied :key
    validate :key_well_formed_and_declared, on: :create, unless: -> { copied_unchanged?(:key) }
    validate :permission_set_exists_in_tenant, on: :create
    validate :fixed_attributes_unchanged, on: :update

    # The same checks again where no `validate: false` skips them: a row
    # saved past the validations is still never created with an undeclared
    # key or for another tenant's set.
    before_create :creatable_or_abort

    # Past the validations too, the key and the set never change:
    # `update_attribute`, `update_columns` and an assignment raise
    # (ActiveRecord::ReadonlyAttributeError or ActiveRecordError; with
    # `raise_on_assign_to_attr_readonly` off a save silently leaves them
    # out). The tenant column joins them once tenancy is applied
    # (.apply_tenant_scoping!).
    attr_readonly :key, :permission_set_id

    # One row per (Permission Set, key); the unique index
    # idx_pf_pset_custom_perms_unique backs it (a race is answered as this
    # validation: UniqueConflict). Asked on create only, as nothing it
    # compares can change.
    validates :key, uniqueness: { scope: :permission_set_id,
                                  message: ->(*) { I18n.t('permission_forge.validations.permission_set_custom_permission.taken') } },
                    on: :create, if: -> { key.present? && permission_set_id.present? }

    # HasTenantScoping's, then the tenant column readonly like the key and
    # the set.
    #
    # @api private
    # @return [void]
    def self.apply_tenant_scoping!
      super
      attr_readonly(PermissionForge.configuration.resolved_tenant_column.to_s) if tenant_scoping_applied?
    end

    apply_tenant_scoping! # from the configuration, as the class loads (HasTenantScoping)

    # Whether the table is there. Code deployed before the migration asks
    # first: with a current tenant, even building a relation on the table
    # reads its columns. A "no" is asked again on the next call
    # (DatabaseReach.table_exists?).
    #
    # @return [Boolean]
    def self.table?
      PermissionForge::DatabaseReach.table_exists?(self)
    end

    # The configured tenant column, when tenancy is on and the set table
    # has it; whether this table has it too is the row's question.
    #
    # @api private
    # @return [String, nil]
    def self.tenant_column
      config = PermissionForge.configuration
      return unless config.tenant_enabled?

      column = config.resolved_tenant_column.to_s
      column if PermissionForge::SchemaRead.column?(PermissionForge::PermissionSet, column, ignored: false)
    end

    # The tenant column when tenancy is on and both tables have it: the
    # column that says which tenant a row belongs to. nil while this table
    # is missing. The one answer of the model, the permission hash
    # (Services::CustomPermissionKeys), the security audit and a set's
    # destroy.
    #
    # @api private
    # @return [String, nil]
    def self.shared_tenant_column
      column = tenant_column
      column if column && table? && PermissionForge::SchemaRead.column?(self, column, ignored: false)
    end

    # The rows whose key no `config.custom_permission` declares (orphans),
    # by id: one query, the declared keys excluded (every row when nothing
    # is declared). Chains on a relation (`includes(:permission_set)`).
    #
    # @return [Array<PermissionSetCustomPermission>]
    def self.undeclared_rows
      registry = PermissionForge.custom_permissions
      keys = registry.keys
      # BINARY on MySQL: a case-insensitive collation would take a case
      # variant of a declared key as declared; the runtime matches exactly.
      exact_key = Arel::Nodes::Bin.new(arel_table[:key])
      rows = (keys.empty? ? all : where(exact_key.not_in(keys))).order(:id).to_a
      rows.reject { |row| registry.declared?(row.key) }
    end

    # Whether the key is declared now.
    #
    # @return [Boolean]
    def declared?
      PermissionForge.custom_permissions.declared?(key)
    end

    private

    # before_create: what the create validations check, once more.
    # The set is read as stored, never an association target in memory
    # (whose tenant could have been assigned without a save).
    def creatable_or_abort
      declared = copied_unchanged?(:key) || (PermissionForge::CustomPermissions.key?(key) && declared?)
      set = permission_set_id && stored_parent_set
      throw :abort unless declared && set && same_tenant?(set)
    end

    def key_well_formed_and_declared
      # nil: ValidatesRequiredColumns says can't be blank; longer than the
      # column: ValidatesColumnLengths said so already. One error per key.
      return if key.nil? || errors.include?(:key)

      unless PermissionForge::CustomPermissions.key?(key)
        return errors.add(:key, :invalid, message: ->(*) { I18n.t('permission_forge.validations.permission_set_custom_permission.invalid_key') })
      end
      return if declared?

      errors.add(:key, :undeclared, message: ->(*) { I18n.t('permission_forge.validations.permission_set_custom_permission.undeclared_key') })
    end

    # The set must exist, and with tenancy belong to the row's tenant: a row
    # of one tenant never holds a grant for another tenant's set.
    def permission_set_exists_in_tenant
      return if permission_set_id.nil?

      set = parent_set
      if set.nil?
        errors.add(:permission_set, :missing,
                   message: ->(*) { I18n.t('permission_forge.validations.permission_set_custom_permission.set_missing') })
      elsif !same_tenant?(set)
        errors.add(:permission_set, :tenant,
                   message: ->(*) { I18n.t('permission_forge.validations.permission_set_custom_permission.tenant_mismatch') })
      end
    end

    # The set the id names, whatever tenant is ambient (the comparison
    # decides), past the auto-scoping a host may add.
    def parent_set
      loaded = association(:permission_set)
      return loaded.target if loaded.loaded? && loaded.target&.id == permission_set_id

      stored_parent_set
    end

    # The set the id names as stored, whatever tenant is ambient.
    def stored_parent_set
      PermissionForge::Concerns::AutoPermissionScoping.internally_suspended do
        PermissionForge::PermissionSet.unscoped.find_by(id: permission_set_id)
      end
    end

    def same_tenant?(set)
      column = tenant_column
      column.nil? || self[column] == set[column]
    end

    # The tenant column, when tenancy is on and both tables have it.
    def tenant_column = self.class.shared_tenant_column

    # The key and the set never change, nor the tenant: what a row grants
    # and where is decided when it is created.
    def fixed_attributes_unchanged
      fixed = tenant_column ? FIXED_ATTRIBUTES.merge(tenant_column => tenant_column.to_sym) : FIXED_ATTRIBUTES
      fixed.each do |column, attribute|
        next unless will_save_change_to_attribute?(column)

        errors.add(attribute, :immutable,
                   message: ->(*) { I18n.t('permission_forge.validations.permission_set_custom_permission.immutable') })
      end
    end
  end
end
