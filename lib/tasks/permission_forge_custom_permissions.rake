# frozen_string_literal: true

namespace :permission_forge do
  namespace :custom_permissions do
    # Services::OrphanCustomPermissionPurger. Prints the result the
    # cleanup.orphan_custom_permissions event records (RakeOutput), then the
    # rows one by one.
    desc 'Remove the custom permission rows whose key nobody declares any more. A dry run that lists them unless ' \
         'DRY_RUN=false (or 0, no). With nothing declared a real run is refused unless FORCE=true. ' \
         'ACTOR= names who ran it, REASON= why.'
    task purge_orphans: :environment do
      task_name = 'permission_forge:custom_permissions:purge_orphans'
      dry_run = PermissionForge::RakeDryRun.dry_run?(ENV.fetch('DRY_RUN', nil), default: true)
      force = ENV.fetch('FORCE', nil).to_s.strip.casecmp?('true')
      purge = -> { PermissionForge::Services::OrphanCustomPermissionPurger.call(dry_run: dry_run, force: force) }
      result = begin
        # a dry run changes nothing and writes no event, so it needs no actor
        dry_run ? purge.call : PermissionForge::RakeAudit.changing(task_name, &purge)
      rescue PermissionForge::ConfigurationError => e
        warn "Refused: #{e.message}. Run with FORCE=true if every key was retired."
        PermissionForge::RakeAudit.log(task_name, "refused: #{e.message}")
        exit 1
      end
      PermissionForge::RakeAudit.log(task_name, "dry_run=#{dry_run}: #{result.except(:rows).to_json}")

      if result[:table] == false
        puts 'The custom permissions table is missing (run the upgrade migration): nothing to remove.'
      elsif result[:rows].empty?
        puts 'No custom permission rows with a key nobody declares.'
      else
        count = result[:custom_permissions_removed]
        title = dry_run ? "Dry run — would remove #{count} custom permission row(s):" : "Removed #{count} custom permission row(s):"
        PermissionForge::RakeOutput.report(title, result.except(:rows))
        result[:rows].each do |row|
          puts "  - #{row[:key]} in #{row[:permission_set] || '(set not found)'} (#{row[:is_active] ? 'on' : 'off'})"
        end
        puts "\nRun with DRY_RUN=false to remove them." if dry_run
      end
    end
  end
end
