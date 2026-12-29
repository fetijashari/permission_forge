# frozen_string_literal: true

module PermissionForge
  module Definitions
    # Writes a Document (`Definitions.import`): the plan of the document,
    # read in one transaction under a lock on the tenant (ImportLock) and on
    # every group and set of the tenant, then written through the models
    # (ImportWriter). Every read, the lock walk's included, and the summary
    # event name the tenant read when the call began (StoredRows).
    #
    # - A conflict (a uuid stored under another parent) refuses the import.
    # - A change to, under, or removing a record the is_editable lock
    #   refuses (Admin::EditableLock, judged on the stored records before
    #   anything is written) refuses the import; so does a set moved into or
    #   out of a locked group.
    # - Then ImportWriter writes the plan: every save and destroy runs the
    #   models' validations and callbacks, so each writes its own audit event
    #   and invalidates its holders after the commit; an unchanged row is not
    #   saved.
    # - Last, one summary event (EVENT): the counts and the checksum, no
    #   value of the file.
    #
    # Everything shares one correlation id, with the actor and the reason
    # (Services::Concerns::AuditedOperation). The first refusal raises
    # ImportRefused and rolls everything back; so does a row removed by
    # another write after the plan read it, a deadlock or a lock wait that
    # ran out (`:concurrent`).
    #
    # @api private
    class Importer
      include Services::Concerns::AuditedOperation

      # The summary event of an import that wrote something.
      EVENT = 'definitions.imported'
      # The statuses an import writes.
      WRITES = %i[added changed removed].freeze
      # What a refused change would have done to the record.
      LOCK_VERBS = { edit: 'changed', delete: 'removed', add: 'added' }.freeze
      # The database errors of a write that ran at the same time.
      CONCURRENT = [ActiveRecord::TransactionRollbackError, ActiveRecord::LockWaitTimeout].freeze
      # What each kind's lock walk reads (Admin::EditableLock::PARENTS),
      # loaded with the records.
      CHAINS = {
        group: [], set: [:permission_set_group], resource: [:permission_set],
        field: [{ resource: :permission_set }], action: [{ resource: :permission_set }],
        rule: [{ resource: :permission_set }, :permission_set], custom_permission: [:permission_set]
      }.freeze

      # @param document [Document]
      # @param actor [Object, nil] see Services::Concerns::AuditedOperation
      # @param reason [String, nil]
      def initialize(document, actor:, reason:)
        @document = document
        @actor = actor
        @reason = reason
        @stored = StoredRows.new(sets: :all)
      end

      # @return [ImportResult]
      # @raise [ImportRefused]
      def call
        @applied = false
        report = Cache::Report.measure do
          audited(actor: @actor, reason: @reason) { PermissionSet.uncached { in_transaction(@stored.parent_ids) } }
        end
        ImportResult.new(plan: @plan, applied: @applied, cache: @applied ? report.outcome : report.none)
      end

      private

      # Uncached (#call): with the query cache on (a request, a job) a cached
      # SELECT would feed the plan rows read before the locks, or answer the
      # tenant lock without taking it. A database error inside the block is
      # :concurrent; one raised after the commit (a host's after_commit
      # callback) is raised as it is: the import was written. `parents`
      # (StoredRows#parent_ids) is read before the transaction opens: on
      # MySQL a plain read inside it would fix its snapshot before the
      # row locks.
      def in_transaction(parents)
        PermissionSet.transaction(requires_new: true) do
          apply(parents)
        rescue *CONCURRENT
          @applied = false
          raise ImportRefused.concurrent
        end
      end

      # Plans under the locks, refuses or writes; @applied says whether
      # anything was written.
      def apply(parents)
        @stored.lock_parents!(parents)
        planner = Planner.new(@document, stored: @stored)
        @plan = planner.call
        refuse_conflicts!
        return unless @plan.entries.any? { |entry| WRITES.include?(entry.status) }

        load_records
        refuse_locked!(planner.records)
        ImportWriter.new(plan: @plan, records: @records, in_file: planner.records, stored: @stored).call
        record_summary
        @applied = true
      end

      def refuse_conflicts!
        entry = @plan.conflicts.first
        raise ImportRefused.about(entry, :conflict, 'is stored under another parent: a record never moves to another set or Resource') if entry
      end

      # --- the lock ---------------------------------------------------------------

      def refuse_locked!(in_file)
        @plan.entries.each do |entry|
          case entry.status
          when :changed then refuse_if_locked(entry, record_of(entry), :edit)
          when :removed then refuse_if_locked(entry, record_of(entry), :delete)
          when :added then refuse_if_locked(entry, stored_parent(entry), :add)
          end
          refuse_locked_group(entry, in_file[:set][entry.uuid]) if entry.kind == :set
        end
      end

      def refuse_if_locked(entry, record, action)
        return if record.nil? || Admin::EditableLock.permits?(record, action)

        locked = Admin::EditableLock.locked_record(record) || Admin::EditableLock.container_of(record)
        raise ImportRefused.about(entry, :locked, "cannot be #{LOCK_VERBS.fetch(action)}: #{described(locked)} is not editable")
      end

      # A set moved into or out of a locked group changes that group's list
      # of sets (Admin::EditableLock.locked_group_for_move). A new set comes
      # from no group; a group the import adds is not locked yet.
      def refuse_locked_group(entry, record)
        return unless record && (entry.status == :added || entry.changes.key?('group_uuid'))

        from = entry.status == :added ? nil : record_of(entry).permission_set_group_id
        to = @stored.ids(Format.kind(:group))[record['group_uuid']]
        locked = Admin::EditableLock.locked_group_for_move(from: from, to: to, groups: @stored.scope(PermissionSetGroup))
        raise ImportRefused.about(entry, :locked, "cannot move: #{described(locked)} is not editable") if locked
      end

      # A stored record as a message names it: its kind and uuid.
      def described(record)
        kind = Format::KINDS.find { |candidate| record.is_a?(candidate.model.call) }
        "the #{kind ? kind.name : 'record'} #{Format.shown(record.uuid.to_s)}"
      end

      # --- the stored records -----------------------------------------------------

      # The stored records the import changes or removes, and the stored
      # parents of the ones it adds, each with what its lock walk reads.
      def load_records
        @records = wanted_uuids.to_h do |name, uuids|
          kind = Format.kind(name)
          ids = @stored.ids(kind)
          by_id = @stored.records(kind, uuids.uniq.filter_map { |uuid| ids[uuid] }, preload: CHAINS.fetch(name))
          [name, by_id.values.index_by(&:uuid)]
        end
        refuse_vanished!
      end

      # A record the plan read that another write removed since (a save
      # that takes no lock on its set).
      def refuse_vanished!
        wanted_uuids.each do |name, uuids|
          uuid = vanished(name, uuids)
          next unless uuid

          entry = @plan.entries.find { |candidate| candidate.kind == name && candidate.uuid == uuid }
          raise ImportRefused.about(entry, :concurrent, 'was removed by another write while the import ran: nothing was written; ' \
                                                        'run the import again')
        end
      end

      # The uuids of the stored records #load_records reads, by kind.
      def wanted_uuids
        @plan.entries.each_with_object(Hash.new { |hash, kind| hash[kind] = [] }) do |entry, wanted|
          kind, uuid = entry.status == :added ? [Format.parent_name(entry.kind), entry.parent_uuid] : [entry.kind, entry.uuid]
          wanted[kind] << uuid if kind && WRITES.include?(entry.status)
        end
      end

      # The first of `uuids` the plan read as stored that #load_records did not find.
      def vanished(name, uuids)
        stored = @stored.ids(Format.kind(name))
        found = @records.fetch(name)
        uuids.find { |uuid| stored.key?(uuid) && !found.key?(uuid) }
      end

      def record_of(entry) = @records.fetch(entry.kind).fetch(entry.uuid)

      # The stored set or Resource an added record goes under; nil for a
      # group, a set, or a parent the import adds too.
      def stored_parent(entry)
        parent = Format.parent_name(entry.kind)
        parent && @records.fetch(parent, {})[entry.parent_uuid]
      end

      # --- the summary ------------------------------------------------------------

      def record_summary
        counts = ImportResult.new(plan: @plan, applied: true, cache: nil).counts
        tenant = @stored.tenant_id
        Audit.record(EVENT, tenant_id: tenant, ambient_tenant_id: tenant, data: {
                       'operation' => 'definitions_import', 'checksum' => @document.checksum,
                       'format_version' => @document.format_version,
                       'counts' => counts.to_h { |kind, by_status| [kind.to_s, by_status.transform_keys(&:to_s)] }
                     })
      end
    end
  end
end
