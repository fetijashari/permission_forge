# frozen_string_literal: true

require_relative 'benchmark_helper'

include BenchmarkHelpers

puts "\nPermissionForge Benchmark: PermissionHashBuilder (Cache Rebuild)"
puts "Ruby #{RUBY_VERSION} | Rails #{Rails.version}\n"

def setup_scenario(resource_count, fields_per_resource)
  ActiveRecord::Base.transaction do
    PermissionForge::PermissionSetCustomPermission.delete_all
    PermissionForge::ResourceField.delete_all
    PermissionForge::Resource.delete_all
    PermissionForge::PermissionSetUser.delete_all
    PermissionForge::PermissionSet.delete_all
    User.delete_all
  end

  user = User.create!(
    uuid: SecureRandom.uuid,
    name: 'Rebuild User',
    email: "rebuild_#{SecureRandom.hex(4)}@example.com",
    deactivated: false
  )

  permission_set = PermissionForge::PermissionSet.create!(
    uuid: SecureRandom.uuid,
    name: 'Rebuild Set',
    is_active: true,
    is_editable: true
  )

  PermissionForge::PermissionSetUser.create!(
    uuid: SecureRandom.uuid,
    user: user,
    permission_set: permission_set
  )

  resource_names = %w[Customer Supplier Article Quote OrderEntry Inquiry SalesOrder Project RFQ Contact]

  resource_count.times do |r|
    resource = PermissionForge::Resource.create!(
      uuid: SecureRandom.uuid,
      name: resource_names[r] || "Resource#{r}",
      permission_set: permission_set,
      is_active: true,
      is_editable: true,
      read_access: true,
      create_access: true,
      edit_access: true,
      delete_access: true
    )

    all_names = BenchmarkHelpers::FIELD_TEMPLATES.merge(BenchmarkHelpers::EXTRA_FIELDS).keys
    fields_per_resource.times do |f|
      field_name = all_names[f] || "field_#{f}"
      PermissionForge::ResourceField.create!(
        uuid: SecureRandom.uuid,
        name: field_name.to_s,
        label: field_name.to_s.titleize,
        resource: resource,
        is_active: true,
        is_editable: true,
        read_access: true,
        edit_access: f.even?,
        mask_access: (f % 5).zero?,
        mask_strategy: %w[full email last4 first1_last4][f % 4]
      )
    end
  end

  Current.user = user
  [user, permission_set]
end

scenarios = [
  { resources: 1, fields: 5, iterations: 100, label: 'Small (1 resource, 5 fields)' },
  { resources: 3, fields: 15, iterations: 100, label: 'Medium (3 resources, 15 fields)' },
  { resources: 5, fields: 30, iterations: 50, label: 'Large (5 resources, 30 fields)' },
  { resources: 9, fields: 30, iterations: 20, label: 'XL (9 resources, 30 fields)' }
]

results = []

scenarios.each do |s|
  user, = setup_scenario(s[:resources], s[:fields])

  time = measure_without_gc do
    s[:iterations].times { user.regenerate_permissions }
  end

  results << { label: s[:label], time: time.real, count: s[:iterations] }
end

print_report('PermissionHashBuilder — Cache Rebuild Cost', results)

# Custom permissions: the Medium scenario with 0, 50 and 500 rows (90% on the
# granting set, 10% on one muting set the user also holds), against the same
# scenario with nothing declared (no query on the table at all).
CUSTOM_KEYS = Array.new(500) { |i| "bench.key#{i}.view" }.freeze

def custom_rows(granting, muting, count)
  PermissionForge::PermissionSetCustomPermission.delete_all
  muted = count / 10
  now = Time.current
  rows = Array.new(count - muted) { |i| [granting.id, CUSTOM_KEYS[i]] } + Array.new(muted) { |i| [muting.id, CUSTOM_KEYS[i]] }
  return if rows.empty?

  PermissionForge::PermissionSetCustomPermission.insert_all!(rows.map do |set_id, key|
    { uuid: SecureRandom.uuid, permission_set_id: set_id, key: key, is_active: true, created_at: now, updated_at: now }
  end)
end

user, granting = setup_scenario(3, 15)
muting = PermissionForge::PermissionSet.create!(uuid: SecureRandom.uuid, name: 'Muting Set', is_active: true, is_muting: true)
PermissionForge::PermissionSetUser.create!(uuid: SecureRandom.uuid, user: user, permission_set: muting)
custom_results = []
[[nil, 0], [500, 0], [500, 50], [500, 500]].each do |declared, count|
  PermissionForge.reset_custom_permissions!
  PermissionForge.configure { |config| CUSTOM_KEYS.first(declared).each { |key| config.custom_permission(key) } } if declared
  custom_rows(granting, muting, count)
  label = declared ? "Medium, #{count} custom permission rows" : 'Medium, nothing declared'
  time = measure_without_gc { 100.times { user.regenerate_permissions } }
  custom_results << { label: label, time: time.real, count: 100 }
end
PermissionForge.reset_custom_permissions!

print_report('PermissionHashBuilder — Custom Permissions', custom_results)

puts '  Note: Each rebuild queries the DB for permission_sets, resources, fields, actions, and rules.'
puts '  Production cost depends on association count and DB latency.'
puts
