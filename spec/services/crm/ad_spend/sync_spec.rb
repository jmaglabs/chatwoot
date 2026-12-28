require 'rails_helper'

RSpec.describe Crm::AdSpend::Sync, :meta_ads do
  let(:account) { create(:account) }
  let!(:connection) { create(:crm_meta_connection, :configured, account: account, ads_permission: 'ok') }
  let(:ad_account) { create(:crm_ad_account, account: account, external_id: '900') }
  let(:today) { Date.new(2026, 12, 18) }
  let(:insights) { "#{MetaAdsHelpers::GRAPH}/act_900/insights" }

  before { travel_to Time.utc(2026, 12, 18, 15) }

  def sync
    described_class.new(ad_account.reload).perform
  end

  def loaded
    ad_account.update!(synced_through: today, history_start: today - 89, history_loaded_from: today - 89, last_synced_at: 3.hours.ago,
                       sync_status: 'ok')
  end

  it 'imports 90 days the first time, newest first, one row per ad per day' do
    stub_meta_spend('900') { |first, last| [first, last].uniq.map { |date| meta_ads_row(date_start: date.iso8601) } }

    expect(sync).to eq(:done)

    expect(asked_periods('900').first).to eq([today - 7, today])
    expect(asked_periods('900').flat_map { |first, last| (first..last).to_a }).to match_array(((today - 89)..today).to_a)
    expect(CrmAdSpend.minimum(:date)).to eq(today - 89)
    expect(CrmAdSpend.find_by(date: today)).to have_attributes(account_id: account.id, ad_account_id: ad_account.id, platform: 'meta',
                                                               external_ad_id: '6001', spend: BigDecimal('12.34'), currency: 'BRL')
    expect(ad_account.reload).to have_attributes(sync_status: 'ok', synced_through: today, last_synced_at: Time.current, history_loaded?: true)
  end

  context 'with the Instagram login instead of a token' do
    let(:channel) { create(:channel_instagram, account: account, auth_type: 'unified_login', access_token: 'login_secret') }

    before do
      loaded
      connection.update!(access_token: nil, ads_permission: 'unchecked', ads_channel: channel, ads_login_permission: 'ok')
    end

    it 'reads the spend with that login' do
      stub = stub_meta_spend('900') { [meta_ads_row] }.with(headers: { 'Authorization' => 'Bearer login_secret' })

      expect(sync).to eq(:done)
      expect(stub).to have_been_requested.at_least_once
      expect(CrmAdSpend.sole).to have_attributes(external_ad_id: '6001', spend: BigDecimal('12.34'))
    end

    it 'stops and asks for the reconnection when Meta refuses the login' do
      stub_request(:get, insights).with(query: hash_including({})).to_return(status: 400, body: meta_ads_error(190))

      expect(sync).to eq(:stopped)
      expect(channel.reload.reauthorization_required?).to be(true)
      expect(ad_account.reload.sync_status).to eq('access_lost')

      WebMock.reset_executed_requests!
      expect(sync).to eq(:skipped).or eq(:stopped)
      expect(a_request(:get, insights).with(query: hash_including({}))).not_to have_been_made
    end

    it 'does nothing once the inbox is deleted' do
      stub_request(:delete, %r{graph\.facebook\.com/v22\.0/#{channel.instagram_id}/subscribed_apps}).to_return(body: '{}')
      channel.inbox.destroy!

      expect(sync).to eq(:skipped)
      expect(connection.reload.ads_channel_id).to be_nil
    end
  end

  it 'reads only the last days afterwards and takes the value Meta corrected' do
    loaded
    create(:crm_ad_spend, ad_account: ad_account, external_ad_id: '6001', date: today - 2, spend: 10)
    stub_meta_spend('900') { [meta_ads_row(date_start: (today - 2).iso8601, spend: '8.5')] }

    expect(sync).to eq(:done)

    expect(asked_periods('900')).to eq([[today - 7, today]])
    expect(CrmAdSpend.sole.spend).to eq(BigDecimal('8.5'))
  end

  it 'keeps the cost of an ad Meta no longer lists' do
    loaded
    create(:crm_ad_spend, ad_account: ad_account, external_ad_id: '5', date: today - 1, spend: 10)
    stub_meta_spend('900') { [] }

    expect(sync).to eq(:done)
    expect(CrmAdSpend.sole.spend).to eq(10)
  end

  it 'fills the days it missed while it was stopped' do
    loaded
    ad_account.update!(synced_through: today - 10)
    stub_meta_spend('900') { [] }

    sync

    expect(asked_periods('900').flat_map { |first, last| (first..last).to_a }).to match_array(((today - 17)..today).to_a)
  end

  it 'uses the day of the ad account time zone' do
    travel_to Time.utc(2026, 12, 18, 1)
    loaded
    stub_meta_spend('900') { [] }

    sync

    expect(asked_periods('900').first.last).to eq(Date.new(2026, 12, 17))
  end

  it 'continues the first import from where the limit stopped it' do
    used = 10
    stub_meta_spend('900') { [] }
    stub_request(:get, insights).with(query: hash_including({})).to_return do
      used += 35
      { body: meta_ads_body([]), headers: { 'X-FB-Ads-Insights-Throttle' => { acc_id_util_pct: used }.to_json } }
    end

    expect(sync).to eq(:waiting)
    expect(ad_account.reload).to have_attributes(sync_status: 'waiting', history_loaded_from: today - 15, last_synced_at: Time.current,
                                                 retry_at: 30.minutes.from_now)
    expect(sync).to eq(:skipped)

    WebMock.reset!
    travel 31.minutes
    stub_meta_spend('900') { [] }
    expect(sync).to eq(:done)
    expect(asked_periods('900').second.last).to eq(today - 16)
    expect(ad_account.reload).to have_attributes(sync_status: 'ok', retry_at: nil, history_loaded?: true)
  end

  it 'asks for fewer days when the answer is too big' do
    loaded
    stub_request(:get, insights).with(query: hash_including({})).to_return do |request|
      range = JSON.parse(request.uri.query_values['time_range'])
      days = (Date.iso8601(range['until']) - Date.iso8601(range['since'])).to_i + 1
      next { status: 400, body: meta_ads_error(100, subcode: 1_487_534) } if days > 2

      { body: meta_ads_body([meta_ads_row(date_start: range['since'])]) }
    end

    expect(sync).to eq(:done)
    expect(CrmAdSpend.count).to eq(4)
  end

  it 'asks for fewer days after code 1 or a timeout, and keeps the smaller size' do
    loaded
    ad_account.update!(synced_through: today - 10)
    answers = [->(_) { { status: 500, body: meta_ads_error(1) } }, ->(_) { raise Net::ReadTimeout }]
    stub_request(:get, insights).with(query: hash_including({})).to_return do |request|
      answer = answers.shift
      answer ? answer.call(request) : { body: meta_ads_body([]) }
    end

    expect(sync).to eq(:done)
    periods = asked_periods('900')
    expect(periods.map { |first, last| (last - first).to_i + 1 }.first(4)).to eq([8, 4, 2, 2])
    expect(periods.drop(2).map { |first, last| (last - first).to_i + 1 }.max).to eq(4)
    expect(periods.drop(2).flat_map { |first, last| (first..last).to_a }.uniq).to match_array(((today - 17)..today).to_a)
  end

  it 'stops in time and asks to be called again' do
    stub_meta_spend('900') { travel(described_class::MAX_RUNTIME + 1.second) && [] }

    expect(sync).to eq(:more)
    expect(ad_account.reload).to have_attributes(history_loaded_from: today - 7)
  end

  describe 'when the access is lost' do
    it 'keeps the numbers, e-mails the administrators once and stops calling Meta with a refused token' do
      loaded
      create(:crm_ad_spend, ad_account: ad_account)
      stub_request(:get, insights).with(query: hash_including({})).to_return(status: 401, body: meta_ads_error(190, message: 'Expirou'))

      expect { expect(sync).to eq(:stopped) }.to have_enqueued_mail(AdministratorNotifications::MetaCapiMailer, :alert)
        .with(params: { account: account }, args: %w[ads_stopped Expirou])
      expect { expect(sync).to eq(:stopped) }.not_to have_enqueued_mail(AdministratorNotifications::MetaCapiMailer, :alert)

      expect(a_request(:get, /graph\.facebook\.com/)).to have_been_made.once
      expect(ad_account.reload).to have_attributes(sync_status: 'access_lost', sync_error: 'Expirou', last_synced_at: 3.hours.ago)
      expect(CrmAdSpend.count).to eq(1)
    end

    it 'records a refused token, which the Conversions API also uses' do
      stub_request(:get, insights).with(query: hash_including({})).to_return(status: 401, body: meta_ads_error(190))

      sync

      expect(connection.reload.token_status).to eq('invalid')
    end

    it 'does not touch the Conversions API token status when only the ad account is refused' do
      stub_request(:get, insights).with(query: hash_including({})).to_return(status: 403, body: meta_ads_error(200))

      expect(sync).to eq(:stopped)
      expect(connection.reload.token_status).to eq('ok')
    end

    describe 'the e-mail' do
      let(:mailer) { AdministratorNotifications::MetaCapiMailer }

      def answer_with(answer, external_id: '900')
        stub_request(:get, "#{MetaAdsHelpers::GRAPH}/act_#{external_id}/insights").with(query: hash_including({})).to_return(answer)
      end

      def refuse(external_id: '900')
        answer_with({ status: 403, body: meta_ads_error(200, message: 'Sem acesso') }, external_id: external_id)
      end

      before { loaded }

      it 'is not repeated after a timeout or a limit in between' do
        refuse
        expect { sync }.to have_enqueued_mail(mailer, :alert).with(params: { account: account }, args: ['ads_stopped', 'Conta de teste: Sem acesso'])

        stub_request(:get, insights).with(query: hash_including({})).to_timeout
        expect(sync).to eq(:failed)
        refuse
        expect { expect(sync).to eq(:stopped) }.not_to have_enqueued_mail(mailer, :alert)

        answer_with({ status: 400, body: meta_ads_error(17) })
        expect(sync).to eq(:waiting)
        travel 3.hours
        refuse
        expect { expect(sync).to eq(:stopped) }.not_to have_enqueued_mail(mailer, :alert)
      end

      it 'is sent again for a new loss after the access came back' do
        refuse
        sync
        stub_meta_spend('900') { [] }
        expect(sync).to eq(:done)

        travel 1.day
        refuse
        expect { sync }.to have_enqueued_mail(mailer, :alert).once
      end

      it 'is sent for another ad account lost later, not for one lost together' do
        together, later = %w[901 902].map { |id| create(:crm_ad_account, account: account, external_id: id, name: "Conta #{id}") }
        %w[900 901 902].each { |id| refuse(external_id: id) }
        expect do
          sync
          described_class.new(together).perform
        end.to have_enqueued_mail(mailer, :alert).once

        travel 2.weeks
        expect { described_class.new(later).perform }.to have_enqueued_mail(mailer, :alert).once
                                                     .with(params: { account: account }, args: ['ads_stopped', 'Conta 902: Sem acesso'])
      end

      it 'is one for all the ad accounts when the token is refused' do
        other = create(:crm_ad_account, account: account, external_id: '901', retry_at: 1.day.from_now)
        answer_with({ status: 401, body: meta_ads_error(190) })
        expect { sync }.to have_enqueued_mail(mailer, :alert).once

        travel 2.days
        expect { expect(described_class.new(other.reload).perform).to eq(:stopped) }.not_to have_enqueued_mail(mailer, :alert)
      end

      it 'says that ads_read is missing, not what the Conversions API lacks' do
        account.update!(locale: 'pt_BR')
        reason = 'Falta a permissão ads_read no token. Gere um novo com ela.'

        [{ token_status: 'missing_permission', token_error: 'whatsapp_business_management' },
         { token_status: 'ok', token_error: nil }].each do |check|
          ad_account.update!(access_alerted_at: nil)
          connection.update!(ads_permission: 'missing', **check)
          expect { expect(sync).to eq(:stopped) }.to have_enqueued_mail(mailer, :alert).with(params: { account: account },
                                                                                             args: ['ads_stopped', reason])
          expect(ad_account.reload.sync_error).to eq(reason)
        end
        expect(a_request(:get, /graph/)).not_to have_been_made
      end
    end

    it 'does not blame a token replaced during the reading' do
      loaded
      stub_request(:get, insights).with(query: hash_including({})).to_return do
        CrmMetaConnection.find(connection.id).tap { |saved| saved.token = 'EAAnovo' }.save!
        { status: 401, body: meta_ads_error(190) }
      end

      expect { expect(sync).to eq(:more) }.not_to have_enqueued_mail
      expect(connection.reload.token_status).to eq('unchecked')
      expect(ad_account.reload).to have_attributes(sync_status: 'ok', access_alerted_at: nil)
    end

    it 'goes back to normal when Meta answers again' do
      loaded
      ad_account.update!(sync_status: 'access_lost', sync_error: 'x')
      stub_meta_spend('900') { [] }

      expect(sync).to eq(:done)
      expect(ad_account.reload).to have_attributes(sync_status: 'ok', sync_error: nil)
    end
  end

  it 'records that Meta did not answer, without an e-mail' do
    stub_request(:get, insights).with(query: hash_including({})).to_timeout

    expect { expect(sync).to eq(:failed) }.not_to have_enqueued_mail
    expect(ad_account.reload.sync_status).to eq('error')
  end

  it 'reads ads with a token that lacks only the Conversions API permissions' do
    connection.update!(token_status: 'missing_permission')
    stub_meta_spend('900') { [] }

    expect(sync).to eq(:done)
  end

  it 'calls nobody when the ad account is off, the Ads module is off or there is no token' do
    ad_account.update!(enabled: false)
    expect(sync).to eq(:skipped)

    ad_account.update!(enabled: true)
    account.disable_features!('crm_ads')
    expect(sync).to eq(:skipped)

    account.enable_features!('crm_ads')
    connection.update!(access_token: nil)
    expect(sync).to eq(:skipped)
    expect(a_request(:any, /graph\.facebook\.com/)).not_to have_been_made
  end
end
