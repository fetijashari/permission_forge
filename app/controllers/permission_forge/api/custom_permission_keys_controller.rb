# frozen_string_literal: true

module PermissionForge
  module Api
    # The custom permission keys the application declares
    # (`config.custom_permission`), in declaration order: what a client may
    # add to a set. Read-only; each key with its label and description in
    # the request's locale and its category, paged like every list of the
    # API (page, per_page). Needs no table.
    #
    # The keys are not records: they come from the in-memory registry, an
    # Array, so this list is paged here and not by `api_pagination_handler`
    # (written for ActiveRecord scopes, `scope.page(page).per(per_page)`),
    # and `api_serializer_overrides` has no key for it (it overrides how a
    # stored row is written). The pagination meta has the shape of every
    # other list.
    class CustomPermissionKeysController < BaseController
      def index
        entries = PermissionForge.custom_permissions.to_a
        per_page = clamped_per_page
        page = entries.drop((current_page - 1) * per_page).first(per_page)
        render json: { data: page.map { |entry| key_payload(entry) },
                       meta: { pagination: { page: current_page, per_page: per_page, total_count: entries.size } } }
      end

      private

      def key_payload(entry)
        { key: entry.key, label: entry.label, description: entry.description, category: entry.category }
      end
    end
  end
end
