require 'rails_helper'

RSpec.describe Whatsapp::AccountEvents::Processor do
  include ActiveJob::TestHelper

  # Negated matcher, so it can be chained with `and`.
  def not_have_enqueued_mail
    mailed = have_enqueued_mail(AdministratorNotifications::WhatsappAccountMailer, :notice)
    RSpec::Matchers::AliasedNegatedMatcher.new(mailed, ->(text) { "not #{text}" })
  end

  let(:channel) do
    create(:channel_whatsapp, provider: 'whatsapp_cloud', sync_templates: false, validate_provider_config: false)
  end
  let(:template) { { 'id' => '555', 'name' => 'promo_teste', 'language' => 'pt_BR', 'status' => 'APPROVED', 'category' => 'UTILITY' } }
  let(:template_value) { { message_template_id: 555, message_template_name: 'promo_teste', message_template_language: 'pt_BR' } }
  let(:now) { Time.zone.at(1_790_000_000) }

  before do
    channel.update_columns(message_templates: [template, template.merge('id' => '777')], # rubocop:disable Rails/SkipsModelValidations
                           provider_config: channel.provider_config.merge('business_account_id' => 'waba-1', 'phone_number_id' => '1001'))
    travel_to(now + 1.hour)
  end

  def process(field, value, at: now, to: channel)
    payload = { object: 'whatsapp_business_account', entry: [{ id: 'waba-1', time: at.to_i, changes: [{ field: field, value: value }] }] }
    described_class.new(channel: to.reload, payload: payload).perform
  end

  def notice(subject)
    WhatsappAccountNotice.find_by(subject: subject)
  end

  def stored_template
    channel.reload.message_templates.find { |item| item['id'] == '555' }
  end

  def have_mailed(kind)
    have_enqueued_mail(AdministratorNotifications::WhatsappAccountMailer, :notice).with(
      a_hash_including(params: { account: channel.account }, args: [kind, anything, channel.inbox])
    )
  end

  describe 'template status' do
    def status(event, **attrs)
      process('message_template_status_update', template_value.merge(event: event, reason: attrs.delete(:reason) || 'NONE'), **attrs)
    end

    it 'updates the stored template and warns once when Meta pauses it', :aggregate_failures do
      expect { 2.times { status('PAUSED') } }
        .to have_enqueued_mail(AdministratorNotifications::WhatsappAccountMailer, :notice).once

      expect(stored_template['status']).to eq('PAUSED')
      expect(channel.reload.message_templates.size).to eq(2)
      expect(notice('template:555:status')).to have_attributes(kind: 'template_paused', active: true, notified_at: be_present)
    end

    it 'closes the notice without an e-mail when the template is approved again', :aggregate_failures do
      status('REJECTED', reason: 'INCORRECT_CATEGORY')
      expect { status('APPROVED', at: now + 1.minute) }
        .to have_enqueued_job(Channels::Whatsapp::TemplatesSyncJob).and(not_have_enqueued_mail)

      expect(stored_template['status']).to eq('APPROVED')
      expect(notice('template:555:status')).to have_attributes(active: false)
    end

    it 'keeps the rejection reason on the stored template until it changes again', :aggregate_failures do
      status('REJECTED', reason: 'INVALID_FORMAT')
      expect(stored_template).to include('status' => 'REJECTED', 'rejected_reason' => 'INVALID_FORMAT')

      status('APPROVED', at: now + 1.minute)
      expect(stored_template['status']).to eq('APPROVED')
      expect(stored_template).not_to have_key('rejected_reason')
    end

    it 'ignores an event older than the last one', :aggregate_failures do
      status('APPROVED', at: now)
      expect { status('DISABLED', at: now - 1.minute) }.to not_have_enqueued_mail
      expect(stored_template['status']).to eq('APPROVED')
    end

    it 'removes a deleted template and keeps the status of a flagged one', :aggregate_failures do
      status('FLAGGED')
      expect(stored_template['status']).to eq('APPROVED')
      status('DELETED', at: now + 1.minute)
      expect(stored_template).to be_nil
    end

    it 'asks for a sync when the inbox does not know the template' do
      expect { process('message_template_status_update', template_value.merge(event: 'REJECTED', message_template_id: 999)) }
        .to have_enqueued_job(Channels::Whatsapp::TemplatesSyncJob).with(channel)
    end

    it 'updates both inboxes of the same WhatsApp account with one e-mail', :aggregate_failures do
      sibling = create(:channel_whatsapp, account: channel.account, provider: 'whatsapp_cloud', phone_number: '+5511900000077',
                                          sync_templates: false, validate_provider_config: false)
      sibling.update_columns(message_templates: [template]) # rubocop:disable Rails/SkipsModelValidations
      value = template_value.merge(event: 'DISABLED', reason: 'NONE')

      expect { [channel, sibling].each { |item| process('message_template_status_update', value, to: item) } }
        .to have_enqueued_mail(AdministratorNotifications::WhatsappAccountMailer, :notice).once
      expect(sibling.reload.message_templates.first['status']).to eq('DISABLED')
      expect(stored_template['status']).to eq('DISABLED')
    end
  end

  describe 'template quality' do
    def quality(from, to, at: now)
      process('message_template_quality_update', template_value.merge(previous_quality_score: from, new_quality_score: to), at: at)
    end

    it 'warns only when it drops', :aggregate_failures do
      expect { quality('UNKNOWN', 'GREEN') }.to not_have_enqueued_mail
      expect { quality('GREEN', 'YELLOW', at: now + 1.minute) }.to have_mailed('template_quality_dropped')
      expect { quality('YELLOW', 'GREEN', at: now + 2.minutes) }.to not_have_enqueued_mail
      expect(stored_template['quality_score']).to eq('score' => 'GREEN')
      expect(WhatsappAccountNotice.visible).to be_empty
    end
  end

  describe 'template category' do
    it 'warns before the change without touching the template, then updates it', :aggregate_failures do
      expect { process('template_category_update', template_value.merge(new_category: 'UTILITY', correct_category: 'MARKETING')) }
        .to have_mailed('template_category_planned')
      expect(stored_template['category']).to eq('UTILITY')

      changed = template_value.merge(previous_category: 'UTILITY', new_category: 'MARKETING')
      expect { process('template_category_update', changed, at: now + 1.day) }.to have_mailed('template_category_changed')
      expect(stored_template['category']).to eq('MARKETING')
    end
  end

  describe 'account_update' do
    it 'warns about a restriction with its end date and refreshes the health', :aggregate_failures do
      value = { event: 'ACCOUNT_RESTRICTION',
                restriction_info: [{ restriction_type: 'RESTRICTED_BIZ_INITIATED_MESSAGING', expiration: (now + 3.days).to_i }] }

      expect { process('account_update', value) }
        .to have_mailed('account_restricted').and have_enqueued_job(Channels::Whatsapp::HealthSyncJob).with(channel)
      expect(WhatsappAccountNotice.visible.count).to eq(1)
      travel_to(now + 4.days)
      expect(WhatsappAccountNotice.visible.count).to eq(0)
    end

    it 'warns about a block and closes it when Meta releases the account', :aggregate_failures do
      expect { process('account_update', { event: 'DISABLED_UPDATE', ban_info: { waba_ban_state: 'DISABLE' } }) }.to have_mailed('account_blocked')
      expect { process('account_update', { event: 'DISABLED_UPDATE', ban_info: { waba_ban_state: 'REINSTATE' } }, at: now + 1.minute) }
        .to not_have_enqueued_mail
      expect(WhatsappAccountNotice.visible).to be_empty
    end

    it 'warns about a violation again only after a day', :aggregate_failures do
      value = { event: 'ACCOUNT_VIOLATION', violation_info: { violation_type: 'SCAM' } }
      expect { process('account_update', value) }.to have_mailed('account_violation')
      expect { process('account_update', value, at: now + 30.minutes) }.to not_have_enqueued_mail
      travel_to(now + 3.days)
      expect { process('account_update', value, at: now + 2.days) }.to have_mailed('account_violation')
    end

    it 'warns when the account leaves the app' do
      expect { process('account_update', { event: 'PARTNER_REMOVED', waba_info: { waba_id: 'waba-1' } }) }.to have_mailed('account_disconnected')
    end

    it 'only refreshes the health for the other events', :aggregate_failures do
      expect { process('account_update', { event: 'VERIFIED_ACCOUNT' }) }.to not_have_enqueued_mail
      expect(WhatsappAccountNotice.count).to eq(0)
    end
  end

  describe 'account_alerts' do
    def alert(severity, status: 'ACTIVE', at: now)
      info = { alert_severity: severity, alert_status: status, alert_type: 'INCREASED_CAPABILITIES_ELIGIBILITY_DEFERRED',
               alert_description: 'Texto de teste' }
      process('account_alerts', { entity_type: 'BUSINESS', entity_id: '99', alert_info: info }, at: at)
    end

    it 'e-mails critical and warning alerts, not informational ones', :aggregate_failures do
      expect { alert('INFORMATIONAL') }.to not_have_enqueued_mail
      expect { alert('CRITICAL', at: now + 1.minute) }.to have_mailed('account_alert')
      expect { alert('CRITICAL', status: 'NONE', at: now + 2.minutes) }.to not_have_enqueued_mail
      expect(WhatsappAccountNotice.visible).to be_empty
    end
  end

  describe 'sending limit' do
    it 'warns once when both webhooks tell the same change', :aggregate_failures do
      expect do
        process('phone_number_quality_update', { display_phone_number: '123', event: 'ONBOARDING', current_limit: 'TIER_2K', old_limit: 'TIER_250' })
        process('business_capability_update', { max_daily_conversations_per_business: 'TIER_2K' }, at: now + 1.second)
      end.to have_enqueued_mail(AdministratorNotifications::WhatsappAccountMailer, :notice).once
      expect(notice('account:sending_limit')).to have_attributes(kind: 'sending_limit_changed',
                                                                 data: { 'limit' => '2000', 'previous_limit' => '250' })
    end

    it 'keeps the notice open when the other webhook of the same change is saved meanwhile' do
      notifier = instance_double(Whatsapp::AccountEvents::Notifier, record: true)
      allow(notifier).to receive(:current_state).and_return('250', '2000')
      Whatsapp::AccountEvents::SendingLimit.new(channel: channel, value: { current_limit: 'TIER_2K' }, notifier: notifier).perform

      expect(notifier).to have_received(:record).with(hash_including(active: true, data: { limit: '2000', previous_limit: '250' }))
    end

    it 'tells when the limit went down, also from unlimited', :aggregate_failures do
      process('business_capability_update', { max_daily_conversations_per_business: -1 })
      expect { process('business_capability_update', { max_daily_conversations_per_business: 10_000 }, at: now + 1.minute) }
        .to have_mailed('sending_limit_lowered')
      expect(notice('account:sending_limit').text.body).to include('10,000', 'no limit')
    end

    it 'stays quiet about the first known limit' do
      expect { process('business_capability_update', { max_daily_conversations_per_business: 250 }) }.to not_have_enqueued_mail
    end
  end

  it 'never creates contacts, conversations or messages, even with a broken value' do
    broken = [{}, { event: {} }, 'text', nil]
    expect do
      described_class::FIELDS.each { |field| broken.each { |value| process(field, value) } }
    end.not_to(change { [Contact.count, Conversation.count, Message.count, WhatsappAccountNotice.count] })
  end

  it 'reads the affected account from waba_info only in account_update', :aggregate_failures do
    change = { value: { waba_info: { waba_id: 'waba-9' } } }
    expect(described_class.business_account_id({ id: 'partner' }, change.merge(field: 'account_update'))).to eq('waba-9')
    expect(described_class.business_account_id({ id: 'waba-1' }, change.merge(field: 'account_alerts'))).to eq('waba-1')
  end
end
