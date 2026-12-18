# "Ligação #N": one number per account, shared by WhatsApp, phone and video calls.
# Same mechanism as the number of the conversation: one sequence per account and a trigger that takes the next
# value, so two calls at the same time never get the same one.
#
# The columns are added empty, so no table is rewritten: from here on every new call has a number. The sequence
# of each account starts after its old calls, which NumberOldCalls fills in. They are counted at the end, when
# the new triggers already keep other sessions from adding a call without a number.
class AddDisplayIdToCalls < ActiveRecord::Migration[7.1]
  TABLES = %w[whatsapp_voice_calls twilio_voice_calls conversation_video_calls].freeze

  # HairTrigger only finds the triggers of the schema when they are written out here, one by one.
  def up # rubocop:disable Metrics/MethodLength
    execute "SET LOCAL lock_timeout = '10s'"
    TABLES.each { |table| add_column table, :display_id, :integer }
    add_column :conversation_video_calls, :message_id, :bigint

    create_trigger('call_dpid_before_insert', generated: true, compatibility: 1)
      .on('accounts').name('call_dpid_before_insert').after(:insert).for_each(:row) do
      "execute format('create sequence IF NOT EXISTS call_dpid_seq_%s', NEW.id);"
    end

    create_trigger('whatsapp_voice_calls_before_insert_row_tr', generated: true, compatibility: 1)
      .on('whatsapp_voice_calls').before(:insert).for_each(:row) do
      "NEW.display_id := nextval('call_dpid_seq_' || NEW.account_id);"
    end

    create_trigger('twilio_voice_calls_before_insert_row_tr', generated: true, compatibility: 1)
      .on('twilio_voice_calls').before(:insert).for_each(:row) do
      "NEW.display_id := nextval('call_dpid_seq_' || NEW.account_id);"
    end

    create_trigger('conversation_video_calls_before_insert_row_tr', generated: true, compatibility: 1)
      .on('conversation_video_calls').before(:insert).for_each(:row) do
      "NEW.display_id := nextval('call_dpid_seq_' || NEW.account_id);"
    end

    old_calls = TABLES.map { |table| "(SELECT COUNT(*) FROM #{table} WHERE account_id = account.id)" }.join(' + ')
    each_account { "EXECUTE format('CREATE SEQUENCE IF NOT EXISTS call_dpid_seq_%s START WITH %s', account.id, #{old_calls} + 1);" }
  end

  def down
    TABLES.each { |table| drop_trigger("#{table}_before_insert_row_tr", table, generated: true) }
    drop_trigger('call_dpid_before_insert', 'accounts', generated: true)
    TABLES.each { |table| remove_column table, :display_id }
    remove_column :conversation_video_calls, :message_id
    each_account { "EXECUTE format('DROP SEQUENCE IF EXISTS call_dpid_seq_%s', account.id);" }
  end

  private

  def each_account
    execute <<~SQL.squish
      DO $$ DECLARE account record; BEGIN
        FOR account IN SELECT id FROM accounts LOOP #{yield} END LOOP;
      END $$
    SQL
  end
end
