require 'rails_helper'

RSpec.describe CrmCampaign do
  let(:account) { create(:account) }
  let(:funnel) { create(:crm_funnel, :with_stages, account: account) }

  def build_campaign(**attrs)
    build(:crm_campaign, account: account, audience: { funnel_id: funnel.id }, **attrs)
  end

  it 'saves a message campaign with a normalized audience' do
    campaign = build_campaign(name: '  Retomar   leads ', audience: { funnel_id: funnel.id.to_s, stage_ids: [funnel.stages.first.id.to_s], extra: 1 })

    expect(campaign.save).to be(true)
    expect(campaign.reload).to have_attributes(name: 'Retomar leads', status: 'draft', followup_flow_id: nil)
    expect(campaign.audience).to eq('funnel_id' => funnel.id, 'stage_ids' => [funnel.stages.first.id], 'inbox_ids' => [], 'label' => nil)
  end

  it 'validates name, kind and the message' do
    create(:crm_campaign, account: account, name: 'Black Friday')

    expect(build_campaign(name: ' ').tap(&:valid?).errors[:name]).to include(I18n.t('crm_campaigns.errors.name_blank'))
    expect(build_campaign(name: 'x' * 121).tap(&:valid?).errors[:name]).to include(I18n.t('crm_campaigns.errors.name_too_long', max: 120))
    expect(build_campaign(name: 'black friday').tap(&:valid?).errors[:name]).to include(I18n.t('crm_campaigns.errors.name_taken'))
    expect(build_campaign(kind: 'spam').tap(&:valid?).errors[:kind]).to include(I18n.t('crm_campaigns.errors.kind_invalid'))
    expect(build_campaign(content: '').tap(&:valid?).errors[:content]).to include(I18n.t('crm_campaigns.errors.content_blank'))
    expect(build_campaign(content: 'x' * 4001).tap(&:valid?).errors[:content])
      .to include(I18n.t('crm_campaigns.errors.content_too_long', max: 4000))
    expect(build_campaign(content: 'Oi {{contact.cpf}}').tap(&:valid?).errors[:content])
      .to include(I18n.t('crm_campaigns.errors.unknown_variable', name: 'contact.cpf'))
  end

  it 'allows the same name in another account' do
    create(:crm_campaign, name: 'Black Friday')

    expect(build_campaign(name: 'Black Friday')).to be_valid
  end

  it 'requires a flow of the account for flow campaigns and drops the message' do
    campaign = build_campaign(kind: 'flow', content: 'ignored')
    expect(campaign).not_to be_valid
    expect(campaign.errors[:followup_flow]).to include(I18n.t('crm_campaigns.errors.flow_required'))

    campaign.followup_flow = create(:crm_followup_flow)
    expect(campaign).not_to be_valid

    campaign.followup_flow = create(:crm_followup_flow, account: account)
    expect(campaign).to be_valid
    expect(campaign.content).to be_nil
  end

  it 'drops the flow of message campaigns' do
    campaign = build_campaign(followup_flow: create(:crm_followup_flow, account: account))

    expect(campaign).to be_valid
    expect(campaign.followup_flow_id).to be_nil
  end

  it 'validates the audience' do
    other_funnel = create(:crm_funnel, :with_stages)
    other_inbox = create(:inbox)

    expect(build_campaign(audience: {}).tap(&:valid?).errors[:audience]).to include(I18n.t('crm_campaigns.errors.funnel_required'))
    expect(build_campaign(audience: { funnel_id: other_funnel.id }).tap(&:valid?).errors[:audience])
      .to include(I18n.t('crm_campaigns.errors.funnel_required'))
    expect(build_campaign(audience: { funnel_id: funnel.id, stage_ids: [other_funnel.stages.first.id] }).tap(&:valid?).errors[:audience])
      .to include(I18n.t('crm_campaigns.errors.stages_invalid'))
    expect(build_campaign(audience: { funnel_id: funnel.id, stage_ids: 'abc' }).tap(&:valid?).errors[:audience])
      .to include(I18n.t('crm_campaigns.errors.stages_invalid'))
    expect(build_campaign(audience: { funnel_id: funnel.id, inbox_ids: [other_inbox.id] }).tap(&:valid?).errors[:audience])
      .to include(I18n.t('crm_campaigns.errors.inboxes_invalid'))
    expect(build_campaign(audience: { funnel_id: funnel.id, label: 'nao-existe' }).tap(&:valid?).errors[:audience])
      .to include(I18n.t('crm_campaigns.errors.label_invalid'))
  end

  it 'only edits drafts, cancels running work and deletes what is done' do
    campaign = create(:crm_campaign, account: account)
    expect(campaign).to have_attributes(editable?: true, cancellable?: false, deletable?: true)

    campaign.update!(status: 'running')
    expect(campaign).to have_attributes(editable?: false, cancellable?: true, deletable?: false)

    campaign.update!(status: 'finished')
    expect(campaign).to have_attributes(cancellable?: false, deletable?: true)

    create(:crm_outbound_message, account: account, source_type: 'campaign', source_id: campaign.id,
                                  conversation: create(:conversation, account: account))
    expect(campaign).to have_attributes(cancellable?: true, deletable?: false)

    campaign.update!(status: 'cancelled')
    expect(campaign).to have_attributes(editable?: false, cancellable?: false, deletable?: true)
  end

  it 'deletes its recipients with it' do
    recipient = create(:crm_campaign_recipient, campaign: create(:crm_campaign, account: account))

    recipient.campaign.destroy!

    expect(CrmCampaignRecipient.exists?(recipient.id)).to be(false)
  end

  describe 'translations' do
    let(:keys) do
      Rails.root.glob('app/**/*.rb').flat_map do |path|
        File.read(path).scan(/crm_campaigns\.errors\.([a-z_]+)|(?:refuse!|render_campaign_error)\('([a-z_]+)'/).flatten.compact
      end.uniq
    end

    it 'has every error used by the code in English and Portuguese' do
      expect(keys).to include('name_blank', 'audience_too_large', 'not_cancellable')
      audience_keys = %w[funnel_required stages_invalid inboxes_invalid label_invalid]
      %i[en pt_BR].each do |locale|
        keys.each do |key|
          expect(I18n.exists?("crm_campaigns.errors.#{key}", locale)).to be(true), "#{locale} misses crm_campaigns.errors.#{key}"
        end
        audience_keys.each do |key|
          expect(I18n.exists?("crm_campaigns.errors.#{key}", locale)).to be(true)
        end
      end
    end
  end
end
