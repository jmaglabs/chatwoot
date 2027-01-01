require 'rails_helper'

RSpec.describe Crm::AiTeam::ConversationNote do
  let(:account) { create(:account) }
  let(:user) { create(:user, account: account, role: :agent) }
  let(:conversation) { create(:conversation, account: account) }
  let(:client) { instance_double(Crm::Ai::Client) }

  def note(content, **attrs)
    create(:message, conversation: conversation, account: account, inbox: conversation.inbox, message_type: :outgoing,
                     private: true, sender: user, content: content, **attrs)
  end

  before do
    allow(Crm::AiTeam).to receive(:client).and_return(client)
    allow(Crm::AiTeam).to receive(:provider_for).and_return(instance_double(Crm::Ai::AccountProvider))
    allow(client).to receive(:blocked_reason).and_return(nil)
  end

  describe '.trigger?' do
    it 'is a private note of a person that starts with @IA' do
      expect(described_class.trigger?(note('@IA resume'))).to be(true)
      expect(described_class.trigger?(note('  @ia: e agora?'))).to be(true)
      expect(described_class.trigger?(note('falar com @IA depois'))).to be(false)
      expect(described_class.trigger?(note('@iara veja'))).to be(false)
      public_message = create(:message, conversation: conversation, account: account, inbox: conversation.inbox,
                                        message_type: :outgoing, private: false, sender: user, content: '@IA resume')
      expect(described_class.trigger?(public_message)).to be(false)
    end
  end

  it 'answers in a private note for the team, with the transcript of the conversation' do
    create(:message, conversation: conversation, account: account, inbox: conversation.inbox, message_type: :incoming,
                     content: 'Quero saber o preço do plano anual', sender: conversation.contact)
    allow(client).to receive(:chat).and_return(Crm::Ai::Result.success(content: 'O cliente quer o preço anual.', usage: nil))
    question = note('@IA resume e sugere o próximo passo')

    answer = described_class.new(question).perform

    expect(answer).to have_attributes(private: true, message_type: 'outgoing', sender_id: nil, source_id: "crm-ai-team-#{question.id}")
    expect(answer.content).to include(user.available_name, 'O cliente quer o preço anual.')
    expect(client).to have_received(:chat) do |prompt:, **|
      expect(prompt).to include('CUSTOMER: Quero saber o preço do plano anual', 'QUESTION OF THE TEAM: resume e sugere o próximo passo')
      expect(prompt).not_to include('@IA')
    end
    expect(CrmAiTeamActivity.last).to have_attributes(agent_kind: 'assistant', kind: 'note', status: 'done', user_id: user.id,
                                                      conversation_id: conversation.id)
    expect(described_class.trigger?(answer)).to be(false)
  end

  it 'keeps what the AI writes as text: no template is rendered and an image stays a link' do
    text = "![foto](https://example.com/a.png)\n!![dupla](https://example.com/b.png)\n{% comment %}x{% endcomment %} {{ contact.name }}"
    allow(client).to receive(:chat).and_return(Crm::Ai::Result.success(content: text, usage: nil))

    answer = described_class.new(note('@IA resume')).perform.reload

    expect(answer.content).not_to include('![')
    expect(answer.content).to include('[foto](https://example.com/a.png)', '[dupla](https://example.com/b.png)',
                                      '{% comment %}x{% endcomment %} {{ contact.name }}')
    expect(answer.processed_message_content).to eq(answer.content)
  end

  it 'asks for a summary when the note has only @IA' do
    allow(client).to receive(:chat).and_return(Crm::Ai::Result.success(content: 'Resumo', usage: nil))

    described_class.new(note('@IA')).perform

    expect(client).to have_received(:chat) do |prompt:, **|
      expect(prompt).to include(I18n.t('crm_ai_team.note.default_question', locale: account.locale))
    end
  end

  it 'says why it cannot answer when the AI is not set up' do
    allow(Crm::AiTeam).to receive(:provider_for).and_return(nil)
    allow(client).to receive(:chat)

    answer = described_class.new(note('@IA resume')).perform

    expect(client).not_to have_received(:chat)
    expect(answer.content).to include(I18n.t('crm_ai_team.note.blocked.provider_missing', locale: account.locale))
    expect(CrmAiTeamActivity.last.status).to eq('blocked')
  end

  it 'does nothing with the AI agents module off' do
    account.disable_features!('ai_agents')
    question = note('@IA resume')

    expect { described_class.new(question).perform }.not_to change(Message, :count)
  end
end
