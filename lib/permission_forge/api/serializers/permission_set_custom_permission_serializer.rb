# frozen_string_literal: true

module PermissionForge
  module Api
    module Serializers
      class PermissionSetCustomPermissionSerializer < BaseSerializer
        attributes :id, :uuid, *reference(:permission_set), :key, :is_active,
                   :created_at, :updated_at
      end
    end
  end
end
