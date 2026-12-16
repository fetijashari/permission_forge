# frozen_string_literal: true

module PermissionForge
  module Services
    # Removes the custom permission rows whose key no `config.custom_permission`
    # declares any more (orphans, PermissionSetCustomPermission.undeclared_rows):
    # rows that grant or take away nothing now, and would come back as they
    # are stored if the key were declared again.
    #
    # @example Dry run (the default: lists, removes nothing; the count is what would go)
    #   OrphanCustomPermissionPurger.call
    #   # => { custom_permissions_removed: 1, custom_permission_keys: ["reports.old.view"],
    #   #      permission_sets: ["Sales rep"], dry_run: true, rows: [{ key:, permission_set:, is_active: }] }
    #
    # @example Remove them
    #   OrphanCustomPermissionPurger.call(dry_run: false, actor: 'ops', reason: 'keys retired')
    #
    # Each row is re-read, locked, when it is removed: a row already gone,
    # or whose key was declared since the run listed it, is left alone, so a
    # declared key is never touched. Rows are destroyed through the model,
    # so each one writes its `permission_set_custom_permission.destroyed`
    # event and invalidates its holders' cached permissions; then ONE
    # `cleanup.orphan_custom_permissions` event names the keys, the sets and
    # the count, only when something was removed. A second run finds
    # nothing: the purge is idempotent. A dry run writes nothing.
    #
    # With nothing declared at all every row is an orphan, which is far more
    # often a boot that did not load the declarations (an initializer that
    # did not run, a console or a task in the wrong environment) than a
    # retirement of every key: a real run then raises ConfigurationError and
    # removes nothing, unless `force: true` says it is meant. A dry run still
    # lists the rows.
    #
    # Tenants: with a tenant ambient, that tenant's rows. With none (the
    # rake task) every tenant's, and the summary is written in each tenant
    # that lost rows plus once without a tenant (Concerns::AcrossTenants).
    #
    # @api public
    class OrphanCustomPermissionPurger
      include Concerns::AuditedOperation
      include Concerns::AcrossTenants

      # The summary event of a run that removed rows.
      EVENT = 'cleanup.orphan_custom_permissions'

      # Lists (dry run) or removes the orphan rows.
      # @return [Hash] see the class examples; `table: false` and nothing
      #   else while the table is missing
      def self.call(...) = new(...).call

      # @param force [Boolean] remove the rows even when nothing is declared
      # @raise [PermissionForge::ConfigurationError] a real run with nothing
      #   declared and no `force`
      def initialize(dry_run: true, actor: nil, reason: nil, force: false)
        @dry_run = dry_run
        @force = force
        @actor = actor
        @reason = reason
      end

      # @return [Hash]
      def call
        return { table: false } unless table.table?

        refuse_with_nothing_declared!
        across_tenants do
          orphans = table.includes(:permission_set).undeclared_rows
          next result(orphans, removed: orphans.size) if @dry_run

          audited(actor: @actor, reason: @reason) { purge(orphans) }
        end
      end

      private

      def table = PermissionForge::PermissionSetCustomPermission

      def refuse_with_nothing_declared!
        return if @dry_run || @force || !PermissionForge.custom_permissions.empty?

        raise PermissionForge::ConfigurationError,
              'no custom permission is declared, so every row would be removed: declare the keys first ' \
              '(or force the removal if every key was retired)'
      end

      def purge(orphans)
        removed = orphans.filter_map { |row| destroy_if_still_orphan(row.id) }
        record_per_tenant(EVENT, removed) { |rows| Rows.new(rows).event_data } if removed.any?
        result(removed, removed: removed.size)
      end

      # The row as it is now, locked until it is gone; nil when it is gone
      # or its key is declared again.
      def destroy_if_still_orphan(id)
        table.transaction do
          row = table.lock.find_by(id: id)
          row.destroy! if row && !row.declared?
        end
      end

      def result(rows, removed:)
        Rows.new(rows).result(removed: removed, dry_run: @dry_run)
      end

      # What a run says about the rows it listed or removed.
      #
      # @api private
      Rows = Struct.new(:rows) do
        def keys = rows.map(&:key).uniq.sort

        def sets = rows.filter_map(&:permission_set).uniq.sort_by(&:id)

        # The summary event's data for these rows.
        def event_data
          { 'operation' => 'cleanup_orphan_custom_permissions', 'custom_permissions_removed' => rows.size,
            'custom_permission_keys' => keys, 'set_uuids' => sets.map(&:uuid), 'set_names' => sets.map(&:name),
            'dry_run' => false }
        end

        # The service's answer: the counts, then one entry per row for the
        # task to print.
        def result(removed:, dry_run:)
          { custom_permissions_removed: removed, custom_permission_keys: keys, permission_sets: sets.map(&:name),
            dry_run: dry_run, rows: rows.map { |row| row.slice(:key, :is_active).symbolize_keys.merge(permission_set: row.permission_set&.name) } }
        end
      end
      private_constant :Rows
    end
  end
end
