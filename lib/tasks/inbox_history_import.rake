# Imports the history of an external inbox into a Chatwoot inbox. Nothing is sent to customers.
# Guide: docs/inbox-history-import.md
#
#   ACCOUNT_ID=2 INBOX_ID=10 BATCH=teste-1 FILE=tmp/export.json DRY_RUN=1 bundle exec rake inbox_history:import
#   ACCOUNT_ID=3 INBOX_ID=15 BATCH=uucab-3390-1 LIMIT=20 \
#     INBOX_HISTORY_API_URL=https://... INBOX_HISTORY_API_TOKEN=... bundle exec rake inbox_history:import
#   (without FILE the read-only API is used; the number asked is the one of the inbox)
#   CONVERSAS=9631,5972 imports only these source conversations again (the others are passed over);
#   CONVERSAS with no id ("," or " , ") stops with an error instead of importing all or none
#   INVALID_PHONE=import brings the conversations whose contact has no valid phone (default skip leaves them out):
#   contact without phone, in the blacklist (nothing is ever sent to it), without any note in the conversation
#   Files the export no longer has, from the old Chatwoot install (copied to the current storage):
#     LEGACY_CHATWOOT_DATABASE=chatwoot LEGACY_CHATWOOT_INBOX_IDS=48 LEGACY_STORAGE_BUCKET=... LEGACY_STORAGE_ENDPOINT=...
#     LEGACY_STORAGE_REGION=... LEGACY_STORAGE_ACCESS_KEY_ID=... LEGACY_STORAGE_SECRET_ACCESS_KEY=... (with the import above)
#   ACCOUNT_ID=3 BATCH=uucab-3390-1 bundle exec rake inbox_history:files_check
#   ACCOUNT_ID=3 INBOX_ID=17 INBOX_HISTORY_API_URL=... INBOX_HISTORY_API_TOKEN=... bundle exec rake inbox_history:unread_sync
#     (compares the conversations unread in the source with the ones unread here; APLICAR=1 fixes them;
#      NAO_LIDAS_FILE=tmp/nao_lidas.jsonl reads the list from a file of the source, one JSON line per number)
#   ACCOUNT_ID=3 INBOX_ID=15 bundle exec rake inbox_history:ad_clicks
#     (imported messages that came from an ad and are not on the ads page yet; APLICAR=1 counts the clicks with the
#      original date, keeps the ad picture when the Meta link still works and marks the lead of the WhatsApp ad rule.
#      Without INBOX_ID, the whole account. The import itself does this at the end of each run.)
#   ACCOUNT_ID=2 BATCH=teste-1 bundle exec rake inbox_history:rollback_plan
#   ACCOUNT_ID=2 BATCH=teste-1 CONFIRM=desfazer bundle exec rake inbox_history:rollback
#   Pace of the API, shared by the running imports and changed without restarting them (InboxHistoryImport::Pace):
#     bundle exec rake inbox_history:pace                                   (shows the limits and the calls taken)
#     POR_MIN=240 POR_HORA=12000 POR_DIA=100000 DOWNLOAD_POR_MIN=120 bundle exec rake inbox_history:pace
#     VOLTAR_AO_PADRAO=1 or LIMPAR_DEGRADADO=1 bundle exec rake inbox_history:pace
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
    legacy = InboxHistoryImport::LegacyChatwoot.from_env
    importer = InboxHistoryImport::Importer.new(
      account: account, inbox: inbox, source: source, batch: ENV.fetch('BATCH'),
      dry_run: ActiveModel::Type::Boolean.new.cast(ENV.fetch('DRY_RUN', 'false')),
      limit: ENV['LIMIT'].presence, open_as: ENV.fetch('OPEN_AS', 'resolved'), legacy: legacy, ai_block: ENV.fetch('AI_BLOCK', 'none'),
      only: ENV['CONVERSAS'].presence&.split(','), invalid_phone: ENV.fetch('INVALID_PHONE', 'skip')
    )
    begin
      totals = source.totals # counted before the run: an inbox in use can grow while it runs
      stats = importer.perform
    rescue InboxHistoryImport::SourceRefused => e
      # What was written stays (a run again skips it); the summary goes out and the task fails.
      puts({ parado: true, motivo: e.message, stats: importer.stats }.to_json)
      abort "Importação parada: #{e.message}. Avise a origem antes de rodar de novo."
    end
    puts({ dry_run: ENV.fetch('DRY_RUN', 'false'), source_totals: totals, stats: stats, files_by_origin: importer.attachments_by_origin,
           legacy_chatwoot: legacy.present?, check: importer.reconciliation(totals), unmatched_agents: importer.unmatched_agents.to_a }.to_json)
  ensure
    legacy&.close
  end

  desc 'Show or change the pace of the export API (POR_MIN, POR_HORA, POR_DIA, DOWNLOAD_POR_MIN)'
  task pace: :environment do
    pace = InboxHistoryImport::Pace.new
    pace.reset! if ENV['VOLTAR_AO_PADRAO'] == '1'
    pace.clear_degraded! if ENV['LIMPAR_DEGRADADO'] == '1'
    pace.update!(per_minute: ENV['POR_MIN'].presence, per_hour: ENV['POR_HORA'].presence, per_day: ENV['POR_DIA'].presence,
                 download_per_minute: ENV['DOWNLOAD_POR_MIN'].presence)
    puts pace.status.to_json
  end

  desc 'Imported messages that came from an ad: count (default) or put them on the ads page (APLICAR=1)'
  task ad_clicks: :environment do
    account = Account.find(ENV.fetch('ACCOUNT_ID'))
    inbox = ENV['INBOX_ID'].present? ? account.inboxes.find(ENV.fetch('INBOX_ID')) : nil
    apply = ENV['APLICAR'] == '1'
    puts({ aplicar: apply, stats: InboxHistoryImport::AdClicks.new(account: account, inbox: inbox, apply: apply).perform }.to_json)
  end

  desc 'Check that every file of one batch is in the current storage, by origin'
  task files_check: :environment do
    account = Account.find(ENV.fetch('ACCOUNT_ID'))
    puts InboxHistoryImport::FilesCheck.new(account: account, batch: ENV.fetch('BATCH')).perform.to_json
  end

  desc 'Compare the conversations unread in the source with the ones unread here (APLICAR=1 fixes them)'
  task unread_sync: :environment do
    account = Account.find(ENV.fetch('ACCOUNT_ID'))
    inbox = account.inboxes.find(ENV.fetch('INBOX_ID'))
    phone = inbox.channel.try(:phone_number)
    source = if ENV['NAO_LIDAS_FILE'].present?
               InboxHistoryImport::Sources::UnreadFile.new(ENV.fetch('NAO_LIDAS_FILE'), phone)
             else
               InboxHistoryImport::Sources::Api.new(base_url: ENV.fetch('INBOX_HISTORY_API_URL'),
                                                    token: ENV.fetch('INBOX_HISTORY_API_TOKEN'), phone_number: phone)
             end
    puts InboxHistoryImport::UnreadSync.new(account: account, inbox: inbox, source: source, apply: ENV['APLICAR'] == '1').perform.to_json
  rescue InboxHistoryImport::SourceRefused, InboxHistoryImport::Sources::UnreadFile::Invalid => e
    abort "Conferência de não lidas parada: #{e.message}"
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
