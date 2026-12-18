# Numbers the calls made before AddDisplayIdToCalls, by date, and writes the number on their lines in the
# conversations. Only the rows of those calls are locked, the indexes are built concurrently, and it can run
# again if it stops halfway.
class NumberOldCalls < ActiveRecord::Migration[7.1]
  disable_ddl_transaction!

  TABLES = %w[whatsapp_voice_calls twilio_voice_calls conversation_video_calls].freeze
  MESSAGE_KEYS = { 'whatsapp_voice_calls' => 'whatsapp_voice_call', 'twilio_voice_calls' => 'twilio_voice_call' }.freeze

  class OldMessage < ActiveRecord::Base # rubocop:disable Style/OneClassPerFile
    self.table_name = 'messages'
    store :content_attributes, coder: JSON
  end

  def up
    number_old_calls
    TABLES.each do |table|
      add_index table, [:account_id, :display_id], unique: true, algorithm: :concurrently, if_not_exists: true
    end
    number_old_messages
  end

  # The numbers go away with the columns, in AddDisplayIdToCalls.
  def down
    TABLES.each { |table| remove_index table, [:account_id, :display_id], algorithm: :concurrently, if_exists: true }
  end

  private

  # rubocop:disable Rails/SkipsModelValidations

  # One statement: all the old calls of an account get their numbers, or none does.
  def number_old_calls
    old = TABLES.map { |table| "SELECT '#{table}' AS source, id, account_id, created_at FROM #{table} WHERE display_id IS NULL" }
    updates = TABLES.map do |table|
      "UPDATE #{table} SET display_id = numbered.display_id FROM numbered WHERE numbered.source = '#{table}' AND numbered.id = #{table}.id"
    end
    execute <<~SQL.squish
      WITH numbered AS (
        SELECT source, id, ROW_NUMBER() OVER (PARTITION BY account_id ORDER BY created_at, source, id) AS display_id
        FROM (#{old.join(' UNION ALL ')}) AS old
      ), first AS (#{updates[0]}), second AS (#{updates[1]})
      #{updates[2]}
    SQL
  end

  # The line of the call in the conversation carries the number too.
  def number_old_messages
    MESSAGE_KEYS.each do |table, key|
      select_rows("SELECT message_id, display_id FROM #{table} WHERE message_id IS NOT NULL").each do |message_id, number|
        message = OldMessage.find_by(id: message_id)
        call = message&.content_attributes&.dig(key)
        next unless call.is_a?(Hash) && call['display_id'] != number

        message.update_columns(content_attributes: message.content_attributes.merge(key => call.merge('display_id' => number)))
      end
    end
    number_old_video_messages
  end

  # Video lines had no link to the call, but they were written in the same second it started or ended.
  def number_old_video_messages
    select_all('SELECT id, display_id, conversation_id, created_at, ended_at FROM conversation_video_calls WHERE message_id IS NULL').each do |call|
      times = call.values_at('created_at', 'ended_at').compact.map { |time| (time - 2.seconds)..(time + 5.seconds) }
      OldMessage.where(conversation_id: call['conversation_id'], message_type: 2, created_at: times)
                .where("content LIKE 'Chamada de vídeo %' OR content LIKE 'Video call %'").find_each do |message|
        video = { 'conversation_video_call' => call.slice('id', 'display_id') }
        message.update_columns(content_attributes: (message.content_attributes || {}).merge(video))
      end
    end
  end
  # rubocop:enable Rails/SkipsModelValidations
end
