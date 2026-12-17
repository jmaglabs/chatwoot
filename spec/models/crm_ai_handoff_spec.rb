require 'rails_helper'

RSpec.describe CrmAiHandoff do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:member) { create(:user, account: account, role: :agent) }
  let(:outsider) { create(:user, account: account, role: :agent) }
  let(:inbox) { create(:inbox, account: account) }
  let(:conversation) { create(:conversation, account: account, inbox: inbox) }

  before do
    admin
    outsider
    create(:inbox_member, inbox: inbox, user: member)
  end

  describe 'live alerts' do
    it 'tells administrators and inbox members about a new alert' do
      expect do
        create(:crm_ai_handoff, account: account, conversation: conversation)
      end.to have_enqueued_job(ActionCableBroadcastJob).with(
        contain_exactly(admin.pubsub_token, member.pubsub_token),
        described_class::CABLE_EVENT,
        hash_including(account_id: account.id, created: true,
                       handoff: hash_including(status: 'open', conversation_id: conversation.display_id))
      )
    end

    it 'tells them again when the alert is attended' do
      handoff = create(:crm_ai_handoff, account: account, conversation: conversation)

      expect { handoff.acknowledge!(member) }.to have_enqueued_job(ActionCableBroadcastJob).with(
        anything, described_class::CABLE_EVENT, hash_including(created: false, handoff: hash_including(status: 'acknowledged'))
      )
    end
  end

  describe '#acknowledge!' do
    it 'records the first person who attended an open alert only' do
      handoff = create(:crm_ai_handoff, account: account, conversation: conversation)

      expect(handoff.acknowledge!(member)).to be(true)
      expect(handoff.acknowledge!(admin)).to be(false)
      expect(handoff.reload).to have_attributes(status: 'acknowledged', acknowledged_by: member)
      expect(handoff.acknowledged_at).to be_present
    end

    it 'does not reopen a released handoff' do
      handoff = create(:crm_ai_handoff, account: account, conversation: conversation, status: 'released')

      expect(handoff.acknowledge!(member)).to be(false)
      expect(handoff.reload.status).to eq('released')
    end
  end
end
