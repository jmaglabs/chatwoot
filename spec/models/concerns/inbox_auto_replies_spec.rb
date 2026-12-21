require 'rails_helper'

RSpec.describe InboxAutoReplies do
  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account, timezone: 'America/Sao_Paulo') }
  let(:zone) { ActiveSupport::TimeZone['America/Sao_Paulo'] }

  def settings(**values)
    inbox.update!(auto_reply_settings: values)
    inbox.reload
  end

  describe 'normalization' do
    it 'keeps only the known settings, with ai_informs on by default' do
      inbox.update!(auto_reply_settings: { 'away_now' => 'true', 'away_message' => '  Fora  ', 'other' => 'x',
                                           'greeting_resend_days' => '14',
                                           'periods' => [{ 'starts_at' => '2026-12-24T18:00', 'ends_at' => '2026-12-26T08:00' }] })

      expect(inbox.reload.auto_reply_settings).to eq(
        'away_now' => true, 'away_message' => 'Fora', 'greeting_resend_days' => 14, 'ai_informs' => true,
        'periods' => [{ 'starts_at' => '2026-12-24T18:00', 'ends_at' => '2026-12-26T08:00', 'message' => '' }]
      )
    end

    it 'refuses a period that ends before it starts' do
      inbox.auto_reply_settings = { 'periods' => [{ 'starts_at' => '2026-12-26T08:00', 'ends_at' => '2026-12-24T18:00' }] }

      expect(inbox).not_to be_valid
      expect(inbox.errors[:base].join).to include('O fim do período').or include('must be after its start')
    end

    it 'refuses a period without dates and a greeting resend out of range' do
      inbox.auto_reply_settings = { 'periods' => [{ 'starts_at' => '', 'ends_at' => 'amanhã' }], 'greeting_resend_days' => '0' }

      expect(inbox).not_to be_valid
      expect(inbox.errors[:base].size).to eq(2)
    end
  end

  describe '#ai_informs_away?' do
    it 'is on by default on every inbox that sends messages, and can be turned off' do
      whatsapp = create(:channel_whatsapp, account: account, provider: 'whatsapp_cloud', sync_templates: false,
                                           validate_provider_config: false).inbox

      expect(whatsapp.ai_informs_away?).to be(true)
      expect(inbox.ai_informs_away?).to be(true)

      whatsapp.update!(auto_reply_settings: { ai_informs: false })
      expect(whatsapp.ai_informs_away?).to be(false)
    end

    context 'with a voice inbox' do
      include_context 'with Twilio voice encryption'

      it 'is off, since a voice inbox sends no messages' do
        voice = create(:channel_twilio_voice, account: account).inbox

        expect(voice.auto_reply_tab?).to be(false)
        expect(voice.ai_informs_away?).to be(false)
      end
    end
  end

  describe '#human_away' do
    it 'is nil when nothing is set' do
      expect(inbox.human_away).to be_nil
    end

    it 'is away now with the away message, else the out of office message' do
      inbox.update!(out_of_office_message: 'Estamos fora')
      settings(away_now: true)
      expect(inbox.human_away.to_h).to eq(reason: 'away_now', message: 'Estamos fora', until_time: nil)

      settings(away_now: true, away_message: 'De férias')
      expect(inbox.human_away.message).to eq('De férias')
    end

    it 'is in a period, with its own message and the end of the chained periods' do
      settings(away_message: 'Ausentes',
               periods: [{ starts_at: '2026-12-24T18:00', ends_at: '2026-12-26T08:00', message: 'Feliz Natal!' },
                         { starts_at: '2026-12-26T08:00', ends_at: '2026-12-27T08:00' },
                         { starts_at: '2026-12-31T18:00', ends_at: '2027-01-02T08:00' }])

      away = inbox.human_away(zone.local(2026, 12, 25, 10))
      expect(away.reason).to eq('period')
      expect(away.message).to eq('Feliz Natal!')
      expect(away.until_time).to eq(zone.local(2026, 12, 27, 8))

      expect(inbox.human_away(zone.local(2026, 12, 26, 9)).message).to eq('Ausentes')
      expect(inbox.human_away(zone.local(2026, 12, 28, 10))).to be_nil
    end

    it 'reads the periods in the account zone when the inbox kept UTC' do
      account.update!(reporting_timezone: 'America/Sao_Paulo')
      inbox.update!(timezone: 'UTC')
      settings(periods: [{ starts_at: '2026-12-24T18:00', ends_at: '2026-12-24T20:00' }])

      expect(inbox.human_away(zone.local(2026, 12, 24, 19))).to be_present
      expect(inbox.human_away(Time.utc(2026, 12, 24, 19))).to be_nil
    end

    it 'is outside the business hours, until the next opening' do
      inbox.update!(working_hours_enabled: true, out_of_office_message: 'Fechados')
      # Wednesday 23/12/2026 at 20:00; the default hours open at 09:00 from Monday to Friday.
      travel_to zone.local(2026, 12, 23, 20) do
        away = inbox.human_away
        expect(away.reason).to eq('business_hours')
        expect(away.until_time).to eq(zone.local(2026, 12, 24, 9))
      end
    end

    it 'puts away now before a period and the business hours' do
      inbox.update!(working_hours_enabled: true, out_of_office_message: 'Fechados')
      settings(away_now: true, away_message: 'Manual',
               periods: [{ starts_at: '2026-12-23T00:00', ends_at: '2026-12-24T00:00' }])

      travel_to zone.local(2026, 12, 23, 20) do
        expect(inbox.human_away.reason).to eq('away_now')
      end
    end
  end
end
