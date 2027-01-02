require 'rails_helper'

RSpec.describe Conversations::ViewerTracker do
  let(:account) { create(:account) }
  let(:inbox) { create(:inbox, account: account) }
  let(:other_inbox) { create(:inbox, account: account) }
  let(:ana) { create(:user, account: account, role: :agent, name: 'Ana Teste') }
  let(:bruno) { create(:user, account: account, role: :agent, name: 'Bruno Teste') }
  let(:admin) { create(:user, account: account, role: :administrator, name: 'Admin Teste') }
  let(:conversation) { create(:conversation, account: account, inbox: inbox) }
  let(:other) { create(:conversation, account: account, inbox: inbox) }
  let(:hidden) { create(:conversation, account: account, inbox: other_inbox) }
  let(:sent) { [] }

  before do
    create(:inbox_member, inbox: inbox, user: ana)
    create(:inbox_member, inbox: inbox, user: bruno)
    allow(ActionCable.server).to receive(:broadcast) { |token, payload| sent << [token, payload] }
  end

  def tracker(user)
    described_class.new(account, user, pubsub_token: user.pubsub_token)
  end

  def viewers_seen_by(user)
    sent.select { |token, payload| token == user.pubsub_token && payload[:event] == described_class::EVENT }
        .map { |_, payload| [payload[:data][:conversation_id], payload[:data][:viewers].pluck(:name)] }
  end

  it 'tells the inbox people who opened and who left, and only when it changes' do
    tracker(ana).view(conversation.display_id, initial: true)
    tracker(bruno).view(conversation.display_id, initial: true)
    tracker(ana).view(conversation.display_id)

    expect(viewers_seen_by(bruno)).to eq([[conversation.display_id, ['Ana Teste']], [conversation.display_id, ['Ana Teste', 'Bruno Teste']]])

    tracker(ana).view(other.display_id)
    expect(viewers_seen_by(bruno).last).to eq([other.display_id, ['Ana Teste']])
    expect(viewers_seen_by(bruno)[-2]).to eq([conversation.display_id, ['Bruno Teste']])
    expect(described_class.viewer_ids(conversation)).to eq([bruno.id])
  end

  it 'sends the current list and the AI state to whoever opens it again' do
    tracker(ana).view(conversation.display_id, initial: true)
    Crm::AiAgents::Activity.new(conversation, nil).reading!
    sent.clear

    tracker(ana).view(conversation.display_id, initial: true)

    expect(sent.map(&:first)).to eq([ana.pubsub_token])
    expect(sent.last[1][:data][:ai_activity]).to include('state' => 'reading')
  end

  it 'forgets a viewer that stopped beating for 60 s' do
    tracker(ana).view(conversation.display_id)
    travel(61.seconds) do
      tracker(bruno).view(conversation.display_id)
      expect(described_class.viewer_ids(conversation)).to eq([bruno.id])
    end
  end

  it 'removes the viewer when the cable closes' do
    tracker(ana).view(conversation.display_id)
    tracker(ana).leave

    expect(described_class.viewer_ids(conversation)).to be_empty
  end

  it 'ignores a person without the Chat system' do
    ana.account_users.find_by(account: account).update!(systems: %w[social])

    tracker(ana).view(conversation.display_id, initial: true)

    expect(described_class.viewer_ids(conversation)).to be_empty
    expect(viewers_seen_by(ana)).to be_empty
  end

  it 'ignores a conversation the user cannot see, but lets an administrator in' do
    tracker(ana).view(hidden.display_id)
    expect(described_class.viewer_ids(hidden)).to be_empty

    tracker(admin).view(hidden.display_id)
    expect(described_class.viewer_ids(hidden)).to eq([admin.id])
  end
end
