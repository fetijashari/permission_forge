# frozen_string_literal: true

require 'digest'

module PermissionForge
  module Definitions
    # The lock an import takes first, inside its transaction, so a second
    # import into the same tenant waits until the first has ended: also in
    # a tenant with no group or set yet, where the row locks of
    # StoredRows#lock_parents! find no row to lock.
    #
    # - PostgreSQL: a transaction-level advisory lock
    #   (pg_advisory_xact_lock), released when the transaction ends.
    # - MySQL: a named lock (GET_LOCK), waited for as long as a row lock is
    #   (innodb_lock_wait_timeout), released once the outermost transaction
    #   has ended, committed or rolled back. A lock not free in time refuses
    #   the import (`:concurrent`).
    # - Any other database takes none: SQLite runs one write transaction at
    #   a time.
    #
    # The lock is named by the tenant read when the import began and by the
    # sets' table (an install with a table prefix has its own).
    #
    # @api private
    module ImportLock
      # The adapters of each way.
      ADVISORY = %w[PostgreSQL PostGIS].freeze
      NAMED = %w[Mysql2 Trilogy].freeze

      module_function

      # @param tenant_id [Object, nil] the tenant the import writes (nil without tenancy)
      # @return [void]
      # @raise [ImportRefused] (MySQL) the lock was not free in time
      def take(tenant_id)
        PermissionSet.connection_pool.with_connection do |connection|
          adapter = connection.adapter_name
          name = name_for(tenant_id)
          if ADVISORY.include?(adapter)
            connection.select_value("SELECT 1 FROM pg_advisory_xact_lock(#{key_of(name)})")
          elsif NAMED.include?(adapter)
            take_named(connection, name)
          end
        end
      end

      # @return [String] at most 64 characters (MySQL's limit for a lock name)
      def name_for(tenant_id)
        "pf_definitions_import_#{Digest::SHA256.hexdigest("#{PermissionSet.table_name}/#{tenant_id}")[0, 40]}"
      end

      # @return [Integer] a signed 64-bit key for pg_advisory_xact_lock
      def key_of(name)
        Digest::SHA256.digest(name).unpack1('q>')
      end

      def take_named(connection, name)
        quoted = connection.quote(name)
        taken = connection.select_value("SELECT GET_LOCK(#{quoted}, @@innodb_lock_wait_timeout)")
        raise ImportRefused.concurrent unless taken.to_i == 1

        # Released when the outermost transaction ends, maybe outside the
        # import's uncached block: a release answered from the query cache
        # would leave the session holding the lock.
        OpenTransaction.current&.after_end { PermissionSet.uncached { connection.select_value("SELECT RELEASE_LOCK(#{quoted})") } }
      end
    end
  end
end
