# frozen_string_literal: true

require 'test_helper'

module PermissionForge
  module ReleaseReadiness
    # A model whose rows change what someone is permitted (it regenerates
    # permissions) has to be known to the lock of a Muting Permission Set and
    # to the audit log's set column: a model left out of either would be
    # editable on a locked set, or logged against no set. Fails when such a
    # model is added without registering it.
    class PermissionModelRegistrationTest < ActiveSupport::TestCase
      # The roots of the lock: a set and a group are not inside anything a
      # lock applies to. A set's events name the set itself; a group's name
      # none, since a group holds several sets.
      LOCK_ROOTS = %w[PermissionForge::PermissionSet PermissionForge::PermissionSetGroup].freeze
      NO_SET = %w[PermissionForge::PermissionSetGroup].freeze

      def regenerating_models
        PermissionForge::MODEL_NAMES.map { |name| "PermissionForge::#{name}".constantize }
                                    .select { |model| model.include?(PermissionForge::Concerns::PermissionsRegenerator) }
      end

      test 'the models that regenerate permissions are the ones expected' do
        assert_includes regenerating_models, PermissionForge::PermissionSetCustomPermission
        assert_operator regenerating_models.size, :>=, 7
      end

      test 'every model that regenerates permissions is placed under the editable lock' do
        missing = regenerating_models.map(&:name) - LOCK_ROOTS - PermissionForge::Admin::EditableLock::PARENTS.keys

        assert_empty missing, "add these to EditableLock::PARENTS: #{missing.join(', ')}"
      end

      test 'every model that regenerates permissions names its Permission Set in the audit log' do
        missing = regenerating_models.reject { |model| NO_SET.include?(model.name) }
                                     .map(&:audit_model_key) - PermissionForge::Concerns::RecordsAuditEvents::PERMISSION_SET.keys

        assert_empty missing, "add these to RecordsAuditEvents::PERMISSION_SET: #{missing.join(', ')}"
      end
    end
  end
end
