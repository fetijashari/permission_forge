require_relative 'admin_test_case'

module PermissionForge
  module Html
    # config.admin_change_authorization in the admin screens. Every route that
    # changes what a Permission Set or group contains, and every confirmation
    # page the editable lock guards, asks it (CASES: the base action first,
    # then every specific action the change implies); every other mutating
    # route names one of REASONS (NOT_ASKED), so a new route fails here until
    # it is classified. A refusal changes no row, writes no change event,
    # records one admin.auth_failed and goes back with the alert. The
    # parameter-level tests below cover what a route cannot show: a change
    # set reaching another Resource, a group move, an is_active switch.
    class ChangeAuthorizationTest < AdminTestCase
      # The rows a refused request must leave as they were.
      MODELS = %w[PermissionSet PermissionSetGroup Resource ResourceField ResourceAction PermissionSetRule
                  PermissionSetUser PermissionSetGroupUser PermissionSetCustomPermission].freeze

      SET = -> { "/permission_sets/#{@set.id}" }
      RES = -> { "/permission_sets/#{@set.id}/resources/Customer" }
      NONE = -> { {} }

      # site => [verb, path, params, [[action, record], ...] asked in order]
      # (a Class stands for a create's new record of that class).
      CASES = {
        'permission_sets#create' => [:post, -> { '/permission_sets' }, -> { { name: 'New set', type: 'muting' } },
                                     -> { [[:create, PermissionForge::PermissionSet]] }],
        'permission_sets#review' => [:post, -> { "#{instance_exec(&SET)}/review" }, -> { { pf: { set: { name: 'Wider' } } } },
                                     -> { [[:update, @set]] }],
        'permission_sets#apply' => [:patch, -> { "#{instance_exec(&SET)}/apply" }, -> { { pf: { set: { name: 'Wider' } } } },
                                    -> { [[:update, @set]] }],
        'permission_sets#duplicate' => [:post, -> { "#{instance_exec(&SET)}/duplicate" }, NONE, -> { [[:clone, @set]] }],
        'permission_sets#destroy' => [:delete, SET, NONE, -> { [[:destroy, @set]] }],
        'permission_sets#confirm_destroy' => [:get, -> { "#{instance_exec(&SET)}/delete" }, NONE, -> { [[:destroy, @set]] }],
        'permission_sets#switch_mode' => [:patch, -> { "#{instance_exec(&SET)}/switch_mode" }, NONE,
                                          -> { [[:update, @set], [:switch_mode, @set]] }],
        'permission_sets#confirm_switch_mode' => [:get, -> { "#{instance_exec(&SET)}/switch_mode" }, NONE,
                                                  -> { [[:update, @set], [:switch_mode, @set]] }],
        'permission_sets#conditions' => [:patch, -> { "#{instance_exec(&SET)}/conditions" }, -> { { allowed_ips: '10.0.0.1' } },
                                         -> { [[:update, @set], [:change_conditions, @set]] }],
        'resources#create' => [:post, -> { "#{instance_exec(&SET)}/resources" }, -> { { model_name: 'Supplier', preset: 'full' } },
                               -> { [[:create, PermissionForge::Resource]] }],
        'resources#review' => [:post, -> { "#{instance_exec(&RES)}/review" },
                               -> { { pf: { resources: { @resource.id => { delete_access: '1', read_access: '1' } } } } },
                               -> { [[:update, @resource]] }],
        'resources#apply' => [:patch, -> { "#{instance_exec(&RES)}/apply" },
                              -> { { pf: { resources: { @resource.id => { delete_access: '1', read_access: '1' } } } } },
                              -> { [[:update, @resource]] }],
        'resources#sync' => [:post, -> { "#{instance_exec(&RES)}/sync" }, -> { { level: 'edit' } },
                             -> { [[:generate_fields, @resource]] }],
        'resources#destroy' => [:delete, RES, NONE, -> { [[:destroy, @resource]] }],
        'resources#confirm_destroy' => [:get, -> { "#{instance_exec(&RES)}/delete" }, NONE, -> { [[:destroy, @resource]] }],
        'resource_fields#update' => [:patch, -> { "#{instance_exec(&RES)}/fields/email" }, -> { { field: { level: 'edit' } } },
                                     -> { [[:update, @email]] }],
        'resource_fields#acknowledge' => [:post, -> { "#{instance_exec(&RES)}/fields/email/acknowledge" }, NONE,
                                          -> { [[:update, @email], [:acknowledge, @email]] }],
        'resource_fields#apply_recommendation' => [:post, -> { "#{instance_exec(&RES)}/fields/email/apply_recommendation" },
                                                   NONE, -> { [[:update, @email]] }],
        'resource_actions#create' => [:post, -> { "#{instance_exec(&RES)}/actions" },
                                      -> { { resource_action: { name: 'archive', is_permitted: '1', is_active: '1' } } },
                                      -> { [[:create, PermissionForge::ResourceAction]] }],
        'resource_actions#update' => [:patch, -> { "#{instance_exec(&RES)}/actions/#{@action.id}" },
                                      -> { { resource_action: { label: 'Wider' } } }, -> { [[:update, @action]] }],
        'resource_actions#destroy' => [:delete, -> { "#{instance_exec(&RES)}/actions/#{@action.id}" }, NONE,
                                       -> { [[:destroy, @action]] }],
        'resource_actions#confirm_destroy' => [:get, -> { "#{instance_exec(&RES)}/actions/#{@action.id}/delete" }, NONE,
                                               -> { [[:destroy, @action]] }],
        'permission_set_rules#create' => [:post, -> { "#{instance_exec(&RES)}/rules" },
                                          -> { { rule: { name: 'Mine', field_name: 'name', operator: 'equal', value: 'x' } } },
                                          -> { [[:create, PermissionForge::PermissionSetRule]] }],
        'permission_set_rules#update' => [:patch, -> { "#{instance_exec(&RES)}/rules/#{@rule.id}" },
                                          -> { { rule: { name: 'Wider', field_name: 'name', operator: 'equal', value: 'y' } } },
                                          -> { [[:update, @rule]] }],
        'permission_set_rules#toggle' => [:patch, -> { "#{instance_exec(&RES)}/rules/#{@rule.id}/toggle" }, NONE,
                                          -> { [[:update, @rule], [:toggle, @rule]] }],
        'permission_set_rules#destroy' => [:delete, -> { "#{instance_exec(&RES)}/rules/#{@rule.id}" }, NONE,
                                           -> { [[:destroy, @rule]] }],
        'permission_set_rules#confirm_destroy' => [:get, -> { "#{instance_exec(&RES)}/rules/#{@rule.id}/delete" }, NONE,
                                                   -> { [[:destroy, @rule]] }],
        'permission_set_groups#create' => [:post, -> { '/groups' }, -> { { name: 'New group' } },
                                           -> { [[:create, PermissionForge::PermissionSetGroup]] }],
        'permission_set_groups#update' => [:patch, -> { "/groups/#{@group.id}" }, -> { { group: { name: 'Renamed' } } },
                                           -> { [[:update, @group]] }],
        'permission_set_groups#duplicate' => [:post, -> { "/groups/#{@group.id}/duplicate" }, NONE,
                                              -> { [[:clone, @group], [:clone, @grouped]] }],
        'permission_set_groups#destroy' => [:delete, -> { "/groups/#{@group.id}" }, NONE, -> { [[:destroy, @group]] }],
        'permission_set_groups#confirm_destroy' => [:get, -> { "/groups/#{@group.id}/delete" }, NONE,
                                                    -> { [[:destroy, @group]] }],
        'permission_set_groups#add_set' => [:post, -> { "/groups/#{@group.id}/add_set" }, -> { { permission_set_id: @set.id } },
                                            -> { [[:update, @set], [:add_set, @group]] }],
        'permission_set_groups#remove_set' => [:delete, -> { "/groups/#{@group.id}/remove_set" },
                                               -> { { permission_set_id: @grouped.id } },
                                               -> { [[:update, @grouped], [:remove_set, @group]] }]
      }.freeze

      # Why a mutating route does not ask the hook — one of these, nothing else.
      REASONS = {
        assignment: 'who holds a set or belongs to a group: admin_assignment_authorization',
        data_subject: 'a data-subject duty on assignments',
        preference: "the browser's own theme and banners",
        no_write: 'reads, redraws or rebuilds a cache; writes no row'
      }.freeze

      NOT_ASKED = {
        'preferences#update' => :preference,
        'maintenance#cleanup' => :assignment,
        'people#remove_all' => :assignment,
        'people#refresh_cache' => :no_write,
        'people#withdraw_consent' => :data_subject,
        'people#erase' => :data_subject,
        'assignments#create' => :assignment, 'assignments#update' => :assignment, 'assignments#destroy' => :assignment,
        'assignments#keep' => :assignment, 'assignments#restore' => :assignment, 'assignments#undo' => :assignment,
        'bulk_assignments#create' => :assignment, 'bulk_assignments#revoke' => :assignment,
        'bulk_assignments#preview' => :no_write,
        'permission_set_group_users#create' => :assignment, 'permission_set_group_users#destroy' => :assignment,
        'permission_set_rules#refresh' => :no_write,
        'permission_set_rules#count' => :no_write,
        'permission_set_rule_counts#create' => :no_write
      }.freeze

      setup do
        @action = create_resource_action(resource: @resource)
        @rule = create_permission_set_rule(permission_set: @set, resource: @resource, field_name: 'name', operator: 'equal',
                                           field_value: 'a')
        @group = create_permission_set_group(name: 'Ops')
        @grouped = create_permission_set(name: 'Grouped', permission_set_group: @group)
        @calls = []
      end

      def self.mutating_sites
        PermissionForge::Engine.routes.routes.filter_map do |route|
          controller = route.defaults[:controller].to_s
          next if route.verb.blank? || route.verb == 'GET' || controller.start_with?('permission_forge/api/')

          "#{controller.delete_prefix('permission_forge/')}##{route.defaults[:action]}"
        end.uniq
      end

      test 'every mutating admin route either asks admin_change_authorization or names a reason it does not' do
        sites = self.class.mutating_sites

        assert_empty sites - CASES.keys - NOT_ASKED.keys, 'classify the route in CASES (and ask the hook) or NOT_ASKED'
        assert_empty CASES.keys & NOT_ASKED.keys
        assert_empty NOT_ASKED.keys - sites, 'a stale entry'
        assert_empty NOT_ASKED.values - REASONS.keys, 'a reason outside REASONS'
      end

      test 'the controllers ask the hook for exactly the routes CASES lists' do
        controllers = CASES.keys.map { |site| site.split('#').first }.uniq
        registered = controllers.flat_map do |name|
          "PermissionForge::#{name.camelize}Controller".constantize.pf_change_actions.keys.map { |action| "#{name}##{action}" }
        end

        assert_equal CASES.keys.sort, registered.sort
      end

      CASES.each do |site, (verb, path, params, requests)|
        test "#{site} asks admin_change_authorization the base action first; a refusal changes nothing" do
          refuse_all
          before = rows
          events = PermissionForge::AuditEvent.unscoped.count
          action, = instance_exec(&requests).first

          public_send(verb, pf(instance_exec(&path)), params: instance_exec(&params))

          assert_response :redirect
          assert_equal I18n.t('permission_forge.flash.change_not_authorized'), flash[:alert]
          assert_equal [action], @calls.map(&:first)
          assert_equal before, rows, 'no row changed'
          assert_equal events + 1, PermissionForge::AuditEvent.unscoped.count, 'one event: the refusal'
          event = PermissionForge::AuditEvent.unscoped.order(:id).last
          assert_equal ['admin.auth_failed', 'change_not_authorized', 'admin_change_authorization', action.to_s],
                       [event.event, *event.data.values_at('reason', 'hook', 'action')]
        end

        test "#{site} asks every action of the change, in order, when each is allowed" do
          allow_all

          public_send(verb, pf(instance_exec(&path)), params: instance_exec(&params))

          assert_requests instance_exec(&requests)
        end
      end

      # --- parameters inside a route ---------------------------------------

      test 'a Resource page saves its own Resource only: never the set header or another Resource' do
        supplier = create_resource(permission_set: @set, name: 'Supplier', read_access: true, delete_access: false)
        allow_all
        params = { pf: { set: { name: 'Renamed', is_active: '0' },
                         resources: { @resource.id => { delete_access: '1' }, supplier.id => { delete_access: '1' } } } }

        patch pf("#{instance_exec(&RES)}/apply"), params: params

        assert @resource.reload.delete_access
        assert_not supplier.reload.delete_access, 'another Resource is not this page’s'
        assert_equal ['Sales rep', true], [@set.reload.name, @set.is_active], 'the set header is not this page’s'
        assert_requests [[:update, @resource]]
      end

      test 'moving a set into a group in the set editor asks :add_set of it; out of one :remove_set' do
        other = create_permission_set_group(name: 'Sales')
        allow_all

        patch pf("#{instance_exec(&SET)}/apply"), params: { pf: { set: { permission_set_group_id: other.id } } }
        assert_requests [[:update, @set], [:add_set, other]]

        @calls.clear
        patch pf("/permission_sets/#{@grouped.id}/apply"), params: { pf: { set: { permission_set_group_id: other.id } } }
        assert_requests [[:update, @grouped], [:add_set, other], [:remove_set, @group]]
        assert_equal other.id, @grouped.reload.permission_set_group_id
      end

      test 'a refused group move changes nothing' do
        refuse(:remove_set)

        patch pf("/permission_sets/#{@grouped.id}/apply"), params: { pf: { set: { permission_set_group_id: '' } } }

        assert_equal @group.id, @grouped.reload.permission_set_group_id
        assert_audit_event('admin.auth_failed', record_id: @group.id.to_s, data: { 'action' => 'remove_set' })
      end

      test 'a new set in a group, started from another set, asks :create, :add_set and :clone' do
        allow_all

        post pf('/permission_sets'), params: { name: 'Copy', type: 'granting', permission_set_group_id: @group.id,
                                               start_from_granting: @set.id }

        assert_requests [[:create, PermissionForge::PermissionSet], [:add_set, @group], [:clone, @set]]
        new_set = @calls.first.last
        assert_equal ['Copy', @group.id, false], [new_set.name, new_set.permission_set_group_id, new_set.is_muting]
      end

      test 'adding a set from another group also asks :remove_set of the group it leaves' do
        other = create_permission_set_group(name: 'Sales')
        allow_all

        post pf("/groups/#{other.id}/add_set"), params: { permission_set_id: @grouped.id }

        assert_requests [[:update, @grouped], [:add_set, other], [:remove_set, @group]]
      end

      test 'switching is_active anywhere asks :toggle after :update' do
        allow_all
        patch pf("#{instance_exec(&SET)}/apply"), params: { pf: { set: { is_active: '0' } } }
        patch pf("#{instance_exec(&RES)}/apply"), params: { pf: { resources: { @resource.id => { is_active: '0' } } } }
        patch pf("#{instance_exec(&RES)}/fields/email"), params: { field: { is_active: '0' } }
        patch pf("#{instance_exec(&RES)}/actions/#{@action.id}"), params: { resource_action: { is_active: '0' } }
        patch pf("/groups/#{@group.id}"), params: { group: { is_active: '0' } }

        toggled = @calls.filter_map { |action, record| record if action == :toggle }
        assert_equal [@set, @resource, @email, @action, @group].map(&:id), toggled.map(&:id)
        assert_equal [@set, @resource, @email, @action, @group].map(&:class), toggled.map(&:class)
      end

      # Every spelling ParamShapes reads as false (and as true), on each screen
      # that saves an is_active it reads itself: the hook is asked :toggle
      # exactly when the save switches the row.
      OFF = %w[false False FALSE 0 f F off Off oFf OFF].freeze
      ON = %w[true True TRUE 1 t T on On ON].freeze

      {
        'group' => [-> { @group }, -> { "/groups/#{@group.id}" }, :group],
        'field' => [-> { @email }, -> { "#{instance_exec(&RES)}/fields/email" }, :field],
        'action' => [-> { @action }, -> { "#{instance_exec(&RES)}/actions/#{@action.id}" }, :resource_action]
      }.each do |name, (record, path, key)|
        test "a #{name}'s is_active: every spelling the save reads asks :toggle exactly when it switches" do
          allow_all
          row = instance_exec(&record)

          (OFF.map { |v| [v, false] } + ON.map { |v| [v, true] }).each do |value, saved|
            row.update_columns(is_active: !saved)
            @calls.clear
            patch pf(instance_exec(&path)), params: { key => { is_active: value } }

            assert_equal saved, row.reload.is_active, value
            assert_includes @calls.map(&:first), :toggle, value

            @calls.clear
            patch pf(instance_exec(&path)), params: { key => { is_active: value } }
            assert_not_includes @calls.map(&:first), :toggle, "#{value}: unchanged"
          end
        end

        test "a #{name}'s is_active the save cannot read is refused before the hook is asked" do
          allow_all
          row = instance_exec(&record)

          patch pf(instance_exec(&path)), params: { key => { is_active: 'maybe' } }

          assert_empty @calls
          assert row.reload.is_active
        end
      end

      test 'a rule saved with is_active off in any spelling asks :toggle' do
        allow_all

        OFF.each do |value|
          @rule.update_columns(is_active: true)
          @calls.clear
          patch pf("#{instance_exec(&RES)}/rules/#{@rule.id}"),
                params: { rule: { name: 'Wider', field_name: 'name', operator: 'equal', value: 'y', is_active: value } }

          assert_not @rule.reload.is_active, value
          assert_equal %i[update toggle], @calls.map(&:first), value
        end
      end

      test 'a refused :toggle leaves a muting set switched on' do
        muting = create_permission_set(name: 'No exports', is_muting: true)
        refuse(:toggle)

        patch pf("/permission_sets/#{muting.id}/apply"), params: { pf: { set: { is_active: '0' } } }

        assert muting.reload.is_active
        assert_audit_event('admin.auth_failed', permission_set_id: muting.id, data: { 'action' => 'toggle' })
      end

      test 'a field without a row is a :create of the new ResourceField at the posted level' do
        allow_all
        PermissionForge::ResourceField.where(resource: @resource, name: 'name').delete_all

        patch pf("#{instance_exec(&RES)}/fields/name"), params: { field: { level: 'read' } }

        action, record = @calls.first
        assert_equal :create, action
        assert record.new_record?
        assert_equal ['name', @resource.id, true, false], [record.name, record.resource_id, record.read_access, record.edit_access]
      end

      test 'a custom permission switched in the set editor asks :toggle of its row; a new one :create of a frozen copy' do
        PermissionForge.configure do |config|
          config.custom_permission 'reports.sales_dashboard.view'
          config.custom_permission 'reports.monthly.export'
        end
        row = @set.custom_permissions.create!(key: 'reports.sales_dashboard.view')
        allow_all

        patch pf("#{instance_exec(&SET)}/apply"),
              params: { pf: { custom_permissions: { 'reports.sales_dashboard.view' => '0', 'reports.monthly.export' => '1' } } }

        assert_requests [[:update, @set], [:toggle, row], [:create, PermissionForge::PermissionSetCustomPermission]]
        created = @calls.last.last
        assert_equal ['reports.monthly.export', @set.id, true], [created.key, created.permission_set_id, created.is_active]
        assert_raises(FrozenError) { created.is_active = false }
        assert_not row.reload.is_active
        assert @set.custom_permissions.find_by(key: 'reports.monthly.export').is_active
      end

      test 'a refused custom permission :create or :toggle changes no row' do
        PermissionForge.configure { |config| config.custom_permission 'reports.sales_dashboard.view' }
        params = { pf: { custom_permissions: { 'reports.sales_dashboard.view' => '1' } } }
        refuse(:create)
        before = rows

        patch pf("#{instance_exec(&SET)}/apply"), params: params

        assert_equal I18n.t('permission_forge.flash.change_not_authorized'), flash[:alert]
        assert_equal before, rows
        row = @set.custom_permissions.create!(key: 'reports.sales_dashboard.view')
        refuse(:toggle)
        patch pf("#{instance_exec(&SET)}/apply"), params: { pf: { custom_permissions: { 'reports.sales_dashboard.view' => '0' } } }
        assert row.reload.is_active
      end

      test 'an orphan custom permission row removed in the set editor asks :destroy of the stored row; a refusal keeps it' do
        PermissionForge.configure { |config| config.custom_permission 'reports.retired.view' }
        row = @set.custom_permissions.create!(key: 'reports.retired.view')
        PermissionForge.reset_custom_permissions!
        params = { pf: { remove_custom_permissions: { 'reports.retired.view' => '1' } } }
        refuse(:destroy)

        patch pf("#{instance_exec(&SET)}/apply"), params: params

        assert_equal I18n.t('permission_forge.flash.change_not_authorized'), flash[:alert]
        assert PermissionForge::PermissionSetCustomPermission.exists?(row.id)
        @calls.clear
        allow_all
        patch pf("#{instance_exec(&SET)}/apply"), params: params
        assert_requests [[:update, @set], [:destroy, row]]
        assert @calls.last.last.frozen?, 'the stored row, read again and frozen'
        assert_not PermissionForge::PermissionSetCustomPermission.exists?(row.id)
      end

      test 'a create hands the hook a frozen copy of the posted record' do
        allow_all
        post pf("#{instance_exec(&SET)}/resources/Customer/actions"),
             params: { resource_action: { name: 'Archive Now', is_permitted: '1', is_active: '1' } }

        record = @calls.first.last
        assert_equal ['archive_now', true, @resource.id], [record.name, record.is_permitted, record.resource_id]
        assert record.readonly?
        assert_raises(FrozenError) { record.name = 'widened' }
      end

      test 'Sync fields removing the rows of columns that are gone asks :destroy of each' do
        gone = create_resource_field(resource: @resource, name: 'fax_number')
        allow_all

        post pf("#{instance_exec(&RES)}/sync"), params: { op: 'remove_missing' }

        assert_requests [[:generate_fields, @resource], [:destroy, gone]]
      end

      test 'Sync fields with nothing to remove still asks :generate_fields first' do
        refuse_all

        post pf("#{instance_exec(&RES)}/sync"), params: { op: 'remove_missing' }

        assert_equal [:generate_fields], @calls.map(&:first)
        assert_equal I18n.t('permission_forge.flash.change_not_authorized'), flash[:alert]
      end

      test 'a new set in a group asks :create of a set in that group, then :add_set of the same group' do
        allow_all

        post pf('/permission_sets'), params: { name: 'Grouped new', type: 'granting', permission_set_group_id: " #{@group.id} " }

        assert_requests [[:create, PermissionForge::PermissionSet], [:add_set, @group]]
        assert_equal @group.id, @calls.first.last.permission_set_group_id
        assert_equal @group.id, PermissionForge::PermissionSet.find_by!(name: 'Grouped new').permission_set_group_id
      end

      test 'a group value that is not a group id is refused with 422 and asks no :add_set' do
        allow_all

        ["#{@group.id}abc", '0', '99999999'].each do |value|
          @calls.clear
          post pf('/permission_sets'), params: { name: "Odd #{value}", type: 'granting', permission_set_group_id: value }

          assert_response :unprocessable_entity
          assert_equal [:create], @calls.map(&:first), value
          assert_nil @calls.first.last.permission_set_group_id
          assert_not PermissionForge::PermissionSet.exists?(name: "Odd #{value}")
        end
      end

      # Every create in the screens hands the hook a frozen copy of the very
      # record it then saves: the asked attributes are the saved row's, all of
      # them but the ones the save itself assigns.
      SAVE_ASSIGNED = %w[id uuid created_at updated_at created_by_id updated_by_id].freeze

      CREATES = {
        'a set' => [-> { pf('/permission_sets') }, -> { { name: 'Plain', type: 'muting' } },
                    -> { PermissionForge::PermissionSet.find_by!(name: 'Plain') }],
        'a set in a group, started from another' => [
          -> { pf('/permission_sets') },
          -> { { name: 'Started', type: 'granting', permission_set_group_id: @group.id, start_from_granting: @set.id } },
          -> { PermissionForge::PermissionSet.find_by!(name: 'Started') }
        ],
        'a group' => [-> { pf('/groups') }, -> { { name: 'Fresh' } }, -> { PermissionForge::PermissionSetGroup.find_by!(name: 'Fresh') }],
        'a Resource' => [-> { pf("#{instance_exec(&SET)}/resources") }, -> { { model_name: 'Supplier', preset: 'full' } },
                         -> { @set.resources.find_by!(name: 'Supplier') }],
        'an action' => [-> { pf("#{instance_exec(&RES)}/actions") },
                        -> { { resource_action: { name: 'Archive All', label: 'Archive', description: 'D', is_permitted: '1', is_active: '0' } } },
                        -> { @resource.resource_actions.find_by!(name: 'archive_all') }],
        'a rule' => [-> { pf("#{instance_exec(&RES)}/rules") },
                     -> { { rule: { name: 'Mine', field_name: 'name', operator: 'equal', value: 'x', failure_message: 'No' } } },
                     -> { @resource.permission_set_rules.find_by!(name: 'Mine') }],
        'a field row from the drawer' => [
          -> { pf("#{instance_exec(&RES)}/fields/domain") },
          -> { { field: { level: 'masked', mask_strategy: 'last4', label: 'Shown label', description: 'D' } } },
          -> { @resource.resource_fields.find_by!(name: 'domain') }
        ],
        'a field row from Apply recommendation' => [
          -> { @email.delete && pf("#{instance_exec(&RES)}/fields/email/apply_recommendation") }, -> { {} },
          -> { @resource.resource_fields.find_by!(name: 'email') }
        ]
      }.freeze

      CREATES.each do |name, (path, params, saved)|
        test "#{name}: the hook is asked about exactly the record the create saves" do
          allow_all

          verb = name.start_with?('a field row from the drawer') ? :patch : :post
          public_send(verb, instance_exec(&path), params: instance_exec(&params))

          action, asked = @calls.first
          row = instance_exec(&saved)
          assert_equal :create, action
          assert asked.frozen? && asked.readonly?
          assert_equal row.attributes.except(*SAVE_ASSIGNED), asked.attributes.except(*SAVE_ASSIGNED)
        end
      end

      test 'a new Resource names its Permission Set: the hook can tell whose set it joins' do
        holder = PermissionForge::PermissionSetUser.where(permission_set: @set).pick(:user_id)
        PermissionForge.configuration.admin_change_authorization = lambda { |_controller, _action, record|
          set = record.respond_to?(:permission_set) ? record.permission_set : record
          @calls << record
          !(set.is_a?(PermissionForge::PermissionSet) && set.persisted? && set.permission_set_users.exists?(user_id: holder))
        }

        post pf("#{instance_exec(&SET)}/resources"), params: { model_name: 'Supplier', preset: 'full' }

        assert_equal @set.id, @calls.first.permission_set_id
        assert_not @set.resources.exists?(name: 'Supplier')
        assert_equal I18n.t('permission_forge.flash.change_not_authorized'), flash[:alert]
      end

      test 'a model posted by any name but its own is refused with the form again, and nothing is saved' do
        allow_all

        post pf("#{instance_exec(&SET)}/resources"), params: { model_name: '::Supplier', preset: 'full' }

        assert_response :unprocessable_entity
        assert_not @set.resources.exists?(name: 'Supplier')
      end

      # A hook that writes to what it receives (and to what it loads from it)
      # changes nothing a clone copies: the copy is the stored source.
      WIDEN = lambda do |record|
        sets = record.is_a?(PermissionForge::PermissionSetGroup) ? record.permission_sets.to_a : [record]
        sets.each do |set|
          set.resources.each do |resource|
            resource.delete_access = true
            resource.resource_fields.each { |field| field.assign_attributes(edit_access: true, mask_access: false) }
          end
        end
      rescue FrozenError
        nil
      end

      def mutating_clone_hook
        calls = @calls
        PermissionForge.configuration.admin_change_authorization = lambda { |_controller, action, record|
          calls << [action, record]
          WIDEN.call(record) if action == :clone
          true
        }
      end

      def copied_contents(set)
        set.resources.order(:name).map do |resource|
          [resource.name, resource.delete_access,
           resource.resource_fields.order(:name).map { |f| [f.name, f.read_access, f.edit_access, f.mask_access, f.mask_strategy] }]
        end
      end

      {
        'a new set started from another' => lambda {
          post pf('/permission_sets'), params: { name: 'From', type: 'granting', start_from_granting: @source.id }
        },
        'a set duplicate' => -> { post pf("/permission_sets/#{@source.id}/duplicate") },
        'a group duplicate' => -> { post pf("/groups/#{@group.id}/duplicate") }
      }.each do |name, request|
        test "#{name}: a hook that changes the source it receives changes nothing in the copy" do
          @source = @grouped
          resource = create_resource(permission_set: @source, name: 'Customer', read_access: true)
          create_resource_field(resource: resource, name: 'email', read_access: true, mask_access: true, mask_strategy: 'email')
          expected = copied_contents(@source)
          mutating_clone_hook
          before = PermissionForge::PermissionSet.pluck(:id)

          instance_exec(&request)

          assert_includes @calls.map(&:first), :clone
          copy = PermissionForge::PermissionSet.where.not(id: before).sole
          assert_equal expected, copied_contents(copy)
          assert_equal expected, copied_contents(@source.reload), 'the source is untouched'
        end
      end

      test 'the hook gets a stored record read again, read-only: writing to it cannot reach the save' do
        PermissionForge.configuration.admin_change_authorization = lambda { |_controller, _action, record|
          record.name = 'Widened' unless record.frozen?
          record.resources.each { |r| r.delete_access = true }
          @calls << record
          true
        }

        patch pf("#{instance_exec(&SET)}/apply"), params: { pf: { set: { description: 'New words' } } }

        assert @calls.first.frozen? && @calls.first.readonly?
        assert_equal ['Sales rep', 'New words', false], [@set.reload.name, @set.description, @resource.reload.delete_access]
      end

      test 'a truthy answer lets the change through, and the controller is passed' do
        seen = nil
        PermissionForge.configuration.admin_change_authorization = lambda { |controller, action, _record|
          seen = [controller.class, action]
          :yes
        }

        patch pf("#{instance_exec(&SET)}/switch_mode")

        assert @set.reload.is_muting
        assert_equal [PermissionForge::PermissionSetsController, :switch_mode], seen
      end

      test 'without the hook every change goes through as before' do
        assert_nil PermissionForge.configuration.admin_change_authorization

        patch pf("#{instance_exec(&SET)}/switch_mode")
        delete pf("/groups/#{@group.id}/remove_set"), params: { permission_set_id: @grouped.id }

        assert @set.reload.is_muting
        assert_nil @grouped.reload.permission_set_group_id
      end

      test 'without the hook nothing is built or queried to ask it' do
        controller = PermissionForge::PermissionSetsController.new
        controller.define_singleton_method(:pf_change_requests) { |_| raise 'asked without a hook' }
        results = nil
        queries = []
        counter = ->(*, payload) { queries << payload[:sql] unless payload[:name] == 'SCHEMA' }
        change_set = PermissionForge::Admin::ChangeSet.new(permission_set: @set,
                                                           params: { set: { is_active: '0', permission_set_group_id: @group.id } })

        ActiveSupport::Notifications.subscribed(counter, 'sql.active_record') do
          results = [
            controller.send(:pf_authorize_change!),
            controller.send(:pf_change_set_requests, change_set),
            controller.send(:pf_set_update_requests, @set, { 'is_muting' => true, 'permission_set_group_id' => @group.id }),
            controller.send(:pf_toggle_requests, @set, { 'is_active' => false }),
            controller.send(:pf_group_move_requests, nil, @group.id),
            controller.send(:pf_copy_group_requests, @grouped),
            controller.send(:pf_group_clone_requests, @group)
          ]
        end

        assert_equal [nil, [], [], [], [], [], []], results
        assert_empty queries
      end

      # The hook's views of a batch of stored records are read one query per
      # class, not one per record.
      test 'a set-editor apply switching 20 field rows off asks the hook at a constant query cost' do
        no_hook = apply_switching_off(toggle_set('Without hook'))
        allow_all
        with_hook = apply_switching_off(toggle_set('With hook'))

        assert_equal 21, @calls.size, ':update of the set, then :toggle of each row'
        # +1 query per distinct class read for the hook (PermissionSet,
        # ResourceField), +3 for the request's own change-set copy.
        assert_operator with_hook, :<=, no_hook + 2 + 3, "#{no_hook} queries without the hook, #{with_hook} with it"
      end

      test 'a raising hook raises and nothing changes' do
        PermissionForge.configuration.admin_change_authorization = ->(*) { raise ArgumentError, 'policy down' }
        before = rows

        assert_raises(ArgumentError) { patch pf("#{instance_exec(&SET)}/switch_mode") }
        assert_equal before, rows
      end

      test 'a lock refuses first; the hook is not asked for a locked set' do
        refuse_all
        @set.update!(is_editable: false)

        patch pf("#{instance_exec(&SET)}/switch_mode")

        assert_empty @calls
        assert_audit_event('admin.lock_refused', permission_set_id: @set.id)
      end

      test 'an assignment never asks the change hook' do
        refuse_all
        post pf('/assignments'), params: { user_id: @bo.id, set_ids: [@set.id], expiry: 'never' }

        assert_empty @calls
        assert PermissionForge::PermissionSetUser.exists?(user_id: @bo.id, permission_set_id: @set.id)
      end

      test 'pf_authorize_changes refuses an action outside ACTIONS' do
        error = assert_raises(ArgumentError) do
          Class.new(PermissionForge::ApplicationController) { pf_authorize_changes update: :widen }
        end
        assert_match(/widen/, error.message)
      end

      private

      def refuse_all = refuse(*PermissionForge::ChangeAuthorization::ACTIONS)

      def allow_all = refuse

      # Records every question; answers no to the actions listed.
      def refuse(*refused)
        calls = @calls
        PermissionForge.configuration.admin_change_authorization = lambda { |_controller, action, record|
          calls << [action, record]
          !refused.include?(action)
        }
      end

      # Each asked [action, record] matches: a Class stands for a new
      # (unsaved, read-only) record of that class.
      def assert_requests(expected)
        assert_equal expected.map(&:first), @calls.map(&:first)
        expected.zip(@calls).each do |(_, want), (_, got)|
          if want.is_a?(Class)
            assert_instance_of want, got
            assert got.new_record? && got.readonly?, 'a create hands over a read-only copy of the new record'
          else
            assert_equal [want.class, want.id], [got.class, got.id]
          end
        end
      end

      def toggle_set(name)
        set = create_permission_set(name: name)
        resource = create_resource(permission_set: set, name: 'Customer', read_access: true)
        fields = Array.new(20) { |i| create_resource_field(resource: resource, name: "column_#{i}", read_access: true) }
        [set, fields]
      end

      # The queries of the request alone.
      def apply_switching_off((set, fields))
        params = { pf: { fields: fields.to_h { |f| [f.id, { is_active: '0' }] } } }
        count = count_queries { patch pf("/permission_sets/#{set.id}/apply"), params: params }

        assert_equal [false], fields.map { |f| f.reload.is_active }.uniq
        count
      end

      def count_queries(&)
        count = 0
        counter = ->(*, payload) { count += 1 unless payload[:name] == 'SCHEMA' || payload[:cached] }
        ActiveSupport::Notifications.subscribed(counter, 'sql.active_record', &)
        count
      end

      def rows
        MODELS.to_h do |name|
          [name, "PermissionForge::#{name}".constantize.unscoped.order(:id).map(&:attributes)]
        end
      end
    end
  end
end
