# frozen_string_literal: true

require 'test_helper'
require 'open3'
require 'yaml'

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

    test 'a key declared again with other arguments is refused and the first declaration stays' do
      first = declare('reports.view', label: 'First')

      error = assert_raises(PermissionForge::ConfigurationError) { declare('reports.view', label: 'Second') }
      assert_match(/"reports.view" is declared twice/, error.message)
      assert_raises(PermissionForge::ConfigurationError) { declare(:'reports.view') }
      assert_raises(PermissionForge::ConfigurationError) { declare('reports.view', label: 'First', category: 'Reports') }
      assert_same first, PermissionForge.custom_permissions.fetch('reports.view')
      assert_equal 1, PermissionForge.custom_permissions.size
    end

    test 'an identical declaration is no change, as a to_prepare block that runs again' do
      first = declare('reports.view', label: 'View', description: 'Opens it', category: 'Reports')
      registry = PermissionForge.custom_permissions

      again = declare(:'reports.view', label: +'View', description: 'Opens it', category: 'Reports')
      assert_same first, again, 'the entry already declared'
      assert_same registry, PermissionForge.custom_permissions, 'the registry is not replaced'
      assert_equal 1, PermissionForge.custom_permissions.size
    end

    test 'concurrent declarations of different keys are all kept' do
      threads = Array.new(8) { |index| Thread.new { 25.times { |n| declare("thread#{index}.key#{n}") } } }
      threads.each(&:join)

      assert_equal 200, PermissionForge.custom_permissions.size
    end

    test 'declarations accumulate across configure blocks, as an engine and the app each declare theirs' do
      PermissionForge.configure { |config| config.custom_permission 'engine_reports.export.run' }
      PermissionForge.configure { |config| config.custom_permission 'reports.view' }

      assert_equal %w[engine_reports.export.run reports.view], PermissionForge.custom_permissions.keys
      assert_raises(PermissionForge::ConfigurationError) do
        PermissionForge.configure { |config| config.custom_permission 'engine_reports.export.run', label: 'Other' }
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
      assert_raises(NoMethodError) { CustomPermissions::Registry.new([entry]) }
      assert_raises(NoMethodError) { entry.with(key: 'x.y') }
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
      registry = PermissionForge.custom_permissions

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
      I18n.backend.store_translations(:en, permission_forge: { custom_permissions: { reports: { view: { label: { other: 'Nested' } } } } })
      I18n.backend.store_translations(:mk, permission_forge: { custom_permissions: { reports: { view: { label: '  ' } } } })

      assert_equal 'Outer', outer.label, 'a subtree is no label'
      assert_equal 'Outer', outer.label(locale: :mk)
    ensure
      forget_translations
    end

    test 'a label or description segment after the first is refused: it would take another key\'s translation' do
      %w[reports.view.label reports.view.description reports.label reports.label.view a.description.b].each do |key|
        assert_refused(key, /no label or description segment after the first/)
      end
      %w[label.view description.view reports.labels reports.view_label reports.description_text].each do |key|
        declare(key)
        assert PermissionForge.custom_permissions.declared?(key), key
      end
      declare('reports.view')
      declare('reports.view.export')
      assert PermissionForge.custom_permissions.declared?('reports.view.export'), 'a dotted prefix of another key is allowed'
    end

    test 'a translated label is a plain frozen String' do
      entry = declare('reports.view')
      I18n.backend.store_translations(:en, permission_forge: { custom_permissions: { reports: { view: { label: 'View', description: 'D' } } } })

      [entry.label, entry.description].each do |text|
        assert_predicate text, :frozen?
        assert_equal String, text.class
      end
    ensure
      forget_translations
    end

    test 'an html_safe label, description or category comes back a plain String, never html_safe' do
      safe = ->(text) { ActiveSupport::SafeBuffer.new(text) }
      entry = declare('reports.view', label: safe.call('<b>View</b>'), description: safe.call('Opens'), category: safe.call('Reports'))

      [entry.label, entry.description, entry.category, entry.declared_label].each do |text|
        assert_equal String, text.class
        assert_not text.html_safe?
        assert_predicate text, :frozen?
      end
      assert_equal '<b>View</b>', entry.label
      I18n.backend.store_translations(:en, permission_forge: { custom_permissions: { reports: { view: { label: safe.call('<i>T</i>') } } } })
      assert_equal String, entry.label.class
      assert_not entry.label.html_safe?
    ensure
      forget_translations
    end

    test 'to_h answers the label and description as resolved for the locale' do
      entry = declare('reports.view', label: 'View', description: 'Opens it', category: 'Reports')
      I18n.backend.store_translations(:sq, permission_forge: { custom_permissions: { reports: { view: { label: 'Shiko' } } } })

      assert_equal({ key: 'reports.view', label: 'View', description: 'Opens it', category: 'Reports' }, entry.to_h)
      assert_equal({ key: 'reports.view', label: 'Shiko', description: 'Opens it', category: 'Reports' }, entry.to_h(locale: :sq))
    ensure
      forget_translations
    end

    test 'every way to build an entry checks its arguments' do
      assert_raises(PermissionForge::ConfigurationError) { CustomPermissions::Entry.new(key: 'reports') }
      assert_raises(PermissionForge::ConfigurationError) { CustomPermissions::Entry.new(key: 'reports.view', label: 1) }
      assert_raises(ArgumentError) { CustomPermissions::Entry.new(key: 'reports.view', colour: 'red') }
      assert_raises(ArgumentError) { CustomPermissions::Entry.new }
      assert_equal 'reports.view', CustomPermissions::Entry.new(key: :'reports.view').key
      assert_not CustomPermissions::Entry.respond_to?(:declare)
    end

    test 'a registry refuses an unbuilt, subclassed or non-Entry element' do
      entry = CustomPermissions::Entry.new(key: 'reports.view')
      impostor = Class.new(CustomPermissions::Entry) { def key = 'admin.everything' }.new(key: 'reports.view')
      build = ->(entries) { CustomPermissions::Registry.__send__(:new, entries) }

      [CustomPermissions::Entry.allocate, impostor, BasicObject.new, 'reports.view'].each do |bad|
        error = assert_raises(ArgumentError) { build.call([entry, bad]) }
        assert_match(/Entry objects only/, error.message)
      end
      assert_equal %w[reports.view], build.call([entry]).keys
    end

    test 'a registry refuses a forged entry: allocate, instance variables and freeze' do
      build = ->(entries) { CustomPermissions::Registry.__send__(:new, entries) }
      forge = lambda do |**ivars|
        CustomPermissions::Entry.allocate.tap do |entry|
          ivars.each { |name, value| entry.instance_variable_set(:"@#{name}", value) }
        end.freeze
      end

      [forge.call(key: 'Admin.ALL'),
       forge.call(key: +'reports.view'),
       forge.call(key: 'reports.view', declared_label: +'Mutable'),
       forge.call(key: 'reports.view', declared_label: '  '),
       forge.call(key: 'reports.view', category: :reports),
       forge.call(key: 'reports.view.label'),
       forge.call(key: Class.new(String).new('reports.view').freeze)].each do |forged|
        assert_raises(ArgumentError, forged.key.inspect) { build.call([forged]) }
      end
      assert_equal %w[reports.view], build.call([forge.call(key: 'reports.view', declared_label: 'View')]).keys,
                   'what the constructor would store is accepted'
    end

    test 'a registry refuses an entry loaded from YAML and frozen' do
      build = ->(entries) { CustomPermissions::Registry.__send__(:new, entries) }
      %w[Admin.ALL reports.view].each do |key|
        loaded = YAML.unsafe_load("--- !ruby/object:PermissionForge::CustomPermissions::Entry\nkey: #{key}\n").freeze

        assert_instance_of CustomPermissions::Entry, loaded
        assert_raises(ArgumentError, key) { build.call([loaded]) }
      end
    end

    test 'a String subclass with a hostile to_s or inspect never makes a check raise' do
      hostile = Class.new(String) do
        def to_s = raise('to_s')
        def inspect = raise('inspect')
      end
      declare('reports.view')

      assert CustomPermissions.key?(hostile.new('reports.view'))
      assert PermissionForge.custom_permissions.declared?(hostile.new('reports.view'))
      assert_equal String, declare(hostile.new('reports.edit')).key.class
      error = assert_raises(PermissionForge::ConfigurationError) { declare(hostile.new('Bad')) }
      assert_includes error.message, '"Bad"'
    end

    test 'an error message names a value whose inspect raises by its class' do
      loud = Class.new { def inspect = raise('inspect') }
      stub_const = 'PfLoudValue'
      Object.const_set(stub_const, loud)

      error = assert_raises(PermissionForge::ConfigurationError) { declare(loud.new) }
      assert_includes error.message, '#<PfLoudValue>'
      assert_includes CustomPermissions.shown(Class.new { def inspect = raise('x') }.new), '#<anonymous>'
    ensure
      Object.__send__(:remove_const, stub_const) if Object.const_defined?(stub_const)
    end

    test 'an entry or a registry cannot be marshaled' do
      entry = declare('reports.view', category: 'Reports')

      [entry, PermissionForge.custom_permissions, CustomPermissions::Registry::EMPTY].each do |object|
        error = assert_raises(TypeError) { Marshal.dump(object) }
        assert_match(/cannot be marshaled/, error.message)
      end
    end

    test 'any object asked about answers, a BasicObject included' do
      declare('reports.view')
      object = BasicObject.new

      assert_not CustomPermissions.key?(object)
      assert_not PermissionForge.custom_permissions.declared?(object)
      error = assert_raises(PermissionForge::UnknownCustomPermissionError) { PermissionForge.custom_permissions.fetch(object) }
      assert_equal '', error.key
      assert_raises(PermissionForge::ConfigurationError) { declare(object) }
      assert_raises(PermissionForge::ConfigurationError) { declare('reports.edit', label: object) }
      assert_not_equal object, PermissionForge.custom_permissions.fetch('reports.view')
    end

    test 'a Symbol, a Proc or a reserved-key text in the locale is no translation and never raises' do
      entry = declare('reports.view', label: 'View', description: 'Opens it')
      original = I18n.exception_handler
      I18n.exception_handler = ->(exception, *) { raise exception.to_exception }
      I18n.backend.store_translations(:en, permission_forge: { custom_permissions: { reports: { view: {
                                        label: :'permission_forge.nowhere', description: ->(*) { :'also.nowhere' }
                                      } } } })
      I18n.backend.store_translations(:sq, permission_forge: { custom_permissions: { reports: { view: { label: 'Shiko %{scope}' } } } }) # rubocop:disable Style/FormatStringToken -- an I18n text

      assert_equal 'View', entry.label
      assert_equal 'Opens it', entry.description
      assert_equal 'View', entry.label(locale: :sq)
    ensure
      I18n.exception_handler = original
      forget_translations
    end

    test 'an error message quotes a non-String value once' do
      error = assert_raises(PermissionForge::ConfigurationError) { declare('reports.view', label: 42) }
      assert_includes error.message, 'got 42'
      error = assert_raises(PermissionForge::ConfigurationError) { declare(42) }
      assert_includes error.message, 'key 42 is malformed'
      error = assert_raises(PermissionForge::ConfigurationError) { declare(:Bad) }
      assert_includes error.message, 'key "Bad" is malformed'
    end

    test 'a registry holds Entry objects only' do
      error = assert_raises(ArgumentError) { CustomPermissions::Registry::EMPTY.with('reports.view') }
      assert_match(/Entry objects only/, error.message)
      assert_empty PermissionForge.custom_permissions
    end

    test 'key? answers false, never raises, for invalid or non-ASCII encodings' do
      [(+"reports.view\xFF").force_encoding('UTF-8'), 'reports.vïew', 'reports.view'.encode('UTF-16LE'),
       'reports.view'.encode('UTF-32BE'), (+"reports.\xE9").force_encoding('BINARY')].each do |key|
        assert_not CustomPermissions.key?(key), key.inspect
        assert_raises(PermissionForge::ConfigurationError) { declare(key) }
        assert_not PermissionForge.custom_permissions.declared?(key)
      end
      assert CustomPermissions.key?((+'reports.view').force_encoding('BINARY')), 'ASCII bytes in another encoding are a key'
    end

    test 'an error message quotes at most 120 characters of a key or value' do
      huge = "Reports.#{'x' * 10_000}"
      error = assert_raises(PermissionForge::ConfigurationError) { declare(huge) }
      assert_operator error.message.length, :<, 500
      assert_includes error.message, '…'

      error = assert_raises(PermissionForge::ConfigurationError) { declare('reports.view', label: ['y' * 10_000]) }
      assert_operator error.message.length, :<, 500

      error = assert_raises(PermissionForge::UnknownCustomPermissionError) { PermissionForge.custom_permissions.fetch("a.#{'z' * 10_000}") }
      assert_operator error.message.length, :<, 500
      assert_equal "a.#{'z' * 10_000}", error.key, 'the error keeps the whole key'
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

    test 'an unknown locale raises as I18n does' do
      entry = declare('reports.view', label: 'View')

      assert_raises(I18n::InvalidLocale) { entry.label(locale: :zz) }
    end

    test 'PermissionForge.reset! keeps the declarations; reset_custom_permissions! forgets them' do
      declare('reports.view')
      PermissionForge.reset!
      assert PermissionForge.custom_permissions.declared?('reports.view'), 'declarations are code, not settings'

      PermissionForge.reset_custom_permissions!
      assert_empty PermissionForge.custom_permissions
      assert_same CustomPermissions::Registry::EMPTY, PermissionForge.custom_permissions
    end

    # test_helper forgets the declarations before every test: these two
    # declare the same key and both pass, in any order.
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
