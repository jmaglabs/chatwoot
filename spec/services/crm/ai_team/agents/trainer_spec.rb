require 'rails_helper'

# Test times are set straight in the database.
# rubocop:disable Rails/SkipsModelValidations

# Questions grouped by their words in the test database: no AI call, nothing created.
RSpec.describe Crm::AiTeam::Agents::Trainer do
  let(:account) { create(:account) }
  let(:admin) { create(:user, account: account, role: :administrator) }
  let(:inbox) { create(:inbox, account: account) }

  def ask(content, times:)
    times.times do
      conversation = create(:conversation, account: account, inbox: inbox)
      create(:message, account: account, inbox: inbox, conversation: conversation, message_type: :incoming, content: content)
    end
  end

  def answer
    described_class.new(account: account, user: admin).answer('O que os clientes mais perguntam?', history: [])
  end

  it 'suggests answers for the questions repeated in several conversations, hiding numbers and e-mails' do
    ask('Vocês entregam em Niterói? Meu CEP é 24020-005', times: 3)
    ask('Qual o horário de funcionamento da loja?', times: 4)
    ask('Aceitam cartão de crédito?', times: 3)
    ask('Tem estacionamento?', times: 2)
    ask('[TESTE] obrigado pelo atendimento', times: 5)
    create(:canned_response, account: account, short_code: 'aceitam-cartao', content: 'Aceitamos cartão de crédito em até 3x.')
    create(:crm_ai_handoff, account: account, reason: 'requested_by_ai')
    create(:crm_knowledge_suggestion, account: account)

    reply = nil
    expect { reply = answer }.not_to(change { [CannedResponse.count, CrmKnowledgeItem.count, CrmKnowledgeSuggestion.count] })

    expect(reply.payload[:numbers]).to include(repeated: 3, covered: 1, ai_could_not_help: 1, pending_suggestions: 1, days: 30)
    items = reply.actions.third[:items]
    expect(items.pluck(:name)).to eq(['Qual o horário de funcionamento da loja?', 'Vocês entregam em Niterói? Meu CEP é …'])
    expect(items.first[:detail]).to eq("#{I18n.t('crm_ai_team.trainer.conversations', count: 4)} · /funcionamento-horario-loja")
    expect(reply.content).not_to include('24020')
    expect(reply.content).to include(I18n.t('crm_ai_team.trainer.covered', count: 1)).and include(I18n.t('crm_ai_team.trainer.next_step'))
    expect(reply.actions.first(2)).to eq([
                                           { type: 'link', label: I18n.t('crm_ai_team.trainer.actions.open_canned'), route: 'canned_list' },
                                           { type: 'link', label: I18n.t('crm_ai_team.trainer.actions.open_knowledge'), route: 'crm_ai_knowledge' }
                                         ])
  end

  it 'does not read the emails of the Webmail' do
    email_inbox = create(:channel_email, account: account).inbox
    3.times do
      conversation = create(:conversation, account: account, inbox: email_inbox)
      create(:message, account: account, inbox: email_inbox, conversation: conversation, message_type: :incoming,
                       content: 'Qual o horário de funcionamento da loja?')
      create(:crm_ai_handoff, account: account, conversation: conversation, reason: 'requested_by_ai')
    end

    expect(answer.payload[:numbers]).to include(scanned: 0, repeated: 0, ai_could_not_help: 0)
  end

  it 'counts an article of the knowledge base as an answer' do
    ask('Qual o horário de funcionamento da loja?', times: 3)
    create(:crm_knowledge_item, account: account, title: 'Horário da loja', content: 'Funcionamento de segunda a sexta, das 9h às 18h.')

    reply = answer

    expect(reply.content).to start_with(I18n.t('crm_ai_team.trainer.none', days: 30, min: 3))
    expect(reply.actions.pluck(:type)).to eq(%w[link link])
  end

  it 'ignores the messages of other accounts and the old ones' do
    other = create(:account)
    create_list(:message, 3, account: other, message_type: :incoming, content: 'Qual o horário de funcionamento da loja?')
    ask('Qual o prazo de entrega para o Rio?', times: 3)
    Message.where(account_id: account.id).update_all(created_at: 40.days.ago)

    expect(answer.payload[:numbers]).to include(scanned: 0, repeated: 0)
  end
end
# rubocop:enable Rails/SkipsModelValidations
