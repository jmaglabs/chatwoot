require 'rails_helper'

# Fictitious data only ("[TESTE]"): no real customer, ad or picture.
RSpec.describe InboxHistoryImport::AdClicks do
  let(:account) { create(:account) }
  let(:conversation) { create(:conversation, account: account) }
  let(:picture_url) { 'https://cdn.example.com/anuncio-teste.jpg' }
  let(:clicked_at) { Time.zone.parse('2026-08-10 14:30:00') }
  let(:referral) do
    { 'source_type' => 'ad', 'source_id' => '120000000001', 'ctwa_clid' => 'clid-teste', 'headline' => '[TESTE] Anúncio',
      'body' => 'Texto fictício', 'source_url' => 'https://www.instagram.com/p/teste', 'media_type' => 'video',
      'thumbnail_url' => picture_url }
  end
  let!(:rule) { create(:crm_lead_rule, account: account) }

  # As the importer leaves it: referral on the first customer message, import marker, no click, original date.
  def imported(attributes = referral, target: conversation, at: clicked_at)
    message = create(:message, conversation: target, account: account, inbox: target.inbox, message_type: :incoming,
                               content: 'Olá, vim pelo anúncio', content_attributes: { 'referral' => attributes })
    message.update_columns(created_at: at, updated_at: at, # rubocop:disable Rails/SkipsModelValidations
                           additional_attributes: { 'import' => { 'origem' => 'teste', 'id' => "m#{message.id}" } })
    message.reload
  end

  def run(**)
    described_class.new(account: account, **).perform
  end

  def conversation_state
    conversation.reload.attributes.slice('status', 'assignee_id', 'team_id', 'last_activity_at', 'agent_last_seen_at',
                                         'contact_last_seen_at', 'snoozed_until', 'updated_at', 'first_reply_created_at')
  end

  before do
    account.enable_features!('crm_ads', 'crm_leads')
    allow(Resolv).to receive(:getaddresses).and_call_original
    allow(Resolv).to receive(:getaddresses).with('cdn.example.com').and_return(['93.184.216.34'])
    stub_request(:get, picture_url).to_return(status: 200, body: 'fake-image', headers: { 'Content-Type' => 'image/jpeg' })
  end

  it 'counts the click and marks the lead with the original date, without touching the conversation' do
    message = imported
    before_state = conversation_state

    stats = run

    click = CrmAdClick.find_by(message_id: message.id)
    expect(click).to have_attributes(contact_id: conversation.contact_id, conversation_id: conversation.id, clicked_at: clicked_at)
    expect(CrmAd.find_by(account_id: account.id, source_id: '120000000001')).to have_attributes(first_seen_at: clicked_at,
                                                                                                last_seen_at: clicked_at)
    expect(CrmLeadMark.find_by(contact_id: conversation.contact_id)).to have_attributes(rule_id: rule.id, marked_at: clicked_at)
    expect(conversation_state).to eq(before_state)
    expect(stats).to include(ad_messages: 1, ad_clicks_created: 1, ads_created: 1, ad_pictures_stored: 1, leads_marked: 1,
                             ad_failed: 0)
  end

  it 'keeps a copy of the ad picture without changing the rest of the message' do
    message = imported

    run

    message.reload
    expect(message.ad_thumbnail).to be_attached
    expect(message.content_attributes['referral']['stored_thumbnail_url']).to be_present
    expect(message.content_attributes['referral'].except('stored_thumbnail_url')).to eq(referral)
    expect(message.updated_at).to eq(clicked_at)
    expect(CrmAd.find_by(source_id: '120000000001').thumbnail_url).to eq(message.content_attributes['referral']['stored_thumbnail_url'])
  end

  it 'is safe to run again' do
    imported
    run

    expect { run }.not_to(change { [CrmAdClick.count, CrmAd.count, CrmLeadMark.count, ActiveStorage::Attachment.count] })
    expect(run[:ad_messages]).to eq(0)
  end

  it 'only counts when not applying' do
    imported

    expect(run(apply: false)).to include(ad_messages: 1, ad_clicks_created: 0)
    expect(CrmAdClick.count).to eq(0)
    expect(a_request(:get, picture_url)).not_to have_been_made
  end

  it 'uses the picture already kept for the ad when the Meta link no longer works' do
    stub_request(:get, picture_url).to_return(status: 403)
    CrmAd.create!(account: account, source_id: '120000000001', thumbnail_url: 'https://chat.example.com/anuncio-guardado.jpg',
                  first_seen_at: 1.day.ago, last_seen_at: 1.day.ago)
    message = imported

    stats = run

    expect(message.reload.content_attributes['referral']['stored_thumbnail_url']).to eq('https://chat.example.com/anuncio-guardado.jpg')
    expect(stats).to include(ad_clicks_created: 1, ad_pictures_reused: 1, ad_pictures_stored: 0)
  end

  it 'leaves the message without a picture when there is none' do
    stub_request(:get, picture_url).to_return(status: 403)
    message = imported

    stats = run

    expect(message.reload.content_attributes['referral']).not_to have_key('stored_thumbnail_url')
    expect(stats).to include(ad_clicks_created: 1, ad_pictures_missing: 1)
  end

  it 'keeps the lead mark a contact already has' do
    mark = create(:crm_lead_mark, account: account, contact: conversation.contact, origin: 'manual')
    imported

    expect(run[:leads_marked]).to eq(0)
    expect(CrmLeadMark.where(contact_id: conversation.contact_id).sole).to eq(mark)
  end

  it 'passes over live messages and messages of other inboxes' do
    live = create(:message, conversation: conversation, account: account, inbox: conversation.inbox, message_type: :incoming,
                            content_attributes: { 'referral' => referral.merge('ctwa_clid' => 'ao-vivo') })
    other = imported(target: create(:conversation, account: account))

    stats = run(inbox: conversation.inbox)

    expect(stats[:ad_messages]).to eq(0)
    expect(CrmAdClick.where(message_id: [live.id, other.id])).to be_empty
  end

  it 'keeps the click and the lead when the picture cannot be stored' do
    allow(ActiveStorage::Blob).to receive(:create_and_upload!).and_raise(Aws::S3::Errors::ServiceError.new(nil, '[TESTE]'))
    message = imported

    stats = run

    expect(CrmAdClick.where(message_id: message.id)).to exist
    expect(CrmLeadMark.where(contact_id: conversation.contact_id)).to exist
    expect(stats).to include(ad_clicks_created: 1, leads_marked: 1, ad_failed: 1)
  end

  it 'leaves posts out of the ads, keeping their card' do
    post = imported(referral.merge('source_type' => 'post', 'ctwa_clid' => nil))

    stats = run

    expect(stats).to include(ad_messages: 0, ad_posts_left_out: 1, leads_marked: 0)
    expect(CrmAdClick.count).to eq(0)
    expect(post.reload.content_attributes['referral']['source_type']).to eq('post')
  end

  it 'does nothing when the ads module is off' do
    account.disable_features!('crm_ads')
    imported

    expect(run[:ad_messages]).to eq(0)
    expect(CrmAdClick.count).to eq(0)
  end
end
