# frozen_string_literal: true

module PermissionForge
  module Html
    # The one list of admin screens: every page, drawer, dialog and audit page
    # of the sample data, the locked and broken variants, and the requests the
    # admin answers with a re-rendered form (422). Built from the ids of the
    # sample data, so the whole-UI tests (AdminPagePaths, on the suite's
    # fixtures) and the browser probe (test/support/preview_app.rb, on its
    # seeds) walk the same screens. admin_page_paths_test.rb checks that every
    # GET route of the engine and every 422 render site is on it, and that
    # the walk renders every template.
    class AdminPaths
      # A request and the answer the admin gives it. `site` is the controller
      # and the method that renders the answer (`controller#method`, as
      # admin_page_paths_test.rb scans them); `status` the final status (after
      # a redirect); `renders` false for a bodiless answer (an export's 422);
      # `kind` :refused (a re-rendered form), :flow (a change that redirects
      # to a toast) or :page (a POST the admin answers with a page, 200).
      Request = Struct.new(:site, :verb, :path, :params, :status, :renders, :kind, keyword_init: true) do
        def renders? = renders != false

        def to_h = super.compact
      end

      attr_reader :ids

      # @param ids [Hash] :ana, :assignment, :set, :resource, :email, :muting,
      #   :locked, :group, :action, :rule, :broken (record ids); :updated_event,
      #   :destroyed_event (event uuids, nil when none was recorded); :conditions
      #   (optional: a set whose conditions nobody can judge, its Conditions tab's banner)
      def initialize(**ids)
        @ids = ids
      end

      def paths
        people_paths + permission_set_paths + locked_paths + resource_paths + other_paths + audit_paths
      end

      # The 422 answers: one entry per render site, with the params that reach it.
      def error_states
        requests.select { |request| request.kind == :refused }
      end

      # Changes that redirect to a page with a toast (the sticky layers after a POST).
      def flows
        requests.select { |request| request.kind == :flow }
      end

      # Forms the admin answers with a page of their own, not a redirect: the
      # two reviews, the bulk assignment preview, the rule builder's refresh.
      def posted_pages
        requests.select { |request| request.kind == :page }
      end

      private

      def id(key) = ids.fetch(key)
      def person = "/people/#{id(:ana)}"
      def set_path = "/permission_sets/#{id(:set)}"
      def resource_base = "#{set_path}/resources/Customer"
      def locked_base = "/permission_sets/#{id(:locked)}"

      def people_paths
        [
          '/', '/?cleanup=1', '/?privacy=all', '/people', '/people?filter=ending', person,
          "#{person}?tab=effective&why=Customer.read_access", "#{person}?tab=audit",
          "#{person}/remove_all", "#{person}/consent", "#{person}/erasure",
          '/assignments/new', "/assignments/new?user_id=#{id(:ana)}", "/assignments/#{id(:assignment)}/remove"
        ]
      end

      def permission_set_paths
        [
          '/permission_sets/new', set_path, "#{set_path}?tab=assignments", "#{set_path}?tab=conditions",
          "#{set_path}?tab=custom_permissions",
          "#{set_path}?tab=audit", "#{set_path}/delete", "#{set_path}/switch_mode", "/permission_sets/#{id(:muting)}",
          "#{set_path}/bulk_assignment/new", "#{set_path}/bulk_assignment/revoke?user_ids[]=#{id(:ana)}",
          "#{set_path}/resources/new"
        ] + list_paths + overview_paths
      end

      # The list, filtered and searched by a Resource name, and a conditional set's tab when there is one.
      def list_paths
        ['/permission_sets', '/permission_sets?filter=muting', '/permission_sets?q=customer',
         *("/permission_sets/#{ids[:conditions]}?tab=conditions" if ids[:conditions])]
      end

      # A set's Resources opened by family, narrowed, with View All, of no family, and a muting set's.
      def overview_paths
        ["#{set_path}/overview", "#{set_path}/overview?view=groups", "#{set_path}/overview?only=narrowed",
         "#{set_path}/overview?only=view_all", "#{set_path}/overview?only=-", "/permission_sets/#{id(:muting)}/overview"]
      end

      # A locked set (read-only inputs, no savebar) down to its field and rules,
      # and the edit page of a rule whose column is misspelled.
      def locked_paths
        [
          locked_base, "#{locked_base}?tab=assignments", "#{locked_base}/resources/Customer",
          "#{locked_base}/resources/Customer?tab=rules", "#{locked_base}/resources/Customer/fields/name",
          "#{resource_base}/rules/#{id(:broken)}/edit"
        ]
      end

      def resource_paths
        base = resource_base
        [
          base, "#{base}?tab=actions", "#{base}?tab=rules", "#{base}/delete", "#{base}/fields/email",
          "#{base}/fields/domain?explain_user_id=#{id(:ana)}",
          "#{base}/actions/new", "#{base}/actions/new?key=merge", "#{base}/actions/#{id(:action)}",
          "#{base}/actions/#{id(:action)}/delete",
          "#{base}/rules/new", "#{base}/rules/#{id(:rule)}/edit", "#{base}/rules/#{id(:rule)}/delete",
          "#{base}/rules/preview?rule%5Bfield_name%5D=supplier_id&rule%5Boperator%5D=equal&rule%5Bcurrent_user%5D=1"
        ]
      end

      def other_paths
        [
          '/field_lookup', '/field_lookup?resource=Customer&field=email', '/groups', '/groups?new=1',
          "/groups/#{id(:group)}", "/groups/#{id(:group)}/delete", '/settings', '/settings?q=cache&changed=1'
        ]
      end

      # The audit log, filtered, one event of each shape (an update's
      # before/after, a destroy's snapshot), and page 2.
      def audit_paths
        ana = id(:ana)
        [
          '/audit', "/audit?event=assignment.granted&from=2020-01-01&permission_set=#{id(:set)}", '/audit?page=2',
          "/audit?actor_type=user&actor_id=#{ana}&subject_user_id=#{ana}&correlation_id=x&record_type=PermissionForge::PermissionSet&record_id=1",
          *%i[updated_event destroyed_event].filter_map { |key| ids[key] && "/audit/#{ids[key]}" }
        ]
      end

      def rule_params
        { rule: { name: '', field_name: 'name', operator: 'equal', value: 'x' } }
      end

      def requests
        refused.map { |site, verb, path, params| Request.new(site: site, verb: verb, path: path, params: params, status: 422, kind: :refused) } +
          [Request.new(site: 'audit_events#invalid_filters', verb: :get, path: '/audit.csv', params: { actor_id: %w[1 2] },
                       status: 422, renders: false, kind: :refused),
           Request.new(site: 'people#refresh_cache', verb: :post, path: "#{person}/refresh_cache", params: {}, status: 200, kind: :flow)] +
          pages.map { |site, path, params| Request.new(site: site, verb: :post, path: path, params: params, status: 200, kind: :page) }
      end

      # [site, path, params] of every POST answered with a page (200).
      def pages
        [
          ['permission_sets#review', "#{set_path}/review",
           { pf: { resources: { id(:resource) => { read_access: '1', create_access: '1', edit_access: '1', delete_access: '0' } } } }],
          ['resources#review', "#{resource_base}/review", { pf: { fields: { id(:email) => { level: 'read' } } } }],
          ['bulk_assignments#preview', "#{set_path}/bulk_assignment/preview", { identifiers: "bo@acme.test\nghost@x.test" }],
          ['permission_set_rules#refresh', "#{resource_base}/rules/refresh", rule_params]
        ]
      end

      # [site, verb, path, params] of every refused form or filter the admin re-renders.
      def refused
        [
          ['assignments#create', :post, '/assignments', { expiry: 'custom', custom_date: '' }],
          ['audit_events#invalid_filters', :get, '/audit', { from: '2026-02-30' }],
          ['bulk_assignments#create', :post, "#{set_path}/bulk_assignment", { identifiers: 'nobody@x.test' }],
          ['people#erase', :post, "#{person}/erasure", { confirmation: 'someone else' }],
          ['permission_set_editor#render_conditions_refused', :patch, "#{set_path}/conditions", { allowed_ips: "10.0.0.0/8\n10.0.0.300" }],
          ['permission_set_groups#render_blank_name', :post, '/groups', { name: '' }],
          ['permission_set_rules#save_rule', :post, "#{resource_base}/rules", rule_params],
          ['permission_set_rules#save_rule', :patch, "#{resource_base}/rules/#{id(:rule)}", rule_params],
          ['permission_sets#create', :post, '/permission_sets', { type: 'granting', name: '' }],
          ['resource_actions#render_invalid', :post, "#{resource_base}/actions", { resource_action: { name: 'Bad Key!' } }],
          ['resources#create', :post, "#{set_path}/resources", { model_name: 'Customer', preset: 'read' }]
        ]
      end
    end
  end
end
