# Imports the history of an external inbox into a Chatwoot inbox. Nothing is sent to customers.
# Guide: docs/inbox-history-import.md
#
#   ACCOUNT_ID=2 INBOX_ID=10 BATCH=teste-1 FILE=tmp/export.json DRY_RUN=1 bundle exec rake inbox_history:import
#   ACCOUNT_ID=3 INBOX_ID=15 BATCH=uucab-3390-1 LIMIT=20 \
#     INBOX_HISTORY_API_URL=https://... INBOX_HISTORY_API_TOKEN=... bundle exec rake inbox_history:import
#   (without FILE the read-only API is used; the number asked is the one of the inbox)
#   ACCOUNT_ID=2 BATCH=teste-1 bundle exec rake inbox_history:rollback_plan
#   ACCOUNT_ID=2 BATCH=teste-1 CONFIRM=desfazer bundle exec rake inbox_history:rollback
namespace :inbox_history do # rubocop:disable Metrics/BlockLength
  desc 'Import the history of an external inbox (DRY_RUN=1 counts only)'
  task import: :environment do
    account = Account.find(ENV.fetch('ACCOUNT_ID'))
    inbox = account.inboxes.find(ENV.fetch('INBOX_ID'))
    source = if ENV['FILE'].present?
               InboxHistoryImport::Sources::JsonFile.new(ENV.fetch('FILE'))
             else
               InboxHistoryImport::Sources::Api.new(
                 base_url: ENV.fetch('INBOX_HISTORY_API_URL'), token: ENV.fetch('INBOX_HISTORY_API_TOKEN'),
                 phone_number: inbox.channel.try(:phone_number), since: ENV['SINCE'].presence
               )
             end
    importer = InboxHistoryImport::Importer.new(
      account: account, inbox: inbox, source: source, batch: ENV.fetch('BATCH'),
      dry_run: ActiveModel::Type::Boolean.new.cast(ENV.fetch('DRY_RUN', 'false')),
      limit: ENV['LIMIT'].presence, open_as: ENV.fetch('OPEN_AS', 'resolved')
    )
    totals = source.totals # counted before the run: an inbox in use can grow while it runs
    stats = importer.perform
    puts({ dry_run: ENV.fetch('DRY_RUN', 'false'), source_totals: totals, stats: stats,
           check: importer.reconciliation(totals), unmatched_agents: importer.unmatched_agents.to_a }.to_json)
  end

  desc 'Show what a rollback of one batch would remove'
  task rollback_plan: :environment do
    account = Account.find(ENV.fetch('ACCOUNT_ID'))
    puts InboxHistoryImport::Rollback.new(account: account, batch: ENV.fetch('BATCH')).plan.to_json
  end

  desc 'Undo one import batch (needs CONFIRM=desfazer)'
  task rollback: :environment do
    abort 'Defina CONFIRM=desfazer para apagar o lote.' unless ENV['CONFIRM'] == 'desfazer'

    account = Account.find(ENV.fetch('ACCOUNT_ID'))
    puts InboxHistoryImport::Rollback.new(account: account, batch: ENV.fetch('BATCH')).perform!.to_json
  end
end
