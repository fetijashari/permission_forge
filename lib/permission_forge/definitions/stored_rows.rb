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
      # @return [Array<Symbol>] the kinds whose table is not there (the custom permissions table before its
      #   migration): read as no rows
      attr_reader :missing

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

      private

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
