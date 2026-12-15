# frozen_string_literal: true

require 'test_helper'
require 'open3'

module PermissionForge
  # Custom permissions, declaration only: `config.custom_permission` checks
  # the key at declaration time (boot) and `PermissionForge.custom_permissions`
  # reads a frozen registry, in declaration order.
  class CustomPermissionsTest < ActiveSupport::TestCase
    ROOT = File.expand_path('../..', __dir__)

    setup { @config = PermissionForge.configuration }

    def declare(key, **)
      @config.custom_permission(key, **)
    end

    def forget_translations
      %i[en sq mk].each { |locale| I18n.backend.store_translations(locale, permission_forge: { custom_permissions: nil }) }
    end

    def assert_refused(key, message = nil)
      error = assert_raises(PermissionForge::ConfigurationError, "#{key.inspect} must be refused") { declare(key) }
      assert_match(message, error.message) if message
      assert_not PermissionForge.custom_permissions.declared?(key.to_s), 'a refused key is not declared'
      error
    end

    # -- keys --------------------------------------------------------------

    test 'a dotted lower-case key is declared and returned as an entry' do
      entry = declare('reports.sales_dashboard.view', label: 'View sales dashboard', description: 'Opens it',
                                                      category: 'Reports')

      assert_equal 'reports.sales_dashboard.view', entry.key
      assert_equal 'View sales dashboard', entry.label
      assert_equal 'Opens it', entry.description
      assert_equal 'Reports', entry.category
      assert PermissionForge.custom_permissions.declared?('reports.sales_dashboard.view')
      assert_same entry, PermissionForge.custom_permissions.fetch('reports.sales_dashboard.view')
    end

    test 'two segments are enough, digits and underscores are allowed after the first letter' do
      %w[a.b reports.view2 billing_v2.invoice_export.run x1.y_2.z_3].each { |key| declare(key) }

      assert_equal %w[a.b reports.view2 billing_v2.invoice_export.run x1.y_2.z_3], PermissionForge.custom_permissions.keys
    end

    test 'a Symbol key is stored as its String' do
      declare(:'reports.view')

      assert PermissionForge.custom_permissions.declared?('reports.view')
      assert PermissionForge.custom_permissions.declared?(:'reports.view')
      assert_equal 'reports.view', PermissionForge.custom_permissions.fetch(:'reports.view').key
    end

    test 'a key of 100 characters is declared, one of 101 is refused' do
      hundred = "a.#{'b' * 98}"
      assert_equal 100, hundred.length
      declare(hundred)
      assert PermissionForge.custom_permissions.declared?(hundred)

      over = "a.#{'b' * 99}"
      assert_equal 101, over.length
      assert_refused(over, /at most 100 characters/)
    end

    test 'a single segment is refused: the namespace is required' do
      assert_refused('reports', /malformed/)
      assert_refused('dashboard_view')
    end

    test 'upper case, spaces, NUL bytes, newlines and other characters are refused' do
      ['Reports.view', 'reports.View', 'reports.sales dashboard', "reports.view\u0000", "reports.\u0000view",
       "reports.view\n", "reports.view\nadmin.all", 'reports-x.view', 'reports.view!', 'reports::view'].each do |key|
        assert_refused(key)
      end
    end

    test 'empty, leading, trailing and doubled dots are refused, and a segment must start with a letter' do
      ['', '.', 'reports.', '.reports', 'reports..view', '1reports.view', 'reports.2view', '_reports.view',
       'reports._view'].each { |key| assert_refused(key) }
    end

    test 'a key that is not a String or a Symbol is refused' do
      [nil, 42, ['reports.view'], { key: 'reports.view' }].each { |key| assert_refused(key) }
    end

    test 'a label, description or category that is not a String is refused at declaration' do
      { label: :view, description: 42, category: %w[Reports] }.each do |name, value|
        error = assert_raises(PermissionForge::ConfigurationError) { declare('reports.view', name => value) }
        assert_match(/#{name} must be a String or nil/, error.message)
      end
      assert_empty PermissionForge.custom_permissions
    end

    test 'a blank label, description or category is none' do
      entry = declare('reports.view', label: '  ', description: '', category: "\n")

      assert_equal 'reports.view', entry.label
      assert_nil entry.description
      assert_nil entry.category
      assert_nil entry.declared_label
    end

    test 'CustomPermissions.key? is the one format check' do
      assert CustomPermissions.key?('reports.view')
      assert CustomPermissions.key?(:'reports.view')
      assert_not CustomPermissions.key?('reports')
      assert_not CustomPermissions.key?(nil)
      assert_not CustomPermissions.key?("a.#{'b' * 99}")
    end

    # -- duplicates --------------------------------------------------------

    test 'a key declared twice is refused and the first declaration stays' do
      first = declare('reports.view', label: 'First')

      error = assert_raises(PermissionForge::ConfigurationError) { declare('reports.view', label: 'Second') }
      assert_match(/"reports.view" is declared twice/, error.message)
      assert_raises(PermissionForge::ConfigurationError) { declare(:'reports.view') }
      assert_same first, PermissionForge.custom_permissions.fetch('reports.view')
      assert_equal 1, PermissionForge.custom_permissions.size
    end

    test 'declarations accumulate across configure blocks, as an engine and the app each declare theirs' do
      PermissionForge.configure { |config| config.custom_permission 'engine_reports.export.run' }
      PermissionForge.configure { |config| config.custom_permission 'reports.view' }

      assert_equal %w[engine_reports.export.run reports.view], PermissionForge.custom_permissions.keys
      assert_raises(PermissionForge::ConfigurationError) do
        PermissionForge.configure { |config| config.custom_permission 'engine_reports.export.run' }
      end
    end

    # -- the registry ------------------------------------------------------

    test 'the registry and its entries are frozen and read-only' do
      declare('reports.view', label: 'View', category: 'Reports')
      registry = PermissionForge.custom_permissions
      entry = registry.fetch('reports.view')

      assert_predicate registry, :frozen?
      assert_predicate entry, :frozen?
      %i[key declared_label category].each { |name| assert_predicate entry.public_send(name), :frozen?, name }
      assert_predicate registry.by_category, :frozen?
      assert_predicate registry.by_category.fetch('Reports'), :frozen?
      assert_raises(FrozenError) { registry.instance_variable_set(:@entries, []) }
      assert_raises(NoMethodError) { registry.add(entry) }
      assert_raises(NoMethodError) { entry.public_send(:key=, 'x.y') }
      assert_raises(FrozenError) { entry.instance_variable_set(:@key, 'x.y') }
      registry.to_a.clear
      assert_equal 1, registry.size, 'to_a hands out a copy'
    end

    test 'a declaration gives a new registry; one read before it does not change' do
      before = PermissionForge.custom_permissions
      declare('reports.view')

      assert_empty before
      assert_not_same before, PermissionForge.custom_permissions
      assert_equal %w[reports.view], PermissionForge.custom_permissions.keys
    end

    test 'each and to_a follow declaration order' do
      %w[zeta.view alpha.view mid.view].each { |key| declare(key) }
      registry = PermissionForge.custom_permissions

      assert_equal %w[zeta.view alpha.view mid.view], registry.to_a.map(&:key)
      assert_equal %w[zeta.view alpha.view mid.view], registry.each.map(&:key)
      assert_equal 3, registry.each.size
      assert_same(registry, registry.each { |_entry| nil })
    end

    test 'by_category groups in the order each category was first declared, nil for none' do
      declare('reports.sales.view', category: 'Reports')
      declare('exports.csv.run')
      declare('admin.audit.view', category: 'Admin')
      declare('reports.stock.view', category: 'Reports')

      groups = PermissionForge.custom_permissions.by_category
      assert_equal ['Reports', nil, 'Admin'], groups.keys
      assert_equal %w[reports.sales.view reports.stock.view], groups.fetch('Reports').map(&:key)
      assert_equal %w[exports.csv.run], groups.fetch(nil).map(&:key)
    end

    test 'fetch of a key nobody declared raises UnknownCustomPermissionError, an ArgumentError' do
      declare('reports.view')

      ['reports.edit', 'reports', nil, 42].each do |key|
        error = assert_raises(PermissionForge::UnknownCustomPermissionError) { PermissionForge.custom_permissions.fetch(key) }
        assert_kind_of ArgumentError, error
        assert_equal key.to_s, error.key
        assert_match(/config\.custom_permission/, error.message)
        assert_not PermissionForge.custom_permissions.declared?(key)
      end
    end

    test 'nothing is declared by default' do
      registry = Configuration.new.custom_permission_registry

      assert_empty registry
      assert_equal 0, registry.size
      assert_equal({}, registry.by_category)
      assert_same CustomPermissions::Registry::EMPTY, registry
    end

    # -- labels ------------------------------------------------------------

    test "the host's translation wins over the declared label and description, per locale" do
      entry = declare('reports.sales_dashboard.view', label: 'View sales dashboard', description: 'Declared')
      I18n.backend.store_translations(
        :sq, permission_forge: { custom_permissions: { reports: { sales_dashboard: { view: { label: 'Shiko panelin e shitjeve',
                                                                                             description: 'Përshkrimi' } } } } }
      )

      I18n.with_locale(:sq) do
        assert_equal 'Shiko panelin e shitjeve', entry.label
        assert_equal 'Përshkrimi', entry.description
      end
      assert_equal 'View sales dashboard', entry.label, 'no English translation: the declared label'
      assert_equal 'Shiko panelin e shitjeve', entry.label(locale: :sq)
      assert_equal 'View sales dashboard', entry.declared_label
      assert_equal 'Declared', entry.declared_description
    ensure
      forget_translations
    end

    test 'without a translation or a declared label the label is the key, and the description nil' do
      entry = declare('reports.view')

      I18n.with_locale(:mk) do
        assert_equal 'reports.view', entry.label
        assert_nil entry.description
      end
    end

    test 'a blank translation, or one that names a subtree, is no translation' do
      outer = declare('reports.view', label: 'Outer')
      declare('reports.view.label', label: 'Inner')
      I18n.backend.store_translations(:en, permission_forge: { custom_permissions: { reports: { view: { label: { label: 'Inner, translated' } } } } })
      I18n.backend.store_translations(:mk, permission_forge: { custom_permissions: { reports: { view: { label: '  ' } } } })

      assert_equal 'Outer', outer.label, 'the key of another permission is no label'
      assert_equal 'Inner, translated', PermissionForge.custom_permissions.fetch('reports.view.label').label
      assert_equal 'Outer', outer.label(locale: :mk)
    ensure
      forget_translations
    end

    test 'a missing translation never raises, whatever the missing-translation handler' do
      entry = declare('reports.view', label: 'View')
      original = I18n.exception_handler
      I18n.exception_handler = ->(exception, *) { raise exception.to_exception }

      assert_equal 'View', entry.label
      assert_nil entry.description
    ensure
      I18n.exception_handler = original
    end

    # -- reset -------------------------------------------------------------

    test 'PermissionForge.reset! forgets every declaration' do
      declare('reports.view')
      PermissionForge.reset!

      assert_empty PermissionForge.custom_permissions
    end

    # The suite's configuration snapshot puts the empty registry back after
    # every test: these two declare the same key and both pass, in any order.
    2.times do |round|
      test "a declaration does not reach the next test (#{round + 1})" do
        assert_empty PermissionForge.custom_permissions
        declare('reports.reset_check.view')
      end
    end

    # -- the strategy option -----------------------------------------------

    test 'unknown_custom_permission_strategy is :raise by default, takes :deny and refuses anything else' do
      assert_equal :raise, Configuration.new.unknown_custom_permission_strategy
      @config.unknown_custom_permission_strategy = 'deny'
      assert_equal :deny, @config.unknown_custom_permission_strategy

      error = assert_raises(PermissionForge::ConfigurationError) { @config.unknown_custom_permission_strategy = :allow }
      assert_match(/unknown_custom_permission_strategy must be one of :raise, :deny/, error.message)
      assert_raises(PermissionForge::ConfigurationError) { @config.unknown_custom_permission_strategy = nil }
    end

    test 'neither value of unknown_custom_permission_strategy fails open, so no preset decides it' do
      assert_not_includes Configuration::Presets::OPTIONS, :unknown_custom_permission_strategy
      assert_not_includes Configuration::Presets::OPT_IN, :unknown_custom_permission_strategy
      @config.preset = :strict
      assert_equal :raise, @config.unknown_custom_permission_strategy
    end

    # -- autoload safety ---------------------------------------------------

    test 'declaring and reading need no model: the gem alone, outside a Rails application' do
      script = <<~RUBY
        require 'permission_forge'
        PermissionForge.configure do |config|
          config.custom_permission 'reports.sales_dashboard.view', label: 'View', category: 'Reports'
        end
        registry = PermissionForge.custom_permissions
        loaded = PermissionForge::MODEL_NAMES.select { |name| PermissionForge.const_defined?(name, false) }
        print [registry.declared?('reports.sales_dashboard.view'), registry.fetch('reports.sales_dashboard.view').label,
               loaded, defined?(Rails.application) ? 'app' : 'no app'].inspect
      RUBY
      stdout, stderr, status = Open3.capture3(RbConfig.ruby, '-I', File.join(ROOT, 'lib'), '-e', script, chdir: ROOT)

      assert status.success?, stderr
      assert_equal '[true, "View", [], "no app"]', stdout
    end

    test 'the registry code names no model constant' do
      sources = %w[lib/permission_forge/custom_permissions.rb lib/permission_forge/configuration/custom_permission_settings.rb]
                .map { |path| File.read(File.join(ROOT, path)) }.join("\n")

      PermissionForge::MODEL_NAMES.each { |name| assert_no_match(/\b#{name}\b/, sources, name) }
    end
  end
end
