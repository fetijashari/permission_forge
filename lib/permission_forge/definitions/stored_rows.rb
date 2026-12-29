# frozen_string_literal: true

module PermissionForge
  module Definitions
    # The stored rows a file is made from, or compared with: every kind of
    # the format, read through its model, one query per kind, whatever the
    # number of rows. With tenancy on, every read names the current tenant
    # itself (`where(tenant column: tenant)`, not the models' default scope),
    # with the tenant read once, when the call begins: a caller's `unscoped`
    # block cannot widen a read, a tenant switched or cleared inside the call
    # changes none, and a row with no tenant (stored before tenancy was on)
    # is in no export. Values are the stored ones, typed by the column
    # (`pluck`: no record is built, no reader of the model runs). Each row is
    # a Hash of the format's columns plus `:id` and `:parent_id` (Symbols:
    # never a key of a file).
    #
    # @api private
    class StoredRows
      # How many ids one query names.
      SLICE = 1000

      # @return [Array<Symbol>] the kinds whose table is not there (the custom permissions table before its
      #   migration): read as no rows
      attr_reader :missing

      # @return [Object, nil] the tenant read when the call began (nil without tenancy)
      attr_reader :tenant_id

      # @param sets [:all, Array<String>] every set of the tenant, or the sets with these uuids
      def initialize(sets: :all)
        @sets = sets
        @tenant_id = PermissionForge.ambient_tenant_id
        @missing = []
        @rows = {}
      end

      # @param kind [Format::Kind]
      # @return [Array<Hash>] the kind's rows
      def rows(kind)
        @rows[kind.name] ||= read(kind)
      end

      # The uuid of each row of `kind`, by id.
      #
      # @param kind [Format::Kind]
      # @return [Hash{Object => String}]
      def uuids(kind)
        (@uuids ||= {})[kind.name] ||= rows(kind).to_h { |row| [row[:id], row['uuid']] }
      end

      # The id of each row of `kind`, by uuid.
      #
      # @param kind [Format::Kind]
      # @return [Hash{String => Object}]
      def ids(kind)
        (@ids ||= {})[kind.name] ||= rows(kind).to_h { |row| [row['uuid'], row[:id]] }
      end

      # The tenant column and the tenant read when the call began, for a new
      # row of `model` (empty without tenancy, or for a table without the
      # column): a tenant switched inside the call never receives a row.
      #
      # @param model [Class]
      # @return [Hash{String => Object}]
      def tenant_values(model)
        return {} unless PermissionForge.configuration.tenant_enabled?

        column = tenant_column(model)
        column ? { column => @tenant_id } : {}
      end

      # Locks the tenant for an import (ImportLock), then every group and
      # every set of the tenant, by ascending id (a row lock until the
      # transaction ends; SQLite takes none), before any row is read: a
      # second import waits, so does a write that locks one of those rows
      # (the set editor's batched save), and the import's plan is read from
      # rows those writes do not change meanwhile.
      #
      # The rows are locked by their ids (#parent_ids, read before the
      # transaction): a locking read filtered by the tenant column alone
      # would, on MySQL without an index on that column, lock every row it
      # scans, every tenant's. (A group or set created after the ids are
      # read is not locked.)
      #
      # @param parents [Hash{Class=>Array}] #parent_ids
      # @return [void]
      def lock_parents!(parents)
        ImportLock.take(@tenant_id)
        parents.each do |model, ids|
          ids.each_slice(SLICE) { |slice| model.unscoped.where(model.primary_key => slice).order(:id).lock.ids }
        end
      end

      # The ids of the tenant's groups, then its sets, ascending: the rows
      # #lock_parents! locks. Read before the import's transaction opens:
      # on MySQL the snapshot of a transaction starts at its first plain
      # read, which must come after the locks, or the plan is read from
      # rows as they were before a save the import waited for.
      #
      # @return [Hash{Class=>Array}]
      def parent_ids
        [PermissionSetGroup, PermissionSet].to_h { |model| [model, tenant_rows(model).order(:id).ids] }
      end

      # The stored records of `kind` with these ids, read in the tenant, the
      # belongs_to associations in `preload` loaded with them, each read in
      # the tenant too (never through the models' default scope, which a
      # tenant switched inside the call would change).
      #
      # @param kind [Format::Kind]
      # @param ids [Array]
      # @param preload [Array, Hash, Symbol] belongs_to associations to load with them
      # @return [Hash{Object => ActiveRecord::Base}] by id
      def records(kind, ids, preload: [])
        found = of_model(kind.model.call, ids)
        attach(found.values, preload)
        found
      end

      # The model's rows of the tenant read when the call began (every row
      # without tenancy), never through the models' default scope.
      #
      # @param model [Class]
      # @return [ActiveRecord::Relation]
      def scope(model) = tenant_rows(model)

      # The stored records of `model` with these ids, read in the tenant.
      #
      # @param model [Class]
      # @param ids [Array]
      # @return [Hash{Object => ActiveRecord::Base}] by id
      def of_model(model, ids)
        ids.each_slice(SLICE).with_object({}) do |slice, found|
          tenant_rows(model).where(model.primary_key => slice).each { |record| found[record.id] = record }
        end
      end

      private

      # Sets each record's belongs_to targets named in `spec` (a Symbol, an
      # Array, or a Hash of an association to what to load under it), read
      # in the tenant: a target outside it is nil.
      def attach(records, spec)
        case spec
        when Array then spec.each { |part| attach(records, part) }
        when Hash then spec.each { |name, under| attach(attach_one(records, name), under) }
        else attach_one(records, spec)
        end
      end

      # @return [Array<ActiveRecord::Base>] the targets found
      def attach_one(records, name)
        return [] if records.empty?

        reflection = records.first.class.reflect_on_association(name)
        targets = targets_of(reflection, records)
        records.each { |record| record.association(name).target = targets[record[reflection.foreign_key]] }
        targets.values
      end

      # The records `reflection` points the records to, read in the tenant, by id.
      def targets_of(reflection, records)
        key = reflection.foreign_key
        of_model(reflection.klass, records.filter_map { |record| record[key] }.uniq)
      end

      def read(kind)
        scope = scope_of(kind)
        return [] unless scope

        parent = parent_column(kind)
        scope.pluck(*[kind.model.call.primary_key, parent, *kind.column_names].compact).map do |values|
          id, *rest = values
          row = { id: id }
          row[:parent_id] = rest.shift if parent
          row.merge!(values_of(kind, rest))
        end
      end

      # The column a row names its parent by: its set's or Resource's id, a
      # set's group id; nil for a group.
      def parent_column(kind) = kind.parent_column || (kind.name == :set ? 'permission_set_group_id' : nil)

      def values_of(kind, values)
        kind.columns.zip(values).to_h { |column, value| [column.name, Definitions.stored_value(value, column.type)] }
      end

      # The relation the kind's rows are read from: a subquery of its parent's,
      # so every kind is one query and nothing is read outside the sets asked
      # for. nil: the table is not there.
      def scope_of(kind)
        case kind.name
        when :set then set_scope
        when :group then group_scope
        when :custom_permission then custom_permission_scope
        else tenant_rows(kind.model.call).where(kind.parent_column => scope_of(Format.parent_of(kind)).select(:id))
        end
      end

      def set_scope
        scope = tenant_rows(PermissionSet)
        @sets == :all ? scope : scope.where(uuid: @sets)
      end

      def group_scope
        scope = tenant_rows(PermissionSetGroup)
        return scope if @sets == :all

        scope.where(id: set_scope.select(:permission_set_group_id))
      end

      # The model's rows of the tenant read in initialize (every row without
      # tenancy; none when no tenant was current). A table without the tenant
      # column (custom permissions before their tenant migration) is read
      # through its set only, which is.
      def tenant_rows(model)
        return model.all unless PermissionForge.configuration.tenant_enabled?

        of_tenant(model.unscoped, tenant_column(model))
      end

      # The tenant column, when the model's table has it.
      def tenant_column(model)
        column = PermissionForge.configuration.resolved_tenant_column.to_s
        column if SchemaRead.column?(model, column, ignored: false)
      end

      # The rows whose tenant column holds the tenant read in initialize
      # (every row of a table without the column).
      def of_tenant(rows, column)
        return rows unless column

        @tenant_id.nil? ? rows.none : rows.where(column => @tenant_id)
      end

      def custom_permission_scope
        unless PermissionSetCustomPermission.table?
          @missing << :custom_permission
          return
        end

        tenant_rows(PermissionSetCustomPermission).where(permission_set_id: set_scope.select(:id))
      end
    end
  end
end
