require 'rails_helper'

RSpec.describe Crm::AiAgents::Guidance do
  include ActiveJob::TestHelper

  let(:account) { create(:account, locale: 'pt_BR') }
  let(:conversation) { create(:conversation, account: account) }
  let(:user) { create(:user, account: account, name: 'Ana Teste') }

  def guide(text, **)
    described_class.new(conversation: conversation, user: user, text: text, **)
  end

  it 'leaves a private note with who wrote it and the text, and asks the AI to answer' do
    result = nil
    expect { result = guide('  O desconto da filiação é de 10%.  ').perform }
      .to have_enqueued_job(Crm::AiAgents::GuidanceJob)

    expect(result.note).to have_attributes(private: true, message_type: 'outgoing', sender: user,
                                           content: "Orientação para a IA, por Ana Teste:\n\nO desconto da filiação é de 10%.")
    expect(result.note.source_id).to start_with(described_class::NOTE_SOURCE_PREFIX)
    expect(result.knowledge).to be_nil
    expect(CrmKnowledgeSuggestion.count).to eq(0)
    expect(described_class.texts(conversation)).to eq(['O desconto da filiação é de 10%.'])
  end

  it 'does not ask the AI to answer when answer: false' do
    expect { guide('Prazo: 5 dias úteis.').perform(answer: false) }.not_to have_enqueued_job(Crm::AiAgents::GuidanceJob)
    expect(described_class.notes(conversation).count).to eq(1)
  end

  it 'keeps only the last guidance texts, oldest first, and ignores other notes' do
    create(:message, conversation: conversation, account: account, inbox: conversation.inbox, private: true, message_type: :outgoing,
                     content: 'Nota comum')
    (1..6).each { |number| guide("Orientação #{number}").perform(answer: false) }

    expect(described_class.texts(conversation)).to eq((2..6).map { |number| "Orientação #{number}" })
  end

  it 'suggests it for the knowledge base when asked, for an administrator to approve' do
    result = guide("Benefícios da filiação: desconto em consultas.\nVale para dependentes.", save_to_knowledge: 'true').perform

    expect(result.knowledge).to eq('suggested')
    suggestion = CrmKnowledgeSuggestion.last
    expect(suggestion).to have_attributes(kind: 'knowledge', status: 'pending', source_conversation: conversation,
                                          title: 'Orientação da equipe: Benefícios da filiação: desconto em consultas.',
                                          content: "Benefícios da filiação: desconto em consultas.\nVale para dependentes.")
    expect(CrmKnowledgeItem.count).to eq(0)
  end

  it 'says when the suggestion queue is full and still leaves the note' do
    allow(CrmKnowledgeSuggestion).to receive(:queue_full?).and_return(true)

    result = guide('Prazo: 5 dias úteis.', save_to_knowledge: true).perform

    expect(result.knowledge).to eq('queue_full')
    expect(result.note).to be_persisted
    expect(CrmKnowledgeSuggestion.count).to eq(0)
  end

  it 'checks the size of the text' do
    expect(described_class.problem(' ')).to eq('guidance_blank')
    expect(described_class.problem('a' * 2001)).to eq('guidance_long')
    expect(described_class.problem('a' * 2000)).to be_nil
    expect(described_class.problem(' ok ', minimum: described_class::MIN_TEXT)).to eq('guidance_short')
    expect(described_class.problem(' Certo ', minimum: described_class::MIN_TEXT)).to be_nil
    expect(described_class.problem('ok')).to be_nil
  end
end
