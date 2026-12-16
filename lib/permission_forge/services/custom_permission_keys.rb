# frozen_string_literal: true

module PermissionForge
  module Services
    # The custom permissions some Permission Sets hold (Holdings): each
    # set's declared keys of its active rows, in row order. The one reader
    # of the rows for the permission hash (PermissionHashBuilder) and the
    # admin's effective access, so both see the same keys.
    #
    # - Nothing declared: {} without a query (an install that does not use
    #   custom permissions reads nothing more).
    # - Otherwise one query for every set: the active rows of the sets,
    #   plucked (set id, key, id), not through `PermissionSet#custom_permissions`
    #   (no records built; and a host's read of the association is not the
    #   runtime's). On PostgreSQL inside a transaction it runs in a
    #   savepoint, as a failed statement would abort the caller's
    #   transaction.
    # - A row whose key nobody declares (an orphan) is left out, and so is
    #   a grant whose tenant is not its set's (written past the model: it
    #   never grants another tenant's holders anything); such a mute still
    #   mutes (a mute only takes away).
    # - The rows cannot be read (their table is missing, the query raises):
    #   Holdings#unread?, and a warning in the log. The caller denies every
    #   custom permission; nothing raises.
    #
    # @api private
    class CustomPermissionKeys
      # What the sets hold: `keys_by_set` (set id => keys), nil when the
      # rows could not be read.
      Holdings = Data.define(:keys_by_set) do
        # Whether the rows could not be read: every custom permission is denied.
        def unread? = keys_by_set.nil?

        # @return [Array<String>] the declared keys of the set's active rows
        def keys_of(permission_set) = keys_by_set&.fetch(permission_set.id, nil) || []

        # The section of the permission hash: each key a granting set holds
        # `true`, each key a muting set holds `false` (the mute last); {}
        # when the rows could not be read.
        #
        # @return [Hash{String => Boolean}]
        def merge(granting_sets, muting_sets)
          merged = {}
          granting_sets.each { |ps| keys_of(ps).each { |key| merged[key] ||= true } }
          muting_sets.each { |ps| keys_of(ps).each { |key| merged[key] = false } }
          merged
        end

        # What #merge decides, with the sets behind it (the admin's
        # effective access): [key, the granting sets holding it, the muting
        # sets holding it as set => key (also when no set grants it: they
        # would take it away)], for each declared key some set holds, in
        # declaration order.
        #
        # @return [Array<Array(String, Array<PermissionSet>, Hash)>]
        def sources(granting_sets, muting_sets)
          PermissionForge.custom_permissions.keys.filter_map do |key|
            granted_by = granting_sets.select { |ps| keys_of(ps).include?(key) }
            muted = muting_sets.select { |ps| keys_of(ps).include?(key) }
            [key, granted_by, muted.to_h { |ps| [ps, key] }] if (granted_by + muted).any?
          end
        end
      end

      # @param permission_sets [Array<PermissionSet>] loaded sets
      # @return [Holdings]
      def self.call(permission_sets) = Holdings.new(keys_by_set: new(permission_sets).call)

      def initialize(permission_sets)
        @permission_sets = permission_sets
        @registry = PermissionForge.custom_permissions
      end

      # @return [Hash{Integer => Array<String>}, nil]
      # @api private
      def call
        return {} if @registry.empty? || @permission_sets.empty?
        return unread('their table is missing (run the migration)') unless PermissionForge::PermissionSetCustomPermission.table?

        rows = read
        @permission_sets.to_h { |permission_set| [permission_set.id, self.class.declared_keys(rows[permission_set.id], @registry)] }
      rescue StandardError => e
        unread("#{e.class}: #{e.message}")
      end

      # The declared keys of one set's active rows ([key, id] pairs), in
      # row order.
      #
      # @return [Array<String>]
      def self.declared_keys(rows, registry)
        Array(rows).select { |key, _id| registry.declared?(key) }.sort_by { |_key, id| id.to_i }.map(&:first)
      end

      # (@api private) A PostgreSQL connection inside a transaction: a failed statement
      # there aborts the transaction unless it ran in a savepoint.
      def self.savepoint?(connection)
        connection.transaction_open? && connection.adapter_name.match?(/postg/i)
      end

      private

      # @return [Hash{Object => Array<Array(String, Object)>}] set id => [key, id] of its active rows
      #
      # The connection is taken for this read only (`with_connection`), never
      # leased with `model.connection`, which raises under
      # ActiveRecord.permanent_connection_checkout = :disallowed.
      def read
        model = PermissionForge::PermissionSetCustomPermission
        model.connection_pool.with_connection do |connection|
          next pluck(model) unless self.class.savepoint?(connection)

          model.transaction(requires_new: true) { pluck(model) }
        end
      end

      # The rows of the sets by set id, past the ambient tenant's default
      # scope (the sets were chosen already; the tenant check is #own_tenant's).
      def pluck(model)
        column = tenant_column(model)
        relation = model.unscoped.where(permission_set_id: @permission_sets.map(&:id), is_active: true)
        rows = column ? own_tenant(relation.pluck(:permission_set_id, :key, :id, column), column) : relation.pluck(:permission_set_id, :key, :id)
        rows.group_by(&:first).transform_values { |set_rows| set_rows.map { |_set_id, key, id| [key, id] } }
      end

      # The tenant column when tenancy is on and both tables have it.
      def tenant_column(model)
        column = model.tenant_column
        column if column && PermissionForge::SchemaRead.column?(model, column, ignored: false)
      end

      # The rows to take, without the tenant: a row whose tenant is its
      # set's, and a mute whatever its tenant (a mute only takes away, so a
      # row written past the model must never let a grant survive it). A
      # grant of another tenant than its set's is dropped.
      def own_tenant(rows, column)
        @set_tenants = @permission_sets.to_h { |set| [set.id, set[column]] }
        @muting_set_ids = @permission_sets.select(&:is_muting).to_set(&:id)
        rows.filter_map { |set_id, key, id, tenant| [set_id, key, id] if taken?(set_id, tenant) }
      end

      # Whether a row of the set `set_id` (one of the sets read) with
      # `tenant` counts.
      def taken?(set_id, tenant)
        return false unless @set_tenants.key?(set_id)

        @muting_set_ids.include?(set_id) || @set_tenants[set_id] == tenant
      end

      def unread(cause)
        PermissionForge::Warnings.emit(:custom_permissions_unreadable,
                                       "custom permissions could not be read (#{cause}): every custom permission is " \
                                       'denied until a rebuild reads them.')
        nil
      end
    end
  end
end
